//! Cleaning of Pocket TTS's finished speech with a speech-enhancement network: DPDFNet
//! (Ceva, Apache-2.0, `dpdfnet2_48khz_hr.onnx`, 48 kHz, 2.6 M parameters), the same model and the
//! same steps as sherpa-onnx's offline denoiser (`offline-speech-denoiser-dpdfnet-impl.h`).
//!
//! ПРОИСХОЖДЕНИЕ: teratts-android (GPL-3.0), ветка `teratts`, commit edb614e,
//! файл `rust/src/denoise.rs`. Единственное отличие: сессия строится локальным
//! билдером движка (`crate::pocket::session_builder`) вместо
//! `crate::helper::session_builder`; всегда CPU — как в GUI (замер teratts:
//! для этой маленькой потоковой сети GPU в 2.7 раза медленнее).
//!
//! What it does to Pocket's speech: smooths what the codec leaves, the voice stays.
//!
//! The steps: 48 kHz → STFT (960 points, hop 480, Vorbis window, centred with a reflected edge) →
//! the network, frame by frame, carrying its state (the first part of the state holds two running
//! normalisations, started from the values in the model's metadata) → the enhanced spectrum mixed
//! with the original one 4 frames earlier (the attenuation limit: how far a sound may be pushed
//! down) → inverse STFT (overlap-add, divided by the summed squared window) → 2 windows earlier
//! (the network answers 4 hops late).

use anyhow::{Context, Result};
use ort::session::Session;
use ort::value::Tensor;
use rustfft::num_complex::Complex32;
use rustfft::{Fft, FftPlanner};
use std::path::{Path, PathBuf};
use std::sync::Arc;

pub const RATE: u32 = 48_000;
pub const MODEL_FILE: &str = "dpdfnet2_48khz_hr.onnx";
/// Shared DPDFNet resource directory **next to the selected Pocket model
/// directory** (`<models>/denoiser/dpdfnet2_48khz_hr.onnx`). This is not a
/// second model: one file serves Fast, Slow, both precisions, TXT/SRT and
/// CPU/CUDA. Separate Pocket instances still own separate ONNX sessions.
pub const MODEL_SUBDIR: &str = "denoiser";

/// Where the denoiser was found for the selected Pocket model.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DenoiseSource {
    /// The shared resource next to the model directory (preferred).
    Shared,
    /// Backward-compatible file inside the selected model directory.
    Legacy,
}

impl DenoiseSource {
    pub fn label(self) -> &'static str {
        match self {
            DenoiseSource::Shared => "общий",
            DenoiseSource::Legacy => "legacy рядом с выбранной моделью",
        }
    }
}

/// The two candidate locations for a selected Pocket model. `shared` is
/// `None` only when `model_dir` has no parent at all (a filesystem root or an
/// empty path): then there is no unambiguous shared directory.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DenoisePaths {
    pub shared: Option<PathBuf>,
    pub legacy: PathBuf,
}

/// Result of the single DPDFNet resource contract used by the engine, the
/// worker pre-check and the GUI warning.
///
/// * `Found` — use exactly this file. A corrupt file is a **Failed** at
///   load time; it must NOT fall back to the other location.
/// * `Missing` — neither location has a file (honest Missing).
/// * `Invalid` — a candidate exists but is a directory/unreadable: **Failed**,
///   no fallback (a damaged shared file must not silently use legacy).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum DenoiseResolution {
    Found {
        path: PathBuf,
        source: DenoiseSource,
        paths: DenoisePaths,
    },
    Missing(DenoisePaths),
    Invalid {
        path: PathBuf,
        source: DenoiseSource,
        reason: String,
        paths: DenoisePaths,
    },
}

impl DenoiseResolution {
    pub fn is_found(&self) -> bool {
        matches!(self, DenoiseResolution::Found { .. })
    }

    pub fn is_missing(&self) -> bool {
        matches!(self, DenoiseResolution::Missing(_))
    }

    pub fn found(&self) -> Option<(&Path, DenoiseSource)> {
        match self {
            DenoiseResolution::Found { path, source, .. } => Some((path, *source)),
            _ => None,
        }
    }

    pub fn paths(&self) -> &DenoisePaths {
        match self {
            DenoiseResolution::Found { paths, .. }
            | DenoiseResolution::Missing(paths)
            | DenoiseResolution::Invalid { paths, .. } => paths,
        }
    }
}

/// Candidate paths for the **selected** model directory. The shared path is
/// always derived from that directory's parent, never from the process CWD
/// and never by scanning other model directories:
///
/// * portable Fast/Slow: `<models>/ru-v2-fast` -> `<models>/denoiser/...`;
/// * Custom / direct `Pocket::load`: `<base>/<custom>` -> `<base>/denoiser/...`
///   (the selected model's parent is the explicit base);
/// * a relative model path keeps the caller's OS semantics, but the shared
///   path is still `selected_model.parent()/denoiser`, not `CWD/denoiser`
///   picked independently.
///
/// The legacy fallback is only `<selected model dir>/dpdfnet2_48khz_hr.onnx`
/// — never another Pocket model's copy.
pub fn paths_for(model_dir: &Path) -> DenoisePaths {
    let legacy = model_dir.join(MODEL_FILE);
    let shared = model_dir
        .parent()
        .map(|parent| parent.join(MODEL_SUBDIR).join(MODEL_FILE));
    DenoisePaths { shared, legacy }
}

enum Presence {
    File,
    Missing,
    Invalid(String),
}

fn presence(path: &Path) -> Presence {
    match std::fs::metadata(path) {
        Ok(m) if m.is_file() => Presence::File,
        Ok(m) if m.is_dir() => Presence::Invalid(format!(
            "путь является каталогом, ожидался файл: {}",
            path.display()
        )),
        Ok(_) => Presence::Invalid(format!(
            "путь не является обычным файлом: {}",
            path.display()
        )),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Presence::Missing,
        Err(e) => Presence::Invalid(format!("ошибка доступа к {}: {e}", path.display())),
    }
}

/// Resolve the one DPDFNet file for [model_dir].
///
/// Priority: shared `<parent>/denoiser/file`, then legacy
/// `<model_dir>/file`. A present-but-invalid shared candidate stops the
/// search (Failed), so a damaged shared file can never be masked by a valid
/// legacy copy. Absence of both is Missing. `Off` is a task decision and is
/// checked by the caller before calling this resolver.
pub fn resolve(model_dir: &Path) -> DenoiseResolution {
    let paths = paths_for(model_dir);
    if let Some(shared) = &paths.shared {
        match presence(shared) {
            Presence::File => {
                return DenoiseResolution::Found {
                    path: shared.clone(),
                    source: DenoiseSource::Shared,
                    paths,
                }
            }
            Presence::Invalid(reason) => {
                return DenoiseResolution::Invalid {
                    path: shared.clone(),
                    source: DenoiseSource::Shared,
                    reason,
                    paths,
                }
            }
            Presence::Missing => {}
        }
    }
    match presence(&paths.legacy) {
        Presence::File => DenoiseResolution::Found {
            path: paths.legacy.clone(),
            source: DenoiseSource::Legacy,
            paths,
        },
        Presence::Invalid(reason) => DenoiseResolution::Invalid {
            path: paths.legacy.clone(),
            source: DenoiseSource::Legacy,
            reason,
            paths,
        },
        Presence::Missing => DenoiseResolution::Missing(paths),
    }
}

/// Окно STFT (точек): минимальная длина входа (на 48 кГц), которую сеть
/// способна обработать; короче — вход возвращается без инференса (`run`).
pub const N: usize = 960;
const HOP: usize = 480;
const BINS: usize = N / 2 + 1;
/// The original sound kept under the cleaned one: −12 dB (what was chosen by ear).
pub const ATTENUATION_LIMIT_DB: f32 = 12.0;

// BUG-DENOISE: удалён отдельный глобальный AtomicBool ON + set_enabled/
// enabled (порт-вестige teratts-android). Он НЕ подключён ни к одному
// производственному пути (включает/выключает очистку GuiSettings.denoise →
// PipelineOptions.denoise → Pocket.denoise_on НА КАЖДЫЙ экземпляр движка,
// A4), а комментарий «GUI checkbox» вводил в заблуждение и провоцировал
// гонку при нескольких воркерах. Глобального управления нет и не нужно.

pub struct Denoiser {
    session: Session,
    state0: Vec<f32>,
    window: Vec<f32>,
    fwd: Arc<dyn Fft<f32>>,
    inv: Arc<dyn Fft<f32>>,
}

fn meta_num(session: &Session, key: &str) -> Result<f64> {
    let m = session.metadata()?;
    let v = m
        .custom(key)
        .with_context(|| format!("denoiser: no {key}"))?;
    v.trim()
        .parse::<f64>()
        .with_context(|| format!("denoiser: {key} = {v}"))
}

fn meta_list(session: &Session, key: &str) -> Result<Vec<f32>> {
    let m = session.metadata()?;
    let v = m
        .custom(key)
        .with_context(|| format!("denoiser: no {key}"))?;
    v.split(',')
        .map(|s| {
            s.trim()
                .parse::<f32>()
                .with_context(|| format!("denoiser: {key}"))
        })
        .collect()
}

/// The Vorbis window (sherpa-onnx `MakeVorbisWindow`).
pub fn vorbis(n: usize) -> Vec<f32> {
    let half = n as f64 / 2.0;
    (0..n)
        .map(|i| {
            let s = (0.5 * std::f64::consts::PI * (i as f64 + 0.5) / half).sin();
            (0.5 * std::f64::consts::PI * s * s).sin() as f32
        })
        .collect()
}

impl Denoiser {
    pub fn load(path: &Path, threads: usize) -> Result<Self> {
        let t = std::time::Instant::now();
        let session = crate::pocket::session_builder(
            ort::session::builder::GraphOptimizationLevel::Level3,
            &crate::pocket::Device::Cpu,
            threads,
        )?
        .commit_from_file(path)
        .with_context(|| format!("load {}", path.display()))?;
        anyhow::ensure!(
            meta_num(&session, "sample_rate")? as u32 == RATE
                && meta_num(&session, "n_fft")? as usize == N
                && meta_num(&session, "hop_length")? as usize == HOP,
            "denoiser: unexpected model"
        );
        let size = meta_num(&session, "state_size")? as usize;
        let erb_size = meta_num(&session, "erb_norm_state_size")? as usize;
        let erb = meta_list(&session, "erb_norm_init")?;
        let spec = meta_list(&session, "spec_norm_init")?;
        anyhow::ensure!(
            erb.len() <= erb_size && erb_size + spec.len() <= size,
            "denoiser: bad state layout"
        );
        let mut state0 = vec![0f32; size];
        state0[..erb.len()].copy_from_slice(&erb);
        state0[erb_size..erb_size + spec.len()].copy_from_slice(&spec);
        let mut planner = FftPlanner::<f32>::new();
        let (fwd, inv) = (planner.plan_fft_forward(N), planner.plan_fft_inverse(N));
        log::info!("load denoiser: {} ms", t.elapsed().as_millis());
        Ok(Denoiser {
            session,
            state0,
            window: vorbis(N),
            fwd,
            inv,
        })
    }

    /// Cleaned speech, 48 kHz in and out, the same length.
    pub fn run(&mut self, x: &[f32], attenuation_db: f32) -> Result<Vec<f32>> {
        let len = x.len();
        if len < N {
            return Ok(x.to_vec());
        }
        // the network answers 4 hops late: room after the end, so the last of the speech is not lost
        let mut src = x.to_vec();
        src.extend(std::iter::repeat_n(0f32, 2 * N));
        // centred frames: half a window reflected at each edge
        let half = N / 2;
        let n = src.len();
        let mut p = Vec::with_capacity(n + N);
        for i in (1..=half).rev() {
            p.push(src[i]);
        }
        p.extend_from_slice(&src);
        for i in 0..half {
            p.push(src[n - 2 - i]);
        }
        let frames = 1 + (p.len() - N) / HOP;

        let mut noisy = vec![Complex32::new(0.0, 0.0); frames * BINS];
        let mut clean = vec![Complex32::new(0.0, 0.0); frames * BINS];
        let mut buf = vec![Complex32::new(0.0, 0.0); N];
        let mut state = self.state0.clone();
        let mut spec_in = vec![0f32; BINS * 2];
        for f in 0..frames {
            for k in 0..N {
                buf[k] = Complex32::new(p[f * HOP + k] * self.window[k], 0.0);
            }
            self.fwd.process(&mut buf);
            for k in 0..BINS {
                noisy[f * BINS + k] = buf[k];
                spec_in[2 * k] = buf[k].re;
                spec_in[2 * k + 1] = buf[k].im;
            }
            let out = self.session.run(ort::inputs![
                "spec" => Tensor::from_array(([1usize, 1, BINS, 2], spec_in.clone()))?,
                "state_in" => Tensor::from_array(([state.len()], state))?
            ])?;
            let (_, e) = out["spec_e"].try_extract_tensor::<f32>()?;
            for k in 0..BINS {
                clean[f * BINS + k] = Complex32::new(e[2 * k], e[2 * k + 1]);
            }
            let (_, s) = out["state_out"].try_extract_tensor::<f32>()?;
            state = s.to_vec();
        }
        // the attenuation limit: some of the original (4 frames earlier, where the network's answer
        // for it lies) under the cleaned sound
        if attenuation_db > 0.0 && attenuation_db.is_finite() {
            let a = 10f32.powf(-attenuation_db / 20.0);
            for f in 0..frames {
                for k in 0..BINS {
                    let orig = if f >= 4 {
                        noisy[(f - 4) * BINS + k]
                    } else {
                        Complex32::new(0.0, 0.0)
                    };
                    clean[f * BINS + k] = orig * a + clean[f * BINS + k] * (1.0 - a);
                }
            }
        }
        // inverse: each frame's full spectrum (mirrored), windowed again, overlapped and divided by
        // the summed squared window
        let total = N + (frames - 1) * HOP;
        let mut y = vec![0f32; total];
        let mut den = vec![0f32; total];
        for f in 0..frames {
            for k in 0..BINS {
                buf[k] = clean[f * BINS + k];
            }
            buf[0].im = 0.0;
            buf[N / 2].im = 0.0;
            for k in 1..N / 2 {
                buf[N - k] = buf[k].conj();
            }
            self.inv.process(&mut buf);
            for k in 0..N {
                let w = self.window[k];
                y[f * HOP + k] += buf[k].re / N as f32 * w;
                den[f * HOP + k] += w * w;
            }
        }
        for i in 0..total {
            if den[i] > 0.0 {
                y[i] /= den[i];
            }
        }
        // the centring undone, then 2 windows earlier (4 hops): back in time with the input
        let shift = 2 * N;
        let start = half + shift;
        let mut out: Vec<f32> = y.get(start..).map(|s| s.to_vec()).unwrap_or_default();
        out.resize(len, 0.0);
        Ok(out)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn vorbis_window_is_power_complementary() {
        // with hop N/2 the squared windows add up to 1 (what makes the overlap-add exact)
        let w = vorbis(N);
        for i in 0..HOP {
            let s = w[i] * w[i] + w[i + HOP] * w[i + HOP];
            assert!((s - 1.0).abs() < 1e-5, "{i}: {s}");
        }
    }

    // ---- BUG-DENOISE.1: one shared resource with legacy fallback ----

    fn sandbox(tag: &str) -> PathBuf {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let d = std::env::temp_dir().join(format!(
            "pockettts_denoise_resolver_{}_{}_{}",
            std::process::id(),
            tag,
            nanos
        ));
        std::fs::create_dir_all(&d).unwrap();
        d
    }

    fn put_file(path: &Path) {
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, b"fake-onnx").unwrap();
    }

    fn put_dir(path: &Path) {
        std::fs::create_dir_all(path).unwrap();
    }

    #[test]
    fn shared_wins_for_fast_and_slow() {
        let base = sandbox("shared_wins");
        let models = base.join("models");
        let shared = models.join(MODEL_SUBDIR).join(MODEL_FILE);
        put_file(&shared);
        for name in ["ru-v2-fast", "ru-v2-slow"] {
            let model = models.join(name);
            put_file(&model.join(MODEL_FILE)); // legacy exists too
            let r = resolve(&model);
            assert!(r.is_found(), "{name}: {r:?}");
            let (path, source) = r.found().unwrap();
            assert_eq!(source, DenoiseSource::Shared);
            assert_eq!(path, shared);
        }
    }

    #[test]
    fn legacy_only_works_for_fast_and_slow() {
        let base = sandbox("legacy_only");
        let models = base.join("models");
        for name in ["ru-v2-fast", "ru-v2-slow"] {
            let model = models.join(name);
            put_file(&model.join(MODEL_FILE));
            let r = resolve(&model);
            assert!(r.is_found(), "{name}: {r:?}");
            let (path, source) = r.found().unwrap();
            assert_eq!(source, DenoiseSource::Legacy);
            assert_eq!(path, model.join(MODEL_FILE));
        }
    }

    #[test]
    fn custom_model_uses_sibling_shared_else_legacy() {
        let base = sandbox("custom");
        let shared = base.join(MODEL_SUBDIR).join(MODEL_FILE);
        let model = base.join("my-voice");
        put_file(&model.join(MODEL_FILE));
        // no shared yet: legacy of the selected model
        let r = resolve(&model);
        assert_eq!(r.found().unwrap().1, DenoiseSource::Legacy);
        // shared appears: it has priority
        put_file(&shared);
        let r = resolve(&model);
        assert_eq!(r.found().unwrap().1, DenoiseSource::Shared);
        assert_eq!(r.found().unwrap().0, shared);
    }

    #[test]
    fn missing_reports_both_expected_paths() {
        let base = sandbox("missing");
        let model = base.join("models").join("ru-v2-fast");
        put_dir(&model);
        let r = resolve(&model);
        assert!(r.is_missing(), "{r:?}");
        let p = r.paths();
        assert_eq!(
            p.shared.as_deref(),
            Some(
                base.join("models")
                    .join(MODEL_SUBDIR)
                    .join(MODEL_FILE)
                    .as_path()
            )
        );
        assert_eq!(p.legacy, model.join(MODEL_FILE));
    }

    #[test]
    fn shared_directory_is_failed_not_legacy() {
        let base = sandbox("shared_dir");
        let model = base.join("models").join("ru-v2-slow");
        put_file(&model.join(MODEL_FILE)); // valid legacy must NOT be used
        let shared = base.join("models").join(MODEL_SUBDIR).join(MODEL_FILE);
        put_dir(&shared);
        match resolve(&model) {
            DenoiseResolution::Invalid {
                path,
                source,
                reason,
                ..
            } => {
                assert_eq!(source, DenoiseSource::Shared);
                assert_eq!(path, shared);
                assert!(reason.contains("каталог"), "{reason}");
            }
            other => panic!("ожидался Invalid shared, получено {other:?}"),
        }
    }

    #[test]
    fn legacy_directory_is_invalid() {
        let base = sandbox("legacy_dir");
        let model = base.join("models").join("ru-v2-fast");
        put_dir(&model.join(MODEL_FILE));
        match resolve(&model) {
            DenoiseResolution::Invalid {
                path,
                source,
                reason,
                ..
            } => {
                assert_eq!(source, DenoiseSource::Legacy);
                assert_eq!(path, model.join(MODEL_FILE));
                assert!(reason.contains("каталог"), "{reason}");
            }
            other => panic!("ожидался Invalid legacy, получено {other:?}"),
        }
    }

    #[test]
    fn another_models_legacy_is_never_used() {
        let base = sandbox("other_model");
        let models = base.join("models");
        put_file(&models.join("ru-v2-fast").join(MODEL_FILE));
        let slow = models.join("ru-v2-slow");
        put_dir(&slow);
        let r = resolve(&slow);
        assert!(
            r.is_missing(),
            "чужая модель не должна подхватываться: {r:?}"
        );
    }

    #[test]
    fn root_model_has_no_shared_candidate() {
        if cfg!(windows) {
            let p = paths_for(Path::new("C:\\"));
            assert!(p.shared.is_none(), "{p:?}");
            assert_eq!(p.legacy, Path::new("C:\\").join(MODEL_FILE));
        }
    }

    #[test]
    fn relative_model_derives_shared_from_its_parent() {
        let p = paths_for(Path::new("models").join("ru-v2-fast").as_path());
        assert_eq!(
            p.shared,
            Some(Path::new("models").join(MODEL_SUBDIR).join(MODEL_FILE))
        );
    }

    /// DENOISER=…/dpdfnet2_48khz_hr.onnx IN=… (48 kHz f32 raw) OUT=… ORT_DYLIB_PATH=…
    /// cargo test -p shtorm-engine --release --lib denoise_file -- --ignored --nocapture
    #[test]
    #[ignore]
    fn denoise_file() {
        let Ok(m) = std::env::var("DENOISER") else {
            return;
        };
        let input = std::fs::read(std::env::var("IN").unwrap()).unwrap();
        let x: Vec<f32> = input
            .as_chunks::<4>()
            .0
            .iter()
            .map(|b| f32::from_le_bytes([b[0], b[1], b[2], b[3]]))
            .collect();
        let mut d = Denoiser::load(Path::new(&m), 1).unwrap();
        let t = std::time::Instant::now();
        let y = d.run(&x, ATTENUATION_LIMIT_DB).unwrap();
        eprintln!(
            "{:.2} s of sound in {:.2} s",
            x.len() as f32 / RATE as f32,
            t.elapsed().as_secs_f32()
        );
        assert_eq!(y.len(), x.len());
        let bytes: Vec<u8> = y.iter().flat_map(|v| v.to_le_bytes()).collect();
        std::fs::write(std::env::var("OUT").unwrap(), bytes).unwrap();
    }
}
