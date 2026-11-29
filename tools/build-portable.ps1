# Build a portable PocketTTS-GUI-Rust distribution for Windows x64.
#
# Safety policy:
#   * Only the project sources and the explicitly passed destination are touched.
#   * The destination must be a NEW directory OUTSIDE the source repository.
#   * No Remove-Item / rmdir / git clean / recursive deletion is used anywhere.
#   * If a check fails, the partially created destination is left in place for
#     inspection; do not reuse it, choose a new path.
#
# G6.5: the app is named PocketTTS-GUI-Rust; destination directories must use
# the new name (e.g. PocketTTS-GUI-Rust-Portable-<date>-<tag>). Destinations
# still carrying the old ShtormTTS-Portable name are rejected.
#
# Example:
#   powershell -ExecutionPolicy Bypass -File tools\build-portable.ps1 `
#     -Destination C:\PocketTTS-GUI-Rust\dist\PocketTTS-GUI-Rust-Portable-2026-11-12 `
#     -ModelsDir C:\Users\<user>\Downloads\pocket_tts_android\build\onnx `
#     -Ffmpeg C:\PocketTTS-GUI\ffmpeg\ffmpeg.exe `
#     -VoiceFile "C:\PocketTTS-GUI\examples\Microsoft Brian Speed 1.wav"

[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Destination,
    [string]$ModelsDir = "",
    [string]$Ffmpeg = "",
    [string]$VoiceFile = "",
    [string]$VcRuntimeDir = "",
    [switch]$SkipModels,
    [switch]$SkipCuda,
    [switch]$SkipFfmpeg,
    [switch]$SkipInt8Models,
    # BUG-DENOISE (P1 ревью №1): стандартный ПОЛНОЦЕННЫЙ комплект ОБЯЗАН
    # содержать проверенную модель очистки DPDFNet для Fast и Slow —
    # отсутствие файла в каталоге модели источника ОСТАНАВЛИВАЕТ сборку с
    # инструкцией. Этот флаг — явный облегчённый/диагностический режим БЕЗ
    # денойзера (приложение тогда честно сообщает «модель отсутствует»).
    [switch]$SkipDenoiser,
    # G6.8: не включать PocketTTS-GUI-Rust-cpu.exe (программный рендер GUI
    # без OpenGL). По умолчанию комплект содержит ОБА EXE.
    [switch]$SkipCpuExe,
    # SRT.8: не включать SRT-версии EXE (+SoundTouchDLL) в комплект.
    [switch]$SkipSrtExe,
    [switch]$HardLinkPayload,
    [ValidateSet("release", "debug")][string]$Configuration = "release"
)

$ErrorActionPreference = "Stop"

$repo = [IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot)).TrimEnd('\')
$dest = [IO.Path]::GetFullPath($Destination).TrimEnd('\')

if (Test-Path -LiteralPath $dest) {
    throw "Destination already exists (refusing to overwrite/clean): $dest"
}
# G6.5: не выпускать комплекты под прежним именем приложения
$destLeaf = Split-Path -Leaf $dest
if ($destLeaf -like '*ShtormTTS-Portable*') {
    throw "Destination uses the retired app name: $destLeaf (use PocketTTS-GUI-Rust-Portable-*)"
}
if ($dest -ieq $repo -or $dest.StartsWith($repo + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "Destination must be OUTSIDE the source repository for a true portable test: $dest"
}
if ($repo.StartsWith($dest + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
    throw "Destination must not be an ancestor of the source repository: $dest"
}
$rootOfDest = [IO.Path]::GetPathRoot($dest)
if ($dest.TrimEnd('\') -ieq $rootOfDest.TrimEnd('\')) {
    throw "Destination must not be a drive root: $dest"
}

$parent = Split-Path -Parent $dest
if (-not (Test-Path -LiteralPath $parent)) {
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
}
New-Item -ItemType Directory -Path $dest | Out-Null

$templateDir = Join-Path $repo "tools\portable"
if (-not (Test-Path -LiteralPath $templateDir)) {
    throw "Portable templates missing: $templateDir"
}
$script:copied = New-Object System.Collections.ArrayList

function Ensure-Dir([string]$relative) {
    $p = Join-Path $dest $relative
    if (-not (Test-Path -LiteralPath $p)) {
        New-Item -ItemType Directory -Path $p | Out-Null
    }
}

function Write-Utf8NoBom([string]$path, [string]$text) {
    $enc = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($path, $text, $enc)
}

function Copy-Verified([string]$src, [string]$dst, [switch]$HardLink) {
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) {
        throw "Missing source file: $src"
    }
    $d = Split-Path -Parent $dst
    if (-not (Test-Path -LiteralPath $d)) {
        New-Item -ItemType Directory -Path $d | Out-Null
    }
    $linked = $false
    if ($HardLink -and $HardLinkPayload) {
        $srcRoot = [IO.Path]::GetPathRoot($src)
        $dstRoot = [IO.Path]::GetPathRoot($dst)
        if ($srcRoot -ieq $dstRoot) {
            New-Item -ItemType HardLink -Path $dst -Target $src | Out-Null
            $linked = $true
        }
    }
    if (-not $linked) {
        Copy-Item -LiteralPath $src -Destination $dst
    }
    $s = Get-Item -LiteralPath $src
    $t = Get-Item -LiteralPath $dst
    if ($s.Length -ne $t.Length) {
        throw "Size mismatch after copy: $src -> $dst ($($s.Length) vs $($t.Length))"
    }
    $sh = (Get-FileHash -LiteralPath $src -Algorithm SHA256).Hash
    $th = (Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash
    if ($sh -ne $th) {
        throw "SHA256 mismatch after copy: $src -> $dst"
    }
    [void]$script:copied.Add([pscustomobject]@{
        Source = $src
        Path = $dst
        Size = $t.Length
        SHA256 = $th
    })
}

function Copy-Template([string]$name, [string]$relative) {
    $src = Join-Path $templateDir $name
    $dst = Join-Path $dest $relative
    Copy-Verified $src $dst
}

# --- project metadata ---
$versionLine = Select-String -LiteralPath (Join-Path $repo "Cargo.toml") -Pattern '^\s*version\s*=\s*"([^"]+)"' | Select-Object -First 1
$version = if ($versionLine) { $versionLine.Matches[0].Groups[1].Value } else { "unknown" }
$commit = "unknown"
$gitDirty = $true
try {
    $commit = (& git -C $repo rev-parse HEAD).Trim()
    # untracked diagnostics in out/ do not make the source tree dirty
    $gitDirty = ((& git -C $repo status --porcelain --untracked-files=no) -join "`n").Trim().Length -gt 0
} catch {
    Write-Host "WARNING: git metadata unavailable: $_"
}

# --- build the GUI binary ---
$cargo = (Get-Command cargo -ErrorAction SilentlyContinue).Source
if (-not $cargo) {
    $cargo = Join-Path $env:USERPROFILE ".cargo\bin\cargo.exe"
}
if (-not (Test-Path -LiteralPath $cargo)) {
    throw "cargo not found (PATH or %USERPROFILE%\.cargo\bin\cargo.exe)"
}
Push-Location $repo
try {
    if ($Configuration -eq "release") {
        & $cargo build --release --bin PocketTTS-GUI-Rust
    } else {
        & $cargo build --bin PocketTTS-GUI-Rust
    }
    if ($LASTEXITCODE -ne 0) {
        throw "cargo build failed with exit code $LASTEXITCODE"
    }
} finally {
    Pop-Location
}
$exeSrc = Join-Path $repo ("target\" + $Configuration + "\PocketTTS-GUI-Rust.exe")
if (-not (Test-Path -LiteralPath $exeSrc -PathType Leaf)) {
    throw "Built GUI exe not found: $exeSrc"
}

# G6.8: второй EXE — полностью программная отрисовка GUI (без OpenGL/D3D/GPU),
# для машин, где glow-рантайм не может создать GL-контекст. Собирается своей
# feature-конфигурацией (eframe в бинарнике отсутствует).
$cpuExeSrc = $null
if (-not $SkipCpuExe) {
    Push-Location $repo
    try {
        & $cargo build --release --no-default-features --features sw --bin PocketTTS-GUI-Rust-cpu
        if ($LASTEXITCODE -ne 0) {
            throw "cargo build (cpu exe) failed with exit code $LASTEXITCODE"
        }
    } finally {
        Pop-Location
    }
    $cpuExeSrc = Join-Path $repo "target\release\PocketTTS-GUI-Rust-cpu.exe"
    if (-not (Test-Path -LiteralPath $cpuExeSrc -PathType Leaf)) {
        throw "Built CPU GUI exe not found: $cpuExeSrc"
    }
}

# SRT.8: SRT-версии — озвучка субтитров (glow + программный рендер) и
# SoundTouchDLL.dll (динамическая, LGPL 2.1; исходник и NOTICE — в
# third_party/soundtouch репозитория).
$srtExeSrc = $null
$srtCpuExeSrc = $null
$soundTouchDll = Join-Path $repo "third_party\soundtouch\SoundTouchDLL.dll"
if (-not $SkipSrtExe) {
    Push-Location $repo
    try {
        & $cargo build --release --bin PocketTTS-GUI-Rust-srt
        if ($LASTEXITCODE -ne 0) {
            throw "cargo build (srt exe) failed with exit code $LASTEXITCODE"
        }
        & $cargo build --release --no-default-features --features sw --bin PocketTTS-GUI-Rust-srt-cpu
        if ($LASTEXITCODE -ne 0) {
            throw "cargo build (srt-cpu exe) failed with exit code $LASTEXITCODE"
        }
    } finally {
        Pop-Location
    }
    $srtExeSrc = Join-Path $repo "target\release\PocketTTS-GUI-Rust-srt.exe"
    $srtCpuExeSrc = Join-Path $repo "target\release\PocketTTS-GUI-Rust-srt-cpu.exe"
    if (-not (Test-Path -LiteralPath $srtExeSrc -PathType Leaf)) { throw "Built SRT exe not found: $srtExeSrc" }
    if (-not (Test-Path -LiteralPath $srtCpuExeSrc -PathType Leaf)) { throw "Built SRT cpu exe not found: $srtCpuExeSrc" }
    if (-not (Test-Path -LiteralPath $soundTouchDll -PathType Leaf)) { throw "SoundTouchDLL.dll not found: $soundTouchDll" }
}

# --- dependency sources ---
$cpuRoot = Join-Path $repo "deps\ort-cpu\onnxruntime-win-x64-1.23.2"
$cpuLib = Join-Path $cpuRoot "lib"
$cudaSrc = Join-Path $repo "deps\portable"
$cpuVersion = (Get-Content -LiteralPath (Join-Path $cpuRoot "VERSION_NUMBER") -Raw).Trim()

# Microsoft Visual C++ runtime: the exe and ORT DLLs import these. They are
# redistributable, and bundling them next to the exe avoids requiring a
# separately installed VC++ Redistributable on a clean Windows machine.
$vcFiles = @("msvcp140.dll", "msvcp140_1.dll", "vcruntime140.dll", "vcruntime140_1.dll")
if ($VcRuntimeDir) {
    $vcDir = [IO.Path]::GetFullPath($VcRuntimeDir)
} else {
    $vcDir = Join-Path $env:WINDIR "System32"
}
foreach ($f in $vcFiles) {
    if (-not (Test-Path -LiteralPath (Join-Path $vcDir $f) -PathType Leaf)) {
        throw "Visual C++ runtime DLL missing: $($vcDir)\$f (use -VcRuntimeDir)"
    }
}

$requiredCuda = @(
    "onnxruntime.dll",
    "onnxruntime_providers_cuda.dll",
    "onnxruntime_providers_shared.dll",
    "cudart64_12.dll",
    "cublas64_12.dll",
    "cublasLt64_12.dll",
    "cudnn64_9.dll",
    "cudnn_adv64_9.dll",
    "cudnn_cnn64_9.dll",
    "cudnn_engines_precompiled64_9.dll",
    "cudnn_engines_runtime_compiled64_9.dll",
    "cudnn_graph64_9.dll",
    "cudnn_heuristic64_9.dll",
    "cudnn_ops64_9.dll",
    "cufft64_11.dll"
)

$modelFiles = @(
    "flow_lm_main.onnx",
    "flow_lm_flow.onnx",
    "mimi_decoder.onnx",
    "mimi_encoder.onnx",
    "text_conditioner.onnx",
    "tokenizer.model"
)

# BUG-DENOISE.1: DPDFNet — ОДИН общий файл рядом с каталогами моделей
# (models\denoiser\dpdfnet2_48khz_hr.onnx), а не две копии в Fast/Slow.
# Скрипт принимает и прежнюю структуру источников: если общего файла нет,
# детерминированно берётся legacy из ru-v2-fast, иначе из ru-v2-slow.
# Хеш фиксирован; выбранный источник с неверным хешем останавливает сборку
# (без молчаливого переключения на другой источник).
$denoiserSubdir = "denoiser"
$denoiserFile = "dpdfnet2_48khz_hr.onnx"
$denoiserSha256 = "7F0575A5CEC0BA4FFD8F8BD657E06D007E4CCDD955D76FAAB922B9D3291DC14B"
$denoiserSourceUrl = "https://huggingface.co/Ceva-IP/DPDFNet/tree/main/onnx"
$denoiserSrc = $null
$denoiserSourceKind = "not bundled"

# G6.3: три квантованных графа на модель (main/flow/decoder); encoder/text
# INT8-версий не имеют и всегда берутся FP32. -SkipInt8Models — компактный
# комплект без режима INT8.
$int8ModelFiles = @(
    "flow_lm_main_int8.onnx",
    "flow_lm_flow_int8.onnx",
    "mimi_decoder_int8.onnx"
)

# SRT.10: runtime.json (char_rules Standard-режима, файлы пользователя из G7)
# лежит в репозитории models-config/, а не в каталоге моделей; предыдущий
# полный комплект (g7) содержал его в models/<model>/ — сохраняем структуру.
$runtimeConfigFiles = @("ru-v2-fast", "ru-v2-slow") | ForEach-Object {
    Join-Path $repo ("models-config\" + $_ + "\runtime.json")
}

if (-not $SkipModels) {
    if ($ModelsDir) {
        $modelsRoot = [IO.Path]::GetFullPath($ModelsDir)
    } else {
        $modelsRoot = Join-Path $repo "deps\models"
        if (-not (Test-Path -LiteralPath $modelsRoot)) {
            throw "ModelsDir not specified and deps\models does not exist"
        }
    }
    foreach ($m in @("ru-v2-fast", "ru-v2-slow")) {
        $dir = Join-Path $modelsRoot $m
        if (-not (Test-Path -LiteralPath $dir)) {
            throw "Model directory missing: $dir"
        }
        foreach ($f in $modelFiles) {
            if (-not (Test-Path -LiteralPath (Join-Path $dir $f) -PathType Leaf)) {
                throw "Model file missing: $($dir)\$f"
            }
        }
        $rcfg = Join-Path $repo ("models-config\" + $m + "\runtime.json")
        if (-not (Test-Path -LiteralPath $rcfg -PathType Leaf)) {
            throw "runtime.json (char_rules) missing: $rcfg"
        }
        if (-not $SkipInt8Models) {
            foreach ($f in $int8ModelFiles) {
                if (-not (Test-Path -LiteralPath (Join-Path $dir $f) -PathType Leaf)) {
                    throw "INT8 model file missing: $($dir)\$f (use -SkipInt8Models for an FP32-only kit)"
                }
            }
        }
    }

    # BUG-DENOISE.1: проверить/выбрать ОДИН источник DPDFNet ДО копирования
    # большого payload. Приоритет: models\denoiser\ (shared), затем legacy
    # ru-v2-fast, затем legacy ru-v2-slow. Если выбранный путь существует, но
    # не является обычным файлом или хеш неверен — отказ (не переключаемся
    # на следующий источник: повреждённый shared не маскируется legacy).
    if ($SkipDenoiser) {
        Write-Host "Denoiser : SKIPPED BY REQUEST (-SkipDenoiser, light kit; denoise will report missing model)"
        $denoiserSourceKind = "skipped (-SkipDenoiser)"
    } else {
        $candidates = @(
            [pscustomobject]@{ Path = (Join-Path (Join-Path $modelsRoot $denoiserSubdir) $denoiserFile); Kind = "shared" },
            [pscustomobject]@{ Path = (Join-Path (Join-Path $modelsRoot "ru-v2-fast") $denoiserFile); Kind = "legacy-fast" },
            [pscustomobject]@{ Path = (Join-Path (Join-Path $modelsRoot "ru-v2-slow") $denoiserFile); Kind = "legacy-slow" }
        )
        $selected = $null
        foreach ($c in $candidates) {
            if (Test-Path -LiteralPath $c.Path) { $selected = $c; break }
        }
        if (-not $selected) {
            throw @"
Denoiser model missing. The STANDARD FULL portable kit requires exactly ONE
official DPDFNet speech-enhancement file. Checked (in priority order):
  shared (preferred): $($candidates[0].Path)
  legacy-fast:        $($candidates[1].Path)
  legacy-slow:        $($candidates[2].Path)
  File:    $denoiserFile
  Size:    10493337 bytes
  SHA256:  $denoiserSha256
  Source:  $denoiserSourceUrl
  License: Apache-2.0 (full text: tools/portable/DPDFNet-Apache-2.0.txt)
Put the official file into models\denoiser\ (preferred) or into ONE of the
legacy model directories, then re-run the build. For an explicit light kit
WITHOUT denoise pass -SkipDenoiser (the application reports the model missing).
"@
        }
        if (-not (Test-Path -LiteralPath $selected.Path -PathType Leaf)) {
            throw "Denoiser source is not a regular file: $($selected.Path) [$($selected.Kind)]. Refusing to build; no fallback to another source."
        }
        $denoiserHash = (Get-FileHash -LiteralPath $selected.Path -Algorithm SHA256).Hash
        if ($denoiserHash -ne $denoiserSha256) {
            throw "Denoiser SHA256 mismatch: $($selected.Path) [$($selected.Kind)] ($denoiserHash, expected $denoiserSha256). Refusing to fall back to another source; use the official file from $denoiserSourceUrl"
        }
        $denoiserSrc = $selected.Path
        $denoiserSourceKind = $selected.Kind
        Write-Host "Denoiser source : $denoiserSourceKind ($denoiserSrc), SHA256 OK"
    }
}

if (-not $SkipFfmpeg) {
    if ($Ffmpeg) {
        $ffmpegSrc = [IO.Path]::GetFullPath($Ffmpeg)
    } else {
        $c1 = Join-Path $repo "deps\ffmpeg\ffmpeg.exe"
        $c2 = Join-Path $repo "ffmpeg\ffmpeg.exe"
        if (Test-Path -LiteralPath $c1) { $ffmpegSrc = $c1 }
        elseif (Test-Path -LiteralPath $c2) { $ffmpegSrc = $c2 }
        else { throw "Ffmpeg not specified and no deps\ffmpeg\ffmpeg.exe" }
    }
    if (-not (Test-Path -LiteralPath $ffmpegSrc -PathType Leaf)) {
        throw "ffmpeg.exe not found: $ffmpegSrc"
    }
}

if ($VoiceFile) {
    $voiceSrc = [IO.Path]::GetFullPath($VoiceFile)
    if (-not (Test-Path -LiteralPath $voiceSrc -PathType Leaf)) {
        throw "Voice file not found: $voiceSrc"
    }
    if (-not $voiceSrc.ToLowerInvariant().EndsWith(".wav")) {
        throw "Voice file must be WAV: $voiceSrc"
    }
}

# --- layout ---
foreach ($d in @(
    "onnxruntime\cpu",
    "onnxruntime\cuda",
    "ffmpeg",
    "models",
    "input",
    "output",
    "voice",
    "docs",
    "LICENSES"
)) {
    Ensure-Dir $d
}

# --- binaries ---
Copy-Verified $exeSrc (Join-Path $dest "PocketTTS-GUI-Rust.exe")
if ($cpuExeSrc) {
    Copy-Verified $cpuExeSrc (Join-Path $dest "PocketTTS-GUI-Rust-cpu.exe")
}
if ($srtExeSrc) {
    Copy-Verified $srtExeSrc (Join-Path $dest "PocketTTS-GUI-Rust-srt.exe")
    Copy-Verified $srtCpuExeSrc (Join-Path $dest "PocketTTS-GUI-Rust-srt-cpu.exe")
    # DLL рядом с exe (runtime LoadLibraryW); лицензия и NOTICE LGPL 2.1
    Copy-Verified $soundTouchDll (Join-Path $dest "SoundTouchDLL.dll")
    Copy-Verified (Join-Path $repo "third_party\soundtouch\LGPL-2.1.txt") (Join-Path $dest "LICENSES\SoundTouch-LGPL-2.1.txt")
    Copy-Verified (Join-Path $repo "third_party\soundtouch\NOTICE.txt") (Join-Path $dest "LICENSES\SoundTouch-NOTICE.txt")
}
foreach ($f in $vcFiles) {
    Copy-Verified (Join-Path $vcDir $f) (Join-Path $dest $f)
}
Copy-Verified (Join-Path $cpuLib "onnxruntime.dll") (Join-Path $dest "onnxruntime\cpu\onnxruntime.dll") -HardLink
Copy-Verified (Join-Path $cpuLib "onnxruntime_providers_shared.dll") (Join-Path $dest "onnxruntime\cpu\onnxruntime_providers_shared.dll") -HardLink

if (-not $SkipCuda) {
    foreach ($name in $requiredCuda) {
        Copy-Verified (Join-Path $cudaSrc $name) (Join-Path $dest "onnxruntime\cuda\$name") -HardLink
    }
}

if (-not $SkipFfmpeg) {
    Copy-Verified $ffmpegSrc (Join-Path $dest "ffmpeg\ffmpeg.exe") -HardLink
}

if (-not $SkipModels) {
    foreach ($m in @("ru-v2-fast", "ru-v2-slow")) {
        Ensure-Dir ("models\" + $m)
        foreach ($f in $modelFiles) {
            Copy-Verified (Join-Path $modelsRoot "$m\$f") (Join-Path $dest "models\$m\$f") -HardLink
        }
        # SRT.10: runtime.json — из репозитория (models-config), как в g7
        Copy-Verified (Join-Path $repo ("models-config\" + $m + "\runtime.json")) (Join-Path $dest "models\$m\runtime.json")
        if (-not $SkipInt8Models) {
            foreach ($f in $int8ModelFiles) {
                Copy-Verified (Join-Path $modelsRoot "$m\$f") (Join-Path $dest "models\$m\$f") -HardLink
            }
        }
    }
    # BUG-DENOISE.1: ровно одна общая копия; в каталогах Fast/Slow DPDFNet нет.
    if (-not $SkipDenoiser) {
        Ensure-Dir ("models\" + $denoiserSubdir)
        Copy-Verified $denoiserSrc (Join-Path $dest ("models\" + $denoiserSubdir + "\" + $denoiserFile)) -HardLink
        Write-Host "Denoiser : bundled once as models\$denoiserSubdir\$denoiserFile (source: $denoiserSourceKind, SHA256 OK)"
    }
} else {
    Write-Utf8NoBom (Join-Path $dest "models\README-MISSING.txt") @"
Models were intentionally skipped (-SkipModels).
Place FP32 ru-v2-fast and ru-v2-slow directories here (FP32 graphs are the
default). For the INT8 mode also add flow_lm_main_int8.onnx,
flow_lm_flow_int8.onnx and mimi_decoder_int8.onnx into each model directory.
The optional speech-cleaning model dpdfnet2_48khz_hr.onnx (DPDFNet,
Apache-2.0, https://huggingface.co/Ceva-IP/DPDFNet/tree/main/onnx,
SHA256 7F0575A5CEC0BA4FFD8F8BD657E06D007E4CCDD955D76FAAB922B9D3291DC14B)
is ONE shared file in models\denoiser\ (preferred; legacy copy in a model
directory is accepted). Without it the "Очистка звука (DPDFNet)" checkbox
reports the model as missing.
"@
}

if ($VoiceFile) {
    Copy-Verified $voiceSrc (Join-Path $dest "voice\reference.wav")
} else {
    Copy-Template "VOICE-README.txt" "voice\README.txt"
}

# --- settings and examples ---
Copy-Template "settings.json" "PocketTTS-GUI-Rust.json"
Copy-Template "settings.json" "PocketTTS-GUI-Rust.example.json"
Copy-Template "example.txt" "input\example.txt"
Copy-Template "README.txt" "README-PORTABLE.txt"
Copy-Template "THIRD_PARTY_NOTICES.md" "THIRD_PARTY_NOTICES.md"
Copy-Template "NVIDIA-CUDA-NOTICE.txt" "LICENSES\NVIDIA-CUDA-NOTICE.txt"
Copy-Template "FFmpeg-NOTICE.txt" "LICENSES\FFmpeg-NOTICE.txt"
Copy-Template "MODEL-NOTICE.txt" "LICENSES\MODEL-NOTICE.txt"
Copy-Template "MSVC-RUNTIME-NOTICE.txt" "LICENSES\MSVC-RUNTIME-NOTICE.txt"
# BUG-DENOISE: полный текст Apache-2.0 — только когда модель очистки
# действительно входит в комплект (лицензия сопровождает файл модели)
if (-not $SkipModels -and -not $SkipDenoiser) {
    Copy-Template "DPDFNet-Apache-2.0.txt" "LICENSES\DPDFNet-Apache-2.0.txt"
}

$doc = Join-Path $repo "docs\PORTABLE_BUILD.md"
if (-not (Test-Path -LiteralPath $doc -PathType Leaf)) {
    throw "Documentation missing: $doc"
}
Copy-Verified $doc (Join-Path $dest "docs\PORTABLE_BUILD.md")

# --- licenses ---
Copy-Verified (Join-Path $repo "LICENSE-TERATTS-ANDROID") (Join-Path $dest "LICENSES\GPL-3.0.txt")
Copy-Verified (Join-Path $cpuRoot "LICENSE") (Join-Path $dest "LICENSES\ONNX-Runtime-LICENSE.txt")
Copy-Verified (Join-Path $cpuRoot "ThirdPartyNotices.txt") (Join-Path $dest "LICENSES\ONNX-Runtime-ThirdPartyNotices.txt")
Copy-Verified (Join-Path $cpuRoot "VERSION_NUMBER") (Join-Path $dest "LICENSES\ONNX-Runtime-VERSION.txt")
Copy-Verified (Join-Path $repo "LICENSE-TERATTS-ANDROID") (Join-Path $dest "LICENSES\FFmpeg-GPLv3.txt")
Copy-Verified (Join-Path $repo "Cargo.lock") (Join-Path $dest "LICENSES\Rust-Cargo.lock.txt")

Write-Utf8NoBom (Join-Path $dest "output\README.txt") @"
Generated audio files are written here by default.
Existing files are NOT overwritten by default: an existing result is skipped.
With the explicit "overwrite existing files" option enabled, a finished file
is replaced atomically only after a successful synthesis; on error/cancel the
old file is left intact.
"@

# --- required files check ---
$required = @(
    "PocketTTS-GUI-Rust.exe",
    "PocketTTS-GUI-Rust.json",
    "PocketTTS-GUI-Rust.example.json",
    "onnxruntime\cpu\onnxruntime.dll",
    "onnxruntime\cpu\onnxruntime_providers_shared.dll",
    "README-PORTABLE.txt",
    "THIRD_PARTY_NOTICES.md",
    "docs\PORTABLE_BUILD.md",
    "LICENSES\GPL-3.0.txt",
    "LICENSES\ONNX-Runtime-LICENSE.txt",
    "LICENSES\ONNX-Runtime-ThirdPartyNotices.txt",
    "LICENSES\FFmpeg-GPLv3.txt",
    "LICENSES\NVIDIA-CUDA-NOTICE.txt",
    "LICENSES\MODEL-NOTICE.txt",
    "LICENSES\MSVC-RUNTIME-NOTICE.txt",
    "msvcp140.dll",
    "msvcp140_1.dll",
    "vcruntime140.dll",
    "vcruntime140_1.dll"
)
if (-not $SkipCuda) {
    foreach ($name in $requiredCuda) {
        $required += "onnxruntime\cuda\$name"
    }
}
if (-not $SkipFfmpeg) {
    $required += "ffmpeg\ffmpeg.exe"
}
if (-not $SkipModels) {
    foreach ($m in @("ru-v2-fast", "ru-v2-slow")) {
        foreach ($f in $modelFiles) {
            $required += "models\$m\$f"
        }
        $required += "models\$m\runtime.json"
    }
    # BUG-DENOISE.1: ровно один общий файл + лицензия (не в Fast/Slow)
    if (-not $SkipDenoiser) {
        $required += ("models\" + $denoiserSubdir + "\" + $denoiserFile)
        $required += "LICENSES\DPDFNet-Apache-2.0.txt"
    }
}
foreach ($rel in $required) {
    $p = Join-Path $dest $rel
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) {
        throw "Required file missing in distribution: $rel"
    }
}
if ($cpuExeSrc) {
    $required += "PocketTTS-GUI-Rust-cpu.exe"
    $p = Join-Path $dest "PocketTTS-GUI-Rust-cpu.exe"
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) {
        throw "Required file missing in distribution: PocketTTS-GUI-Rust-cpu.exe"
    }
}
if ($srtExeSrc) {
    foreach ($rel in @(
        "PocketTTS-GUI-Rust-srt.exe",
        "PocketTTS-GUI-Rust-srt-cpu.exe",
        "SoundTouchDLL.dll",
        "LICENSES\SoundTouch-LGPL-2.1.txt",
        "LICENSES\SoundTouch-NOTICE.txt"
    )) {
        $p = Join-Path $dest $rel
        if (-not (Test-Path -LiteralPath $p -PathType Leaf)) {
            throw "Required file missing in distribution: $rel"
        }
    }
}

# --- semantic checks ---
$exeInfo = Get-Item -LiteralPath (Join-Path $dest "PocketTTS-GUI-Rust.exe")
if ($exeInfo.Length -lt 1000000) {
    throw "PocketTTS-GUI-Rust.exe looks too small: $($exeInfo.Length) bytes"
}
if ($cpuExeSrc) {
    $cpuExeInfo = Get-Item -LiteralPath (Join-Path $dest "PocketTTS-GUI-Rust-cpu.exe")
    if ($cpuExeInfo.Length -lt 5000000) {
        throw "PocketTTS-GUI-Rust-cpu.exe looks too small: $($cpuExeInfo.Length) bytes"
    }
}

if (-not $SkipModels) {
    foreach ($m in @("ru-v2-fast", "ru-v2-slow")) {
        $main = Get-Item -LiteralPath (Join-Path $dest "models\$m\flow_lm_main.onnx")
        if ($main.Length -lt 100000000) {
            throw "flow_lm_main.onnx is unexpectedly small (not FP32?): $($main.FullName)"
        }
        if (-not $SkipInt8Models) {
            $int8Main = Get-Item -LiteralPath (Join-Path $dest "models\$m\flow_lm_main_int8.onnx")
            if ($int8Main.Length -lt 50000000 -or $int8Main.Length -gt 100000000) {
                throw "flow_lm_main_int8.onnx has an unexpected size (not the quantized graph?): $($int8Main.FullName)"
            }
        }
        # BUG-DENOISE.1: ни в Fast, ни в Slow не должно быть DPDFNet
        $legacyCopy = Join-Path $dest "models\$m\$denoiserFile"
        if (Test-Path -LiteralPath $legacyCopy) {
            throw "DPDFNet must be a SINGLE shared resource; found an extra copy: $legacyCopy"
        }
    }
    if (-not $SkipDenoiser) {
        $sharedOut = Join-Path $dest ("models\" + $denoiserSubdir + "\" + $denoiserFile)
        if (-not (Test-Path -LiteralPath $sharedOut -PathType Leaf)) {
            throw "Shared DPDFNet missing in distribution: $sharedOut"
        }
        $sharedHash = (Get-FileHash -LiteralPath $sharedOut -Algorithm SHA256).Hash
        if ($sharedHash -ne $denoiserSha256) {
            throw "Shared DPDFNet SHA256 mismatch in distribution: $sharedHash"
        }
        $allCopies = @(Get-ChildItem -LiteralPath (Join-Path $dest "models") -Recurse -File -Filter $denoiserFile)
        if ($allCopies.Count -ne 1) {
            throw "The distribution must contain exactly ONE DPDFNet file; found $($allCopies.Count)"
        }
    }
}

$ffmpegVersion = "not bundled"
if (-not $SkipFfmpeg) {
    $ffExe = Join-Path $dest "ffmpeg\ffmpeg.exe"
    $ffOut = & $ffExe -version 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "Bundled ffmpeg.exe does not run: $ffExe"
    }
    $ffmpegVersion = ($ffOut | Select-Object -First 1).ToString()
}

$settingsText = Get-Content -LiteralPath (Join-Path $dest "PocketTTS-GUI-Rust.json") -Raw
$null = $settingsText | ConvertFrom-Json

# --- manifest ---
$manifestPath = Join-Path $dest "manifest.json"
$fileEntries = @()
Get-ChildItem -LiteralPath $dest -Recurse -File | Where-Object { $_.FullName -ne $manifestPath } | Sort-Object FullName | ForEach-Object {
    $rel = $_.FullName.Substring($dest.Length).TrimStart('\')
    $fileEntries += [ordered]@{
        path = $rel
        size = $_.Length
        sha256 = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
    }
}

$modelEntries = @()
if (-not $SkipModels) {
    foreach ($m in @("ru-v2-fast", "ru-v2-slow")) {
        foreach ($f in ($modelFiles + @("runtime.json"))) {
            $p = Join-Path $dest "models\$m\$f"
            if (-not (Test-Path -LiteralPath $p -PathType Leaf)) {
                continue
            }
            $i = Get-Item -LiteralPath $p
            $modelEntries += [ordered]@{
                name = "$m/$f"
                size = $i.Length
                sha256 = (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash
            }
        }
    }
    # BUG-DENOISE.1: одна запись общего ресурса (не две прежние копии)
    if (-not $SkipDenoiser) {
        $dp = Join-Path $dest ("models\" + $denoiserSubdir + "\" + $denoiserFile)
        $di = Get-Item -LiteralPath $dp
        $modelEntries += [ordered]@{
            name = "$denoiserSubdir/$denoiserFile"
            size = $di.Length
            sha256 = (Get-FileHash -LiteralPath $dp -Algorithm SHA256).Hash
        }
    }
}

$ortCudaVersion = if (-not $SkipCuda) {
    (Get-Item -LiteralPath (Join-Path $dest "onnxruntime\cuda\onnxruntime.dll")).VersionInfo.FileVersion
} else {
    "not bundled"
}

# SRT.10: SoundTouch 2.4.1 — динамическая LGPL 2.1-компоновка (LoadLibraryW,
# в PE-импортах EXE отсутствует); версия и хеши зафиксированы сборкой
# tools/build-soundtouch.ps1 (побитовая воспроизводимость).
$soundtouchInfo = if ($srtExeSrc) {
    [ordered]@{
        version = "2.4.1"
        dll = "SoundTouchDLL.dll"
        dll_sha256 = (Get-FileHash -LiteralPath (Join-Path $dest "SoundTouchDLL.dll") -Algorithm SHA256).Hash
        source_tarball = "third_party/soundtouch/soundtouch-2.4.1.tar.gz"
        source_tarball_sha256 = "E07ABF20CE8F95850C280132E1F61AD400FC1F4011B7FAC698A503DE6AAB6733"
        license = "LGPL-2.1 (dynamic linking at runtime; user-replaceable DLL)"
    }
} else {
    "not bundled"
}

# BUG-DENOISE.1: явная фиксация ОДНОГО общего ресурса в манифесте —
# включён (стандартный комплект, официальный файл с проверенным SHA256)
# или отсутствует по ЯВНОЙ причине (облегчённый режим/без моделей).
$denoiserInfo = if ($SkipModels) {
    [ordered]@{ included = $false; reason = "models skipped (-SkipModels)" }
} elseif ($SkipDenoiser) {
    [ordered]@{ included = $false; reason = "explicit light kit (-SkipDenoiser)" }
} else {
    [ordered]@{
        included = $true
        model = $denoiserFile
        path = "models/$denoiserSubdir/$denoiserFile"
        source_layout = $denoiserSourceKind
        size = 10493337
        sha256 = $denoiserSha256
        license = "Apache-2.0"
        license_file = "LICENSES/DPDFNet-Apache-2.0.txt"
        source = $denoiserSourceUrl
    }
}

$manifest = [ordered]@{
    product = "PocketTTS-GUI-Rust portable"
    version = $version
    git_commit = $commit
    git_dirty = $gitDirty
    built_at = (Get-Date).ToString("o")
    configuration = $Configuration
    onnxruntime = [ordered]@{
        cpu = $cpuVersion
        cuda = $ortCudaVersion
    }
    ffmpeg = $ffmpegVersion
    soundtouch = $soundtouchInfo
    denoiser = $denoiserInfo
    models = $modelEntries
    files = $fileEntries
}
Write-Utf8NoBom $manifestPath (($manifest | ConvertTo-Json -Depth 8) + "`n")

# --- summary ---
$allFiles = Get-ChildItem -LiteralPath $dest -Recurse -File
$totalBytes = ($allFiles | Measure-Object -Property Length -Sum).Sum
$exeHash = (Get-FileHash -LiteralPath (Join-Path $dest "PocketTTS-GUI-Rust.exe") -Algorithm SHA256).Hash
$cpuExeHash = if ($cpuExeSrc) {
    (Get-FileHash -LiteralPath (Join-Path $dest "PocketTTS-GUI-Rust-cpu.exe") -Algorithm SHA256).Hash
} else {
    "not bundled"
}

Write-Host ""
Write-Host "PORTABLE BUILD OK"
Write-Host "Destination : $dest"
Write-Host "Version     : $version (git $commit, dirty=$gitDirty)"
Write-Host "Files       : $($allFiles.Count)"
Write-Host "Total size  : $([math]::Round($totalBytes / 1MB, 1)) MiB"
Write-Host "Exe SHA256  : $exeHash"
Write-Host "CPU Exe SHA256: $cpuExeHash"
Write-Host "Manifest    : $manifestPath"
