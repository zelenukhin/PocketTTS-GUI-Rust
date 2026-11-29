# HANDOFF.md — оперативный снимок проекта (читать первым вместе с AGENTS.md)

- **Дата обновления**: 2026-11-29 (BUG-DENOISE.1 — ОДИН общий ресурс
  `models/denoiser/dpdfnet2_48khz_hr.onnx`, единый resolver с legacy
  fallback, пакетная упаковка одной копии и манифест — раздел
  «BUG-DENOISE.1» ниже). Ранее 2026-11-29 (BUG-DENOISE — диагностика и исправление
  жалобы «денойз Off при включённом флажке»: настоящий отказ был не в
  обработке (она работала) — модель `dpdfnet2_48khz_hr.onnx` отсутствует во
  ВСЕХ каталогах моделей/комплектах и не упаковывалась; контракт отчёта
  уточнён (Skipped/Unknown, SRT несёт статистику, раннее предупреждение);
  впервые в истории проекта выполнен РЕАЛЬНЫЙ инференс DPDFNet и доказана
  передача очищенного PCM downstream. Доработка по ревью №1: честная
  композиционная сводка без потери категорий; DPDFNet ОБЯЗАТЕЛЬНА в
  стандартном комплекте (SHA256, Apache-2.0, манифест, явный
  `-SkipDenoiser` для облегчённого); реальный SRT-пакет; строгий env
  real-тестов — раздел «BUG-DENOISE» ниже). Ранее
  2026-11-29 (SRT.10.1 — приёмочные скрипты SRT.10,
  нормативный комплект G7 и отчёт валидации harness сохранены в Git,
  машинозависимые пути устранены — раздел «SRT.10.1» ниже и
  `docs/SRT_10_1_SCRIPTS.md`; запуск скриптов/тестов в этапе не
  выполнялся, по заданию). Ранее 2026-11-19 (SRT.10 — полный portable-комплект
  4 EXE + SoundTouch + верифицированный ZIP, см. раздел «SRT.10» ниже;
  коммит 869c1ed только сборка/шаблоны, Rust не менялся. Ранее в тот же
  день SRT.9 — корректирующий этап надёжности
  перед portable-релизом: лимит PCM реплики до накопления, безопасный
  обход SRT-каталогов без следования по ссылкам, аудит/фиксы SoundTouch
  FFI — `docs/SRT_9_RELIABILITY.md`; база d0233f4=SRT.8). Ранее
  2026-11-14 (G7: второй алгоритм чанкования
  **«TeraTTS Android»** — дословный порт PocketTTS-пути teratts-android
  `ec0537f`: модуль `text-processing/src/android_chunking.rs`, лимит
  `max_chunk_chars` в Unicode-символах (150), собственный план пауз,
  fastStart перенесён (эталон 99 чанков включает его — SPEC_CORRECTIONS
  0.8), переключатель GUI «Алгоритм разбиения текста», CLI
  `--chunking standard|android` + `--max-chunk-chars`; исправления
  спецификации — `docs/G7_SPEC_CORRECTIONS.md`. Standard не изменился
  (регрессия 77/77). Ранее G6.8: второй EXE PocketTTS-GUI-Rust-cpu.exe;
  G6.7/G6.7.1: единый постоянный чанк-пул P/W/C/T и мультипроцессный
  chunkpipe; G6.6: CPU-пул каталогов; G6.5: переименование; G6.4:
  адаптивный GUI; G6.3: INT8; G6.2.3: автосохранение; G6.2: гибрид 2×2).
- **HEAD**: только из Git (`git log -1 --oneline`), не из этого файла.

## BUG-DENOISE.1 — что сделано (общий ресурс DPDFNet)

- **Цель**: в полном portable ровно ОДИН файл
  `models/denoiser/dpdfnet2_48khz_hr.onnx` для Fast/Slow, FP32/INT8,
  TXT/SRT и CPU/CUDA. Общий файл НЕ означает общую ONNX-сессию: каждый
  Pocket по-прежнему лениво создаёт свою сессию; DSP/алгоритм/частоты/
  attenuation/потоки/UI/словари не менялись.
- **Единый resolver** `shtorm_engine::denoise::{paths_for, resolve}`:
  приоритет shared `<parent выбранной модели>/denoiser/...`, затем legacy
  `<каталог выбранной модели>/...`. Для Custom/direct `Pocket::load` shared
  всегда вычисляется от родителя фактически выбранной модели (не от CWD,
  без поиска по диску); legacy другой Pocket-модели не используется.
  `Found` возвращает ровно один путь; `Missing` — оба ожидаемых пути;
  `Invalid` (каталог вместо файла, ошибка доступа) — Failed. Повреждённый
  shared НЕ переключается на legacy: `Denoiser::load` падает → `LoadFailed`.
- **Встроено в три точки**: `Pocket::clean` (фактическая ленивая загрузка),
  `app_core::worker::real_worker_factory` (ранний Missing только при
  отсутствии ОБОИХ путей; Invalid идёт в Failed) и
  `gui::job::denoise_missing_warning` (сообщение с обоими путями,
  источником Ceva-IP/DPDFNet и причиной для Invalid). `Off` проверяется
  заданием до resolver.
- **Упаковка** `tools/build-portable.ps1`: проверка/выбор источника ДО
  копирования большого payload — shared, иначе legacy Fast, иначе legacy
  Slow (детерминированно; две копии источника не требуются). Неверный
  SHA256 выбранного источника останавливает сборку без переключения;
  отсутствие всех — остановка с инструкцией и обоими путями. В комплект
  копируется одна shared-копия, в `ru-v2-fast/slow` DPDFNet нет; манифест
  содержит `denoiser.path`, `source_layout`, один размер/SHA256 и одну
  запись в `models[]`. `-SkipDenoiser`/`-SkipModels` — light-комплект без
  файла/лицензии.
- **Документация**: AGENTS (постоянный контракт), README, portable
  README/THIRD_PARTY_NOTICES, docs/PORTABLE_BUILD.md — новый layout,
  legacy fallback и политика полной/лёгкой сборки.
- **Реальные проверки** (CPU, ORT CPU DLL, seed 42, строгие env):
  `real_denoise_both_models_shared_and_legacy` — Fast и Slow, shared
  (Parent/denoiser) и legacy (в каталоге модели): все четыре Applied;
  `real_denoise_applied_downstream_proof` — 99.99% сэмплов изменены,
  ON-выход побитово == независимо пересчитанный cleaned-буфер (shared);
  `real_denoise_corrupt_shared_fails_without_legacy_fallback` — повреждённый
  shared при валидном legacy даёт LoadFailed, fallback нет;
  `real_denoise_missing_matches_off_user_scenario` — OFF == ON(missing)
  побитово, per-chunk Missing, раннее предупреждение до пула;
  `real_denoise_short_and_empty_buffers_are_skipped` — Skipped/Missing;
  `real_denoise_off_on_off_between_jobs_without_restart` — OFF→ON→OFF;
  `real_denoise_hybrid_p2_shared` — P=2, 2/2 файла, в каждом журнале
  «Денойз: применён к» (путь дочерних процессов/IPC);
  `real_srt_denoise_reported_in_summary` — single+batch SRT, shared:
  «Денойз: применён к» в сводке и логе таймингов, Missing-ветка.
- **Упаковочные сценарии** (skip-режимы для скорости): shared-источник →
  одна копия, `source_layout=shared`; legacy в обоих каталогах →
  детерминированно legacy-fast; только Fast и только Slow legacy → оба
  принимаются; повреждённый shared + валидный legacy → отказ без fallback;
  нет всех файлов → отказ с обоими путями; `-SkipDenoiser` → нет файла,
  лицензии и записей манифеста.
- **Проверки форматирования/статики**: fmt OK; clippy 0 (glow и sw).
  `cargo test --release --workspace`: см. отчёт PR; в текущем стенде
  два теста зависят от окружения (RAM-адаптация пресета при занятой 4.6 ГБ
  памяти внешним 7zG; `empty_dir_is_failure` при прогоне через junction
  `repo\target`) — не связаны с изменением resolver; сам тест
  empty_dir PASS при запуске бинаря из реального target-пути.
- **Не менялось**: качественные/скоростные настройки, DSP, sample rate,
  attenuation, число потоков, IPC/пул, UI, словари; автоскачивания нет;
  ONNX в Git не добавлен. Полный portable собирается из финального HEAD
  ветки; ZIP не создавался (по указанию пользователя).

## BUG-DENOISE — что сделано (диагностика и исправление DPDFNet)

- **Жалоба**: «Не работает режим шумоподавления. При установке флажка в
  логах всё равно отображается денойз Off».
- **Первопричина (доказана)**: цепочка обработки ИСПРАВНА (GUI→JSON→снимок
  задания→PipelineOptions→постоянный пул/chunkpipe→RealWorker→
  Pocket.clean→ONNX→PCM downstream). Отказ — ОТСУТСТВИЕ модели:
  `dpdfnet2_48khz_hr.onnx` нет ни в одном каталоге моделей пользователя
  (ru-v2-fast/slow), ни в одном portable-комплекте; `build-portable.ps1`
  вообще не копировал файл (fixed-список). Без файла очистка физически
  невозможна: результат побитово равен OFF (SHA256-совпадение доказано),
  а пользователь не имел ни одного указания, какой файл и куда положить
  (в Python-GUI модель автоскачивается из HF; в Rust-порте — никогда).
  Литеральный паттерн «денойз Off при включённом флажке» на текущем коде
  НЕ воспроизводится: он соответствует поведению до A4-фикса 01a97f5
  (модели нет → resolve_denoise=false → молчаливый Off); с 01a97f5 TXT
  честно сообщает Missing. Самостоятельные подтверждённые дефекты отчёта/UX
  перечислены ниже.
- **Исправления**:
  1. `shtorm-engine/pocket.rs`: `CleanOutcome::Skipped(String)` — пустой
     буфер больше НЕ Off, короткий буфер (< окна STFT N=960 на 48 кГц)
     больше НЕ Applied без инференса (условие зеркально проверке
     `Denoiser::run`; алгоритм денойза не менялся); `denoise::N` публичен.
  2. `shtorm-engine/denoise.rs`: удалён мёртвый глобальный `AtomicBool ON`
     + `set_enabled/enabled` (0 производственных вызовов; комментарий
     «GUI checkbox» вводил в заблуждение — управление идёт через
     `Pocket.denoise_on` на экземпляр, A4).
  3. `app-core/pool.rs`: `DenoiseChunkStatus::Skipped(String)` + агрегация
     в `DenoiseReport {skipped, first_skip}`; `worker.rs` маппит Skipped.
  4. `app-core/pipeline.rs`: сводка честно различает выключено/применено/
     отсутствует/сбой/пропущено и частичное применение; имя файла модели
     в ветке Missing; `ChunkLogRow.denoise: Option<…>` — при отсутствии
     данных пула журнал пишет «нет данных», НЕ Off (Off зарезервирован за
     реально выключенной очисткой).
  5. `gui/hybrid.rs`: IPC-тег `skipped: …` (двусторонний, старые теги
     совместимы); попутно исправлен существовавший разбор `failed: …`
     (префикс вшивался в текст ошибки после IPC).
  6. `gui/chunkpipe.rs`: агрегация Skipped.
  7. **SRT**: `SrtOutcome.denoise_report` (раньше статистика пула
     отбрасывалась — SRT-журнал вообще молчал о денойзе);
     `finish_srt_outcome` и `write_srt_timing_log` показывают сводку.
  8. **GUI**: раннее предупреждение ДО загрузки пула
     (`gui/job.rs::denoise_missing_warning`, вызовы в execute_job /
     execute_batch / execute_srt_job / execute_srt_batch): называет файл,
     ожидаемый каталог и источник (Ceva-IP/DPDFNet, ~10 МБ).
  9. `tools/build-portable.ps1`: ОПЦИОНАЛЬНОЕ копирование
     `dpdfnet2_48khz_hr.onnx` из каталога модели источника в
     `models/<model>/` + запись в манифест (только если скопирован; не
     required); README-PORTABLE/THIRD_PARTY_NOTICES — раздел DPDFNet
     (Apache-2.0, не входит по умолчанию).
- **Доказательства реального инференса (впервые)**: модель Ceva-IP/DPDFNet
  из HF-кэша Python-проекта; прогоны на реальном PCM: лог
  `load denoiser: ~150 мс` (ленивая загрузка, сессия на экземпляр,
  повторное использование между чанками) и `denoised 3.76 s in ~1.2–1.5 s`
  на чанк; статусы Applied; независимый пересчёт
  `trim+fade(resample(clean(resample(x))))` ПОБИТОВО == выход воркера ON
  (real-тест `real_denoise_applied_downstream_proof`), OFF-выход ==
  `trim+fade(x)` (нет регрессии синтеза), 99.98% сэмплов изменены.
- **Приёмка (реальные EXE, головной selftest = production execute_job)**:
  матрица CPU FP32 glow/sw, мультипроцесс P=2 (IPC-тег applied),
  CUDA (денойзер остаётся CPU EP, как задумано), INT8 Fast, пакет 2 файла,
  SRT (execute_srt_job real-тест) — ВСЕ «применён к N чанк(ам)»;
  ON+отсутствие модели → раннее предупреждение + «модель
  dpdfnet2_48khz_hr.onnx отсутствует» + выход побитово == OFF
  (SHA256 `822F76ED…`); OFF→ON→OFF между заданиями без перезапуска —
  статусы и файлы корректны. NOT RUN: длинный многочасовой прогон
  с денойзом; чистая Windows VM.
- **Тесты**: workspace 436 passed / 0 failed (было 430; +6 новых юнит:
  summary-таксономия пропусков/частичного применения, чанк-лог без
  фальшивого Off, агрегация всех 5 статусов, roundtrip IPC-тегов, SRT несёт
  отчёт в SrtOutcome и логе, раннее предупреждение) + 5 новых ignored
  real-тестов денойза (missing==OFF, downstream-доказательство,
  короткие/пустые буферы, OFF→ON→OFF, SRT-отчёт) — все пройдены по
  одному процессу на тест (конвенция ORT); clippy 0 (glow+sw), fmt OK.
- **Ограничения**: AVX/CPU-требования сети не менялись; модель не
  заменялась; RunFailed (сбой самого инференса на валидной модели) реально
  не воспроизводим без изменения модели/алгоритма — статусная обработка
  покрыта регрессией уровня агрегации.

### BUG-DENOISE — доработка по независимому ревью №1 (P1)

- **Сводка (pipeline.rs)**: `DenoiseReport::summary()` переписана
  композиционно — пустой отчёт = «нет данных (нет обработанных чанков)»
  (НЕ Off); «выключен» — только когда off>0 и других статусов нет;
  смешанные состояния показывают ВСЕ ненулевые категории с причинами
  (Applied+Missing, Failed+Missing, Off+Applied, все пять); чистые
  состояния (выключен / применён к N / модель … отсутствует) сохранили
  привычные строки; Failed-only и Skipped-only больше не предваряются
  «применён к 0». Тесты: `report_summary_branches` (нулевой отчёт),
  `report_summary_never_hides_categories` (все комбинации),
  `denoise_report_aggregates_all_statuses` дополнен проверкой отображения
  Missing/Off.
- **Поставка DPDFNet (стандартный комплект)**: `build-portable.ps1`
  ОБЯЗЫВАЕТ модель очистки для Fast и Slow — официальный файл
  `dpdfnet2_48khz_hr.onnx` (10 493 337 Б, SHA256
  `7F0575A5…14B`, Apache-2.0) с проверкой хеша; отсутствие
  ОСТАНАВЛИВАЕТ стандартную сборку с инструкцией (файл/размер/хеш/URL/
  лицензия). Облегчённый/диагностический комплект без денойзера — только
  явный `-SkipDenoiser` (или `-SkipModels`); манифест содержит секцию
  `denoiser` (included/reason/sha256/license/source); в комплект входит
  полный текст Apache-2.0 (`LICENSES/DPDFNet-Apache-2.0.txt`) и атрибуция
  (THIRD_PARTY_NOTICES). README-PORTABLE согласован со скриптом (стандарт
  включает модель; три режима описаны). ONNX в Git не добавлялся.
  Адресная проверка packaging (не полный релиз): (1) стандартная сборка с
  обеими моделями — оба файла + лицензия + манифест SHA256 OK, PASS;
  (2) стандартная сборка без файла — отказ с инструкцией, exit 1, PASS;
  (3) явный `-SkipDenoiser` — сборка OK, файлов/лицензии нет, манифест
  «included=false, reason», PASS (песочницы `C:\DENOISE_REPRO\pack_*`).
- **Приёмка (закрытие NOT RUN)**: реальный SRT **пакет** с денойзом —
  PASS (2 файла, у каждого в логе таймингов «Денойз: применён к»);
  реальный SRT-missing — PASS (сводка + раннее предупреждение) — всё в
  расширенном `real_srt_denoise_reported_in_summary`. **RunFailed**
  (сбой инференса на валидной модели) — остаётся NOT RUN с конкретным
  блокером: детерминированно индуцировать ошибку `session.run` без порчи
  модели/алгоритма нельзя; статусная обработка `Failed(причина)` покрыта
  регрессией `denoise_report_aggregates_all_statuses` (мок-воркер, не
  реальный инференс) и реальным прогоном LoadFailed (повреждённый файл).
- **Строгая семантика real-тестов**: при явном запуске ignored real-тестов
  денойза отсутствие `DENOISE_TEST_MODEL_DIR` даёт явный FAIL (panic с
  предусловием), а не молчаливый ok. Команды/предусловия — в отчёте PR.
- **Проверки после доработки**: `cargo test --release --workspace` —
  436 passed / 0 failed (два подряд чистых прогона); fmt OK; clippy 0
  (glow+sw); изменённые real-тесты (3 TXT + SRT single/batch/missing)
  перезапущены — PASS; полная EXE-матрица НЕ повторялась (пути
  воркера/пула не менялись — по указанию ревью).

## SRT.10.1 — что сделано (сохранение приёмочных скриптов; Rust не менялся)

- **Цель**: untracked-скрипты и нормативные материалы, на которые ссылается
  документация/код, сохранены в Git адресным `git add` (.gitignore не
  менялся, расположение в `out/` сохранено). Параметры, зависимости и
  ограничения — `docs/SRT_10_1_SCRIPTS.md`.
- **Сохранено**: 6 приёмочных/диагностических .ps1 SRT.10
  (`srt10_exe_diagnostics`, `srt10_sandbox_acceptance`,
  `srt10_sandbox_acceptance_b2`, `srt10_acceptance_full`,
  `srt10_srt_gui_acceptance`, `srt10_uia_probe`) + 2 ZIP-инструмента
  (`srt10_make_zip.py`, `srt10_verify_zip.py`); нормативный комплект G7
  `out/teratts_android_chunking_spec/` (10 .md + golden/3 .json —
  «Нормативные документы» в android_chunking.rs, ссылки в
  docs/G7_SPEC_CORRECTIONS.md) и
  `out/chunking_android_vs_windows/verification/harness_validation.md`
  (доказательство эквивалентности harness — ссылка в android_chunking.rs).
- **Переносимость**: `srt10_exe_diagnostics.ps1`/`srt10_sandbox_acceptance.ps1`
  — машинозависимый дефолт `-Kit` заменён на обязательный параметр
  (usage, exit 2); `srt10_make_zip.py`/`srt10_verify_zip.py` — жёсткие
  пути заменены аргументами командной строки; `out/srt9_memory_probe.ps1`
  (был в Git): путь репозитория вычисляется от `$PSScriptRoot`, ONNX-база
  — параметр `-OnnxBase`/env `SRT_TEST_ONNX_BASE` (без них — явная
  ошибка, exit 2), алгоритм измерения не менялся; в `SPEC.md` комплекта
  персональный путь эталонного TXT заменён на `<user>\Documents\…`
  (конвенция 6d10c10).
- **НЕ делалось (по заданию SRT.10.1)**: скрипты НЕ запускались,
  сборка/тесты не выполнялись — работоспособность изменённых версий
  повторным прогоном НЕ подтверждена (результаты приёмки SRT.10 относятся
  к исходным версиям скриптов); Rust-код не менялся; остальные ~1380
  untracked-артефактов `out/` (логи, WAV, patch-скрипты сессий,
  harness 620 МБ) осознанно не добавлялись; разделы SRT.9/SRT.10 не
  редактировались.

## SRT.10 — что сделано (полный portable-комплект 4 EXE)

- **Комплект**:
  `C:\PocketTTS-GUI-Rust\dist\PocketTTS-GUI-Rust-Portable-2026-11-19-srt10`
  — 68 файлов (67 + PORTABLE_MANIFEST.txt), 3648 MiB, git `869c1ed`
  dirty=false, ВСЕ файлы независимые копии (без `-HardLinkPayload`;
  fsutil hardlink list = 1). ZIP рядом:
  `...-2026-11-19-srt10.zip` 2548.8 MiB, SHA256
  `9B996A6281858536F9BB886E656ABC3D70CDD1BDE44F3C1E974A9CEC07BDEB75`
  (CRC всех 69 записей OK, состав = каталогу, распаковка в
  C:\SRT10_zip_extract + portable-check всеми 4 EXE из распакованного
  OK; каталог не удалялся). Прежние комплекты в dist не тронуты
  (сверка по манифестам + mtime; 4 расхождения в комплекте
  `dist\PocketTTS-GUI-Rust` — собственные правки пользователя
  14.11: автосейв конфига, замена example.txt/voice/output-README).
- **Коммит 869c1ed** (только сборка/доки, Rust-код не менялся):
  build-portable.ps1 теперь комплектует `runtime.json` (char_rules
  Standard-режима) из `models-config/` в `models/<model>/` (как в
  действующем комплекте g7, куда он попадал вручную), манифест
  дополнен секцией soundtouch (2.4.1 + оба SHA256), output/README —
  точная формулировка G5-перезаписи; README-PORTABLE описывает все
  четыре EXE/разделение конфигов/SRT-параметры/SoundTouch-LGPL;
  THIRD_PARTY_NOTICES — раздел SoundTouch. Тесты на HEAD: workspace
  **430 passed / 0 failed** (out/srt10_workspace_tests_full.log).
- **EXE SHA256** (PE: x64, subsystem=GUI; glow→OPENGL32, sw→без GL;
  статических импортов SoundTouch нет ни у одного — dumpbin):
  TXT glow `4188AB77…177C96`, TXT sw `1DA19A55…802FF`,
  SRT glow `1C3C13FB…35B0F0`, SRT sw `E74844DE…353BA`.
  SoundTouchDLL.dll в комплекте `E8E56D3D…1330C3F6` (= third_party,
  26 экспортов обёртки, version_id 20401). Модели: 20 файлов
  (FP32+INT8+tokenizer+runtime.json ×2) ПОБАЙТОВО = комплекту
  пользователя; ffmpeg 8.0.1 gyan (тот же SHA256, что в g7).
- **Приёмка** (скрипты out/srt10_*.ps1): из каталога комплекта —
  `--help`/`--portable-check` ×4 (CWD=C:\, проектные env сняты; все
  пути exe-relative, SRT-EXE читают только -srt.json). На независимой
  копии `C:\SRT10_accept_*`: TXT-selftest CPU wav/mp3/opus + cpu-EXE +
  CUDA wav/opus, batch 2/2 (подкаталог), cancel (.partial сохранён,
  публикации нет, повтор Completed), GUI-смоук ×4 exit 0, изоляция
  конфигов (srt.json создан, TXT-конфиг побайтово цел), selftest
  SRT-EXE (движковая диагностика), TXT в копии БЕЗ SoundTouchDLL
  (check+реальный синтез CPU) — ALL PASS, сироты 0 на каждом шаге.
  **Реальная SRT-приёмка через GUI комплекта (UIA/AccessKit, кнопка
  «Запустить синтез»)**: CPU WAV, CPU MP3 (промежуточного WAV нет),
  CUDA Opus (процесс виден в nvidia-smi compute apps), пакет 2 файла
  (подкаталог, note.txt игнорируется). Лог таймингов: «Озвучено реплик:
  5 из 6» (пустая пропущена), темпо ×2.00 (капа GUI) для перегруженных
  реплик, сжатие 80445→40222 мс по фактическим сэмплам, невозможная
  реплика НЕ обрезана (честное «опоздание 39138 мс»), финальная
  длительность WAV 105.3 с == симуляции таймлайна по журналу (±2 с).
  Smoke g611/g612/g62 и приёмки srt8/srt9 (out/, -Kit на новый
  комплект) — ALL PASS.
- **Важно про окружение стенда**: среди сессии ВНЕШНЯЯ очистка %TEMP%
  удалила полезную нагрузку (модели/ffmpeg/ORT/voice) из двух
  sandbox-КОПИЙ комплекта (комплект в dist не пострадал — сверка всех
  67 файлов манифеста SHA256 прошла ДО и после; проходившие до этого
  тесты были реальными). Приёмка продолжена в каталогах `C:\SRT10_*`
  вне %TEMP% с guard-проверками полноты payload перед каждым запуском.
  Для будущих приёмок: не размещать 3.6-ГБ копии в %TEMP%.
- **Не делалось**: push/GitHub Release (запрещены); чистая Windows-машина
  не проверялась (только изоляция env/CWD на стенде); многочасовой
  стресс SRT не проводился (ограничение SRT.9 остаётся); визуальная
  приёмка окон пользователем — за пользователем.


## SRT — что сделано (этап SRT.0–SRT.8, отдельные SRT-GUI)

- **Назначение**: две новые программы только для озвучки .srt —
  `PocketTTS-GUI-Rust-srt.exe` (glow) и `PocketTTS-GUI-Rust-srt-cpu.exe`
  (программный рендер, без OpenGL); обычные EXE не изменили поведение.
  Контракт/аудит — `docs/SRT_0_AUDIT_CONTRACT.md`; Python-эталон
  `C:\PocketTTS-GUI\PocketTTS-GUI\pocket-tts-srt_gui.py` (только чтение).
- **Коммиты**: 0=ec6cd3f (аудит+контракт), 1=84e1636 (srt_parse+25 тестов),
  2=5391a8d (SrtTimingPlanner+19), 3=b5d267c (SoundTouch+11 на реальной
  DLL), 4+5=150b6b8 (srt_pipeline+31), 6=e206ded (AppFlavor/2 EXE/
  srt_job+11), 7=3a3478a (real CPU/CUDA), 8=d0233f4 (portable-скрипт,
  приёмка, HANDOFF/AGENTS), **SRT.9 надёжность** (docs/SRT_9_RELIABILITY.md):
  9A=8689e8a (лимит PCM реплики ДО накопления: ensure_cue_capacity в
  on_chunk перед extend/resize паузы, max_cue_pcm_len в SrtOutcome, +8
  тестов; раньше проверка была только в finish_cue — буфер мог вырасти
  в 88 раз до ошибки), 9B=135cb88 (обход SRT-каталогов через общий
  batch::plan_dir_tree: без следования по symlink/junction/reparse,
  вложенный выходной каталог исключён, зонд корня — честная ошибка
  доступа вместо «нет файлов .srt», +10 тестов ВСЕ реальные junction/
  symlink; plan_batch использует тот же plan_dir_tree, TXT не изменён),
  9C=57f1c9f (аудит всех 14 FFI-сигнатур по комплектуемому
  SoundTouchDLL.h 2.4.1 — ВСЕ СОВПАДАЮТ, в 2.4.1 setSampleRate/
  setChannels/putSamples/flush объявлены int (1=ok/0=ошибка), НЕ void;
  исправлены NULL после createInstance (нативный краш) и игнорируемый
  rc flush; SetupFailed; +2 теста, всего 13 на реальной DLL), 9D=
  финальный (430 passed workspace / 186 sw / clippy 0 / fmt OK; real
  CPU 3/3 и CUDA 3/3; ускорение доказано логом ×1.06/×1.02;
  portable ALL PASS + обычные EXE без SoundTouchDLL PASS + dumpbin
  чист; память: пик ~1,3 ГБ реального прогона, без накопления).
- **Парсер** `text-processing/src/srt_parse.rs`: порт parse_srt/
  strip_srt_tags — utf-8-sig/lossy, блоки по 
\s*
, таймкоды
  `HH:MM:SS,mmm`/`.mmm` на строке 0/1, индекс i64 (int строки 0 или
  последовательный), СТАБИЛЬНАЯ сортировка по индексу (хронологию не
  переупорядочиваем молча — только предупреждения: пропуски блоков,
  end<=start, дубликаты, перекрытия, >60 с), ASS/HTML→пробел, entities
  (кураторская таблица ~60 имён + числовые), NBSP→пробел, 
{3,}→

.
  Пустые после очистки реплики остаются в списке (тайминги участвуют).
- **Тайминги** `app-core/src/srt.rs`: SrtTimingPlanner на u64-сэмплах
  24 кГц (1 мс = 24 сэмпла — мс↔сэмплы точно, дрейфа нет; арифметика f64
  как Python): тишина до start при опережении >20 мс (вся разность),
  target=end−track, borrow=max(0,next.start−end−min_pause) (next — по
  СПИСКУ включая пустые), жёсткий лаг allowable<100 мс → raw/max_tempo
  (quirk Python сохранён и закрыт тестом), tempo=raw/max(allowable,
  raw/max_tempo)∈(1,max], замедление отсутствует, commit по фактическим
  сэмплам. Диагностика §8.1 → лог таймингов.
- **SoundTouch** `app-core/src/soundtouch.rs` + `third_party/soundtouch/`:
  SoundTouch 2.4.1, официальная C-обёртка SoundTouchDLL.dll, сборка MSVC
  `tools/build-soundtouch.ps1` ПОБИТОВО воспроизводима (двухшаговая
  cl/link /Brepro, постоянный каталог %TEMP%\soundtouch-build; SHA256
  DLL E8E56D3D…C3F6, tarball e07abf20…6733). Компоновка ДИНАМИЧЕСКАЯ
  (LGPL 2.1 §4): LoadLibraryW в рантайме, в PE-импортах EXE отсутствует
  (проверено dumpbin), обычные EXE не зависят. Speech-профиль
  SEQUENCE=40/SEEKWINDOW=15/OVERLAP=8 + AA/без quickseek (main.cpp 2.4.1),
  только setTempo (высота не меняется), tempo=1.0 → без обработки.
  Новый instance на реплику, putSamples блоками→drain→flush→drain,
  NaN/Inf-защита. Эталон: soundstretch -speech -tempo=100 → 5.000 с ≡ DLL.
- **Конвейер** `app-core/src/srt_pipeline.rs`: build_srt_tasks — чанкование
  КАЖДОЙ реплики действующим чанкером (Standard max_tokens / Android
  max_chunk_chars; границы реплик приоритетны — чанк никогда не объединяет
  две реплики; is_last последнего чанка реплики гасится как в Python);
  synthesize_srt_stream — существующий pool::run_job (инъекция фабрики =
  RealWorker/постоянный пул), сборщик реплик строго по порядку:
  PCM+внутренние паузы (Standard: плоские internal 500/комма 100 мс по
  soft_break плана; Android: pause_s метаданные чанкера; последний чанк
  реплики без паузы; paragraph_pause_s НЕ применяется — подтверждено
  Python-аудитом §2.14), trim_edges(0.02/0.10) реплики, планировщик,
  SoundTouch, тишина точными блоками нулей (без f32-секунд), ОДИН sink на
  файл (WAV/MP3/Opus одним FFmpeg), фазы G5.1 и единая точка публикации,
  предел буфера реплики 15 мин. Временные WAV/concat отсутствуют by
  construction. write_srt_timing_log — порт _write_srt_timing_log
  ({stem}_log.txt, create_new).
- **GUI**: AppFlavor{Text,Srt}; srt_main.rs/srt_sw_main.rs; заголовок
  «PocketTTS-GUI-Rust — SRT v1.1»; источник только .srt (валидация+
  диалог+рекурсивный каталог); блок «Выравнивание субтитров»: макс.
  ускорение ×1.1–×3.0 (деф. 2.0), мин. пауза 0–500 мс (деф. 100),
  внутренняя/мягкая пауза 500/100 мс (только Standard, в Android
  заблокированы с подсказкой); конфиг `PocketTTS-GUI-Rust-srt.json`
  (оба SRT EXE один; обычный конфиг не читается и не пишется —
  portable-приёмка подтвердила побайтовую целость); поля srt_* в
  GuiSettings с serde-default (в обычном конфиге сериализуются с
  дефолтами). gui/src/srt_job.rs: execute_srt_job/execute_srt_batch —
  переиспользуют resolve/безопасность путей/ORT/постоянный пул TXT-пути,
  каталоги результата создаются с повторной валидацией (фикс по итогам
  real), SoundTouchDLL exe-relative lazy (отсутствие → предупреждение,
  ошибка только при первом ускорении), события Batch*/File*.
- **Проверки**: `cargo test --release --workspace` — **430 passed /
  0 failed** (+97 к базовым 338: 25 парсер, 19 планер, 13 SoundTouch на
  реальной DLL, 36 srt_pipeline (fake-воркеры, реальный ffmpeg/DLL), 19
  GUI/srt_job); clippy 0 (glow и sw), fmt OK. Real CPU и CUDA (RTX 3060)
  все зелёные: WAV 4 реплики (короткая/пустая/многочанковая/тесное окно —
  лог «Озвучено реплик: 3 из 4» с ускорением ×1.06/×1.02 по фактическим
  сэмплам) + побитовая идентичность повтора (seed 42); MP3 (CPU)/Opus
  (CUDA); пакет 2 файла в подкаталоге на пуле 2 Pocket, note.txt не
  озвучивается; SRT.9D повторил всё на новых коммитах (CPU 3/3 44 с,
  CUDA 3/3 15 с).
  Portable: PE-импорты обоих EXE без SoundTouch; приёмка в hardlink-
  песочнице комплекта g7 (`out/srt8_portable_acceptance.ps1`): portable-
  check OK оба SRT EXE (читают -srt.json), GUI-смоук exit 0 оба,
  FirstRun создаёт только srt.json (обычный конфиг побайтово цел),
  сирот 0 — ALL PASS.
- **Артефакты**: `out/srt8_portable_acceptance.ps1` (приёмочный скрипт),
  `out/srt9_normal_exe_no_soundtouch.ps1` (обычные EXE без SoundTouchDLL),
  `out/srt9_memory_probe.ps1` (сэмплирование памяти реального прогона),
  тестовые песочницы %TEMP%\srt*.
- **Portable**: полный комплект НЕ пересобирался (по правилам — после
  ручной приёмки пользователя). `tools/build-portable.ps1` обновлён:
  -SkipSrtExe (по умолчанию ВКЛЮЧАЕТ оба SRT EXE + SoundTouchDLL.dll в
  корень + LICENSES/SoundTouch-LGPL-2.1.txt + SoundTouch-NOTICE.txt,
  required-проверки дополнены).
- **Не делалось (осознанно)**: мультипроцессный chunkpipe для SRT (P>1 →
  однопроцессный пул с предупреждением — документированное ограничение);
  денойз-специфика SRT не добавлялась (работает как в TXT через воркер);
  визуальная приёмка окна SRT пользователем; сборка/публикация релиза
  (запрещена без отдельного задания).
- **Ограничения**: entities — кураторская таблица (не вся HTML5, формы
  без «;» не декодируются); жёсткий лаг сжимает влезающие реплики (quirk
  Python, сохранён); ошибка чанка = ошибка файла (Python молча пропускал
  реплику); обрезка краёв — алгоритм проекта (−45 дБ), не librosa
  top_db=70; SoundTouch tempo — прямой f32 (не проценты %.2f soundstretch);
  INT8/CUDA и денойз — как в TXT (без SRT-специфики).

## G7 — что сделано (текущий этап)

- **Коммиты этапов**: 0=4d96c32 (spec), 1=ba31714 (модуль+cases), 2=752d35d
  (эталон 99+fastStart), 3=ca5f8da (build_file_tasks/FilePlan), 4=c831bf5
  (настройки), 5=115a951 (GUI-переключатель), 6=5bc48f3 (CLI+real CPU),
  7=этот коммит (E2E/HANDOFF/AGENTS + починка smoke-скриптов).
- **Модуль** `android_chunking.rs` (~1300 строк + тесты): дословные порты
  из верифицированного harness — Kotlin-стадия (splitIntoSentences≤300 c
  защитой англ. аббревиатур, commaSplit>300 со срезом конечных `,;`,
  volatile-пробел, paragraphUnits+fastStart, quirk «<2 юнитов»), чистки K3
  (footnotes/URL/невидимые/oddHyphen; glued-цифры снимаются только в конце
  строки — проверено на JVM 21), терa-фронтэнд (pause_split с
  boundary-проверкой/аббревиатурами/тире, split_asides, prepare_pocket,
  FIXED_STRESS, КАПС-транслит, цифры словами), helper-стадия (chunk_text
  ≤150 симв. с монолитами, split_sentences), план пауз вызова (стык ≥0.02,
  aside ≥0.25, хвост max(знак,0.9)×scale без пола, сцены 1.3×scale,
  последний чанк файла None). Глобальные static→параметры
  AndroidChunkOptions.
- **fastStart (SPEC_CORRECTIONS 0.8)**: эталон 99 чанков СГЕНЕРИРОВАН с
  fastStart (первый юнит — упакованная фраза 63>55, вырез даёт чанки 0/1
  эталона); предположение спецификации «первое предложение 38≤55»
  измеряло не тот объект. fastStart перенесён дословно; корпус cases.json
  перегенерирован генератором harness (38 кейсов, 11 изменились);
  android_reference.json НЕ менялся.
- **Интеграция**: `build_file_tasks` → `FilePlan{texts,tasks,notes}` —
  единая точка ветвления `opts.chunking`; `texts[i]↔tasks[i]` 1:1
  (плотная нумерация); сцены вливают паузу в предыдущий чанк (сумма при
  подряд), отброшенные чанки (нет кириллицы) ПЕРЕНОСЯТ свою паузу в
  предыдущий (арифметика Android), заметки `notes` → StreamOutcome →
  журнал чанков после шапки; `max_chunk_chars=0` — явная ошибка плана.
  char_rules в Android-режиме не применяются. Task/IPC/воркеры не менялись.
- **Настройки**: `GuiSettings.chunking_mode` (единый
  `text_processing::ChunkingMode`, JSON `"standard"|"teratts_android"`
  через явный `rename` — `lowercase` дал бы `terattsandroid`; неизвестное
  значение — ошибка чтения конфига, без подмены) + `max_chunk_chars`
  (дефолт 150, хранится как есть). `pipeline_options` прокидывает оба;
  CLI `--chunking standard|android` (clap value_parser, exit 2 на мусор)
  и `--max-chunk-chars` (0 — ошибка до загрузки Pocket). max_tokens и
  max_chunk_chars полностью независимы (тест переключений).
- **GUI**: блок «Параметры генерации» — ComboBox «Алгоритм разбиения
  текста» (Обычный/TeraTTS Android); «Максимум символов» (50..=300 шаг 10)
  заменяет «Макс. токенов» на месте; подсказки режимов + предупреждения
  <50/>200; значения сохраняются/восстанавливаются (headless-тесты кадров
  обоих режимов и автосохранения).
- **Проверки**: `cargo test --workspace` — **338 passed / 0 failed**
  (+golden android 38 кейсов побуквенно, эталон 99/99 (тексты/model_text/
  паузы/aside/para/границы, сумма 56.98, пауз абзаца 38), standard 77/77,
  FilePlan/сцены/пропуски/ноль, serde-контракт, CLI-парсер, настройки);
  fmt OK; clippy `--all-targets --release` — 0. Real: CLI CPU Fast FP32
  android — 99 чанков, паузы 56.98 с, журнал 99/99 совпадает с эталоном;
  повтор и workers=2 — WAV ПОБИТОВО (SHA256 `44247C2F…`, RTF 0.54/0.39);
  CLI CUDA android — 99/56.98, io binding active; CLI standard — 77
  чанков/47.72 с, журнал = windows_reference. Smoke: g611/g612/g62 —
  ALL PASS (после починки `<user>`-плейсхолдеров из 6d10c10 на
  `$env:USERPROFILE` — скрипты были неработоспособны на любой машине).
- **Артефакты**: `out/g7/` (WAV CPU×3/CUDA, журналы, логи прогонов).
- **Portable G7-v1.1 собран и принят (headless)** (6d4d22d: версия окна
  v1.1 в заголовке/панели обоих EXE):
  `C:\PocketTTS-GUI-Rust\dist\PocketTTS-GUI-Rust-Portable-2026-11-14-g7-v1.1`
  — git `6d4d22d` dirty=false, 61 файл, 3624.1 MiB, `-HardLinkPayload`;
  SHA256: GL `DFEC0EFD…AAF1C`, cpu `3B695AF6…C34E2`; v1.1 в обоих EXE
  подтверждена, portable-check OK обоими EXE. NAS-бэкап ДО сборки:
  `ShtormTTS-Windows-full-6d4d22d-20261114.zip` (SHA256 `732A13BE…D5E98E`).
  Прежний комплект `...-2026-11-14-g7` (окно v1.0) — исторический.
- **Portable G7 (v1.0-окно, заменён v1.1)**:
  `C:\PocketTTS-GUI-Rust\dist\PocketTTS-GUI-Rust-Portable-2026-11-14-g7`
  — git `c8ca2d9` dirty=false, 61 файл, 3624.1 MiB, `-HardLinkPayload`;
  SHA256: GL-EXE `1E43CACC…BC6F4C`, cpu-EXE `76E7AEE8…AA49211`. Приёмка из
  комплекта с CWD `C:\`: portable-check OK обоими EXE; конфиг с
  `chunking_mode: teratts_android` читается (check OK, шаблон восстановлен
  побайтово); hybrid fake 2×2 — 6/6, сирот 0 (раздел G7 в
  docs/PORTABLE_BUILD.md). NAS-бэкап ДО сборки:
  `ShtormTTS-Windows-full-c8ca2d9-20261114.zip` (SHA256
  `9083223B…BF7FDE`, CRC OK, локальная копия = NAS).
- **Не делалось (осознанно)**: ASIDE
  gain/speed не переносятся (нет per-chunk DSP); U+2063/EMA-латентность —
  файловый синтез; словарные проходы normalize() — вход подготовлен;
  плеерный путь (SpokenProgress/quickStart/VoicePlan) запрещён к переносу.
- **Опубликовано (по явному заданию пользователя)**: `git push origin
  master` — `3a862fe..2b01525` (все коммиты G7.0–G7.11); GitHub Release
  **v1.1** создан (тег v1.1 на 2b01525, ноты в стиле v1.01, файлы и SHA256
  пользователь добавит через веб). `models-config/ru-v2-{fast,slow}/
  runtime.json` (char_rules, файлы пользователя) — в Git; применяются
  только в обычном режиме (Android-режим их игнорирует по спецификации).
- **Ограничения**: визуальная приёмка GUI-переключателя пользователем и
  реальные GUI-прогоны обоих режимов из окна — за пользователем
  (headless-тесты и CLI-паритет плана покрывают логику); побитовое
  равенство МЕЖДУ разными CUDA-топологиями не является критерием
  (SPEC_CORRECTIONS 0.2); chunkpipe/persistent-пулы Android-режима
  проверены планом (единая точка планирования + тест идемпотентности) и
  smoke G6.2/G6.7, отдельные длинные real-прогоны — по запросу.

## G6.8 — что сделано (текущий этап)

- **EXE**: `cargo build --release --no-default-features --features sw` →
  `target\release\PocketTTS-GUI-Rust-cpu.exe` (рядом с ресурсами
  существующего portable-комплекта работает — portable-check OK из
  hardlink-песочницы g671). Обычный `cargo build --release` — прежний
  GL-EXE. В cpu-сборке eframe — опциональная (feature `sw` без `glow`)
  зависимость: в PE-импортах НЕТ opengl32/d3d/dxgi (gdi32-вывод через
  softbuffer), GL-fallback невозможен by construction. CUDA/CPU-инференс не
  отключаются — «cpu» только про отрисовку.
- **Версии**: egui/eframe 0.31→**0.34.3** (требование
  egui_software_backend 0.0.3; eframe — default-features=false + glow,
  т.к. wgpu стал умолчанием 0.34), egui_software_backend 0.0.3 (только
  растеризатор, default-features=false/std), egui-winit 0.34.3 (default,
  clipboard), winit 0.30.13, softbuffer 0.4.8, bytemuck (sw).
- **Архитектура**: `app.rs` — общий кадр `ShtormApp::update_ui(ctx)` +
  общий `on_exit_save()`; `eframe::App::ui` (0.34) вызывает update_ui.
  `entry.rs` — общая точка входа/CLI/шрифты для ДВУХ бинарников
  (`main.rs` — glow, `sw_main.rs` — программный); `--portable-*` и
  `--internal-batch-worker` выполняются ДО окна, воркеры G6.7 из cpu-EXE
  спавнят current_exe() без графического рантайма. `sw.rs` — собственный
  winit-цикл (библиотечный рантайм крейта закрывает окно при CloseRequested
  немедленно — несовместим с CloseFlow): протокол eframe — CloseRequested →
  `ViewportEvent::Close` в viewport-инфу → CancelClose удерживает окно →
  `ViewportCommand::Close` закрывает на следующем кадре; пробуждение из
  потока синтеза — `set_request_repaint_callback`→EventLoopProxy с
  дедупликацией по cumulative_pass_nr. Миграция 0.34: run→run_ui,
  style→global_style; deprecated-панели на контексте сохранены с
  allow(deprecated) (виджеты не переписывались).
- **Проверки**: fmt OK; clippy `-D warnings` — 0 (glow; glow+sw; только
  sw); `cargo test --release --features sw` — **293 passed / 0 failed**
  (+2 sw-теста протокола закрытия). Найден и исправлен дефект собственного
  цикла: протухший `ControlFlow::WaitUntil` крутил цикл вхолостую (87 %
  ядра, ноль кадров) — планирование переписано по модели eframe
  (`check_repaint`: наступившее → redraw, будущее → WaitUntil, ничего →
  Wait; явный Wait в start) — простой **0 % CPU**, ввод — по событиям
  (визуально подтверждено пользователем). Real из песочницы g671: cpu-EXE
  portable-check OK; CPU FP32 WAV selftest OK; **WAV побитово ≡ GL-EXE**
  (SHA256 `E2267CAE…89E2`); batch-пул 2/2; hybrid fake 2×2 — 6/6, сирот 0.
  GUI-смоук обоих EXE: открытие/закрытие exit 0, FirstRun-автосохранение
  создаёт конфиг, no-change закрытие байт-в-байт, сирот 0. Тёмная тема,
  кириллица, реакция на мышь — визуальная приёмка пользователя.
  **Закрытие во время синтеза (интерактивно, cpu-EXE)**: задание реально
  шло (Pocket загружен, писался `.partial.wav`), крестик в генерации →
  «закрытие: ожидаю отмену задания…» → отмена → автосохранение (конфиг
  переписан) → штатный выход; `.partial` + diagnostic_log отмены на месте,
  финальный файл НЕ опубликован (G5.1), сирот 0.
  Финальные артефакты: `target\release\PocketTTS-GUI-Rust-cpu.exe`
  11 592 192 Б, SHA256
  `842FE4FD6C9FE49D756A5B35B2A3A1A783F818B8D810C143729666EC4E1301E8`
  (импорты PE: без opengl32/d3d/dxgi); `target\release\PocketTTS-GUI-Rust.exe`
  SHA256
  `94E95FD650339C7C3F5A27A8D05E176B80AB0EB11C4F0BA6D37E71E1E31C3AEE`.
  NAS-бэкап ДО этапа:
  `ShtormTTS-Windows-full-f7e6f5b-20261113-145304.zip` (SHA256
  `0D168493AC430385158A9CBBF35F4EC8934B36ADAC033916B4F2151C31D4178C`,
  целостность zip OK).
- **Portable g68 собран и принят (headless)**:
  `C:\PocketTTS-GUI-Rust\dist\PocketTTS-GUI-Rust-Portable-2026-11-13-g68`
  — git `f25e8a9` dirty=false, **61 файл** (+`PocketTTS-GUI-Rust-cpu.exe`),
  3623.3 MiB, `-HardLinkPayload`; SHA256: GL-EXE `94E95FD6…C3AEE`,
  cpu-EXE `842FE4FD…1301E8`. `build-portable.ps1` теперь включает cpu-EXE
  (сборка `--no-default-features --features sw`; `-SkipCpuExe` — исключить);
  README-PORTABLE описывает оба EXE. Приёмка из комплекта с CWD `C:\`:
  portable-check OK обоими EXE; cpu-EXE hybrid fake 2×2 — 6/6, сирот 0;
  GUI-смоук cpu-EXE из комплекта — шаблонный конфиг побайтово не тронут.
  Полный раздел — `docs/PORTABLE_BUILD.md` (G6.8). Реальный CUDA-прогон и
  проверка на целевой машине Win10 19045 — за пользователем.
- **Не делалось (по ТЗ G6.8)**: релиз не публиковался, push не выполнялся;
  движок/IPC/чанк-пул/математика не менялись; прежние комплекты не
  тронуты.
- **Ограничения**: целевая машина пользователя GitHub (Win10 19045, отказ
  WGL) не проверена — EXE для неё подготовлен; производительность
  отрисовки не мерилась; DPI >100 % на стенде недоступен (100 %, как и в
  G6.4); egui-панели на контексте — deprecated API (работает, миграция —
  будущий этап).

## G6.7.1 — исправление GUI (завершён)

- **VRAM-оценка**: прежний код делил на 1000 уже гигабайтовые коэффициенты
  (показывал ~0.0 ГБ). Формула префлайта вынесена в единую чистую функцию
  `settings::vram_need_mb(pockets, multiprocess)` (МБ; N×2355 + запас
  900/1500), GUI и `decide_topology` используют её; MB→GB один раз в GUI.
  Контрольные значения: 2 Pocket → 5610 МБ ≈ 5.6 ГБ; 4 → 10920 ≈ 10.9 ГБ.
  Унификация: >2 Pocket теперь консервативный запас 1500 МБ и в
  однопроцессном префлайте (раньше 900 — порог для 1×3/1×4 CUDA стал
  строже на 600 МБ, безопасность только повышается).
- **Число Pocket в GUI**: `ParallelSettings::planned_pockets()` — P=1 →
  min(W,C), P>1 → P×W; `summary_line` при P=1 и C<W показывает «настроено
  N Pocket · будет загружен M Pocket», иначе компактная форма. Оценки
  RAM/VRAM считаются по ПЛАНИРУЕМЫМ Pocket. Production-семантика не
  менялась; фактическое состояние — через журнал выполнения.
- **Тесты**: +3 юнит (таблица planned_pockets 6 кейсов, vram_need_mb,
  summary_line). 291 passed / 0 failed; clippy 0; fmt OK; release EXE
  собран. Миграции/JSON не менялись.
- **Portable g671 собран** (после ручной приёмки G6.7.1):
  `C:\PocketTTS-GUI-Rust\dist\PocketTTS-GUI-Rust-Portable-2026-11-12-g671`
  — git `224052e` dirty=false, 60 файлов, 3611.2 MiB, exe SHA256
  `28189F8D849CD42C12647BC24B880857673F85899680AB34D6D1B08E65FE6CC0`,
  `-HardLinkPayload` (диск C: заполнен). Проверки из комплекта с CWD `C:\`:
  portable-check OK (всё exe-relative); smoke g62_hybrid_smoke — ALL PASS
  (fake 2×2 чанк-конвейер: 2 процесса, 4 воркера, 6/6, сирот 0). Реальный
  CUDA-прогон и визуальная проверка GUI — за пользователем.

## G6.7 — что сделано (текущий этап)

- **Отчёт**: `docs/G6_7_UNIFIED_CHUNK_POOL.md` (архитектура, P/W/C/T,
  IPC PCM, backpressure, seed, профили, миграция JSON, тесты, паритет,
  производительность, ограничения). NAS-бэкап ДО этапа:
  `ShtormTTS-Windows-full-57dfbc0-20261112-194312.zip` (SHA256
  `9534FCF7…41190B`, 174/174).
- **Архитектура**: вместо файлов между Pocket распределяются ЧАНКИ
  текущего файла; файлов в обработке всегда ≤ 1. Действует для CPU/CUDA и
  одиночного/каталога. `synthesize_stream_pooled` + `build_file_tasks`
  (app-core), `pooled_real_worker_factory`/`PoisonLoan`/`live_slots`
  (persistent; сбой движка травит слот, отмена — нет), каталог —
  `execute_batch_chunk_pool` (строго последовательные файлы, Pocket один
  раз на задание), P>1 — новый модуль `gui/chunkpipe.rs`: мультипроцессный
  чанк-конвейер (Cmd::AssignChunk; PCM — БИНАРНЫЙ кадр f32 LE за JSON-
  заголовком ChunkDone из одного сообщения writer-очереди; упорядоченная
  сборка/публикация у диспетчера; окно C+2; watchdog/Job Object/таймауты
  G6.2 сохранены). Одиночный TXT при P>1 идёт через тот же конвейер.
- **C реально ограничивает**: в работе ≤ C чанков (однопроцессный пул
  создаёт min(W,C) Pocket; мультипроцесс — P×W Pocket, выдача ≤ C).
  Подтверждено замером CPU: одиночный TXT 1×4 C=1 105.4 с → C=4 72.0 с.
- **GUI**: ОДИН блок «Параллельная обработка» P/W/C/T в обоих режимах;
  удалены «Воркеров вручную», дубль «Потоков ORT», подсказка про
  чанк-воркеры; «Одновременных файлов» → «Одновременных чанков».
  Пресеты Оптимальный/Производительный/Свой (CPU 1×2/C2/T4 и 1×4/C4/T1,
  CUDA 1×2/C2/T4 и 2×2/C4/T4; W адаптируется по CPU/RAM).
- **JSON**: `max_concurrent_files` переносится в `max_concurrent_chunks`
  препроцессингом (при обоих ключах новый приоритетен); P/W/T/профиль и
  прежние миграции без изменений; `workers`/`threads` на синтез НЕ влияют.
- **Диагностика G6.6 сохранена**: `SHTORM_GUI_G66_FILE_POOL=1` (файловый
  пул), `SHTORM_GUI_BATCH_POOL=0` (пофайловый); run_hybrid G6.2 в коде.
- **Тесты**: `cargo test --release` — 160 passed / 0 failed / 28 ignored
  (gui; +3 chunkpipe E2E, +3 persistent, +миграция JSON); clippy 0; fmt
  OK. Real: ПОБИТОВЫЙ паритет подтверждён (одиночный TXT новый пул ≡ путь
  G6.6 при T=4 — CPU и CUDA; мультипроцесс 2×1 ≡ пул 1×2 — CPU и CUDA);
  каталоги 12 TXT 1×2/C2/T4 (CPU 88.5 с, CUDA 42.9 с) и 1×4/C4/T1
  (CPU 82.2 с), CUDA 2×2 main12 42.4 с (Pocket×4, 2 процесса, VRAM к
  базе), отмена+повтор, гибель процессов; бенчмарк G6.7 vs G6.6 (12 TXT ×
  4 чанка, 1×2/C2/T4): CUDA 35.7 против 34.6 с (×1.03), CPU 166.8 против
  159.0 с (×1.05) — сознательная архитектура, возврата к параллельным
  файлам нет.
- **Portable НЕ пересобирался** (по ТЗ). Release EXE собран:
  `target
elease\PocketTTS-GUI-Rust.exe`.

## G6.6 — что сделано (текущий этап)

- **Отчёт**: `docs/G6_6_PARALLEL_PROCESSING.md` (модель P/W/F/T, архитектура
  CPU/CUDA, пресеты, «Свой», лимит F, JSON-миграция, тесты, ограничения).
  NAS-бэкап ДО этапа: `ShtormTTS-Windows-full-4021f6b-20261112-165601.zip`
  (SHA256 `17BF8BA5…2723A287C`, 173/173).
- **Единая модель**: `GuiSettings.parallel_cpu`/`parallel_cuda`
  (`ParallelSettings{profile, processes, workers_per_process,
  max_concurrent_files, ort_threads}`). Определения: total_pockets=P×W,
  active_files=min(F, P×W, кандидаты). Процесс ≠ Pocket ≠ ORT-поток.
  Настройки CPU/CUDA независимы; переключение устройства ничего не сбрасывает.
- **CPU-пул каталогов (G6.6-A)**: прежний sequential-путь CPU заменён
  постоянным пулом `persistent.rs` (тот же механизм, что CUDA с G6.1);
  одиночный TXT — прежний чанк-параллелизм, не тронут.
- **Ручной мультипроцесс (G6.6-B)**: P≥2 (CPU 1..=4, CUDA 1..=2, всего
  ≤4 Pocket) идёт через параметризованную гибридную инфраструктуру G6.2
  (IPC/Job Object/watchdog); диспетчер получил предел одновременных файлов
  `max_active` (F ≤ P×W; в однопроцессном пуле лишние Pocket не создаются).
  Топологию выбирает чистая `decide_topology` (unit-тестируемая): <2
  кандидатов или SHTORM_GUI_BATCH_POOL=0 — sequential; P=1 или active≤W —
  пул; иначе мультипроцесс. VRAM-префлайты сохранены (авто-деградация
  только у «Оптимального», мультипроцесс при нехватке VRAM не запускается —
  явный откат на пул с объяснением).
- **GUI (G6.6-C)**: в «Паузы и воркеры» (режим каталога) — блок
  «Параллельная обработка (каталог)»: кнопки [Оптимальный]
  [Производительный], «Режим: …» (Свой — состояние после ручной правки),
  поля P/W/F/T (ComboBox, диапазоны устройства), строка
  «1 процесс · 2 Pocket · до 2 файлов · ORT 4» + оценка VRAM/RAM;
  предупреждение о побитовом результате при T≠4. Пресеты адаптируются по
  CPU (clamp(floor(logical/4),1,4) / floor/2) и свободной RAM
  (GlobalMemoryStatusEx). Одиночный режим — прежние поля.
- **JSON**: новые ключи parallel_cpu/parallel_cuda; `batch_cuda_mode`
  удалён (в старых конфигах уходит в unknown-key round-trip, миграция:
  MaxSpeed→«Производительный» 2×2, Economy+workers→«Свой» 1×clamp(w,1,2));
  `workers` остаётся только воркерами чанков одиночного файла, `threads` —
  только ORT-потоками одиночного режима. Атомарная запись/автосохранение/
  миграция shtorm_gui_settings.json не менялись.
- **Тесты**: 156 passed / 0 failed / 22 ignored (gui) — новые: пресеты/
  клампы/«Свой»/независимость CPU-CUDA/миграция/round-trip,
  topology_basic_rules, topology_cuda_fake_multiprocess,
  dispatch_max_active_files_limit. Real (все зелёные): CPU 1×2/T4 12/12
  (Pocket×2), 1×4/T1 12/12 (Pocket×4), мультипроцесс 2×1/T4 4/4 (2
  процесса, ПОБИТОВО ≡ 1×2/T4), Fast INT8 1×2/T4 12/12; CUDA 2×1/T4 ≡
  1×2/T4 побитово; регрессии: cuda pool 1×2 (VRAM 543→679), hybrid 2×2
  (12/12, 41.3 с, паритет WAV), hybrid cancel, pool MP3/Opus, overwrite
  mixed, real_batch_cpu (теперь через пул). Smoke g62_hybrid_smoke — ALL
  PASS (parallel_cuda в JSON). Замер скорости: Slow FP32 227 с / Fast INT8
  128 с на main12 — медленнее диагностических 158/77 с из-за фоновой
  загрузки стенда во время прогона (Pocket×2/12/12 — интеграции потерь
  нет); контрольный замер на свободной машине за пользователем.
- **Portable НЕ пересобирался** (по ТЗ — только после ручной приёмки).
  Release EXE собран: `target\release\PocketTTS-GUI-Rust.exe`.

- **Бэкап на NAS (верифицирован, сделан ПЕРЕД переименованием G6.5,
  2026-11-12 01:46)**: полный архив HEAD `3d30692` (G6.4-type-e03342f) —
  `<NAS>\Temp2\ShtormTTS-Windows-full-3d30692-20261112-014608.zip`,
  SHA256 `3A8FB5F513AFB63DAE9DDFAE18B8F66F8D591F43320CFDC47D166E85EA44551D`,
  171/171 blob совпадают. Ранее: `045f957`, `e03342f`, `bb2ea85`, `b868c1c`,
  `af005f7`; прежние архивы не тронуты.
- **Прежний бэкап (G6.4-fix)**: полный архив HEAD `e03342f` —
  `<NAS>\Temp2\ShtormTTS-Windows-full-e03342f-20261111-190125.zip`,
  SHA256 `27D5DF104B8192E0E86A3A0CBA5AE06B3F5CFCBFA8D19AC16BCF6CE21D0FBC0F`,
  171/171 blob совпадают. Ранее: `bb2ea85` (G6.4 baseline), `b868c1c`
  (G6.3), `af005f7` (G6.2.3-fix); прежние архивы не тронуты.
- **NAS РАБОТАЕТ.** «SMB error 1702» из G2.1/P2B.1 — ошибка диагностического
  скрипта (`out/nas_check.ps1` строил UNC с одним ведущим слэшем); скрипт
  исправлен, блокер не воспроизводится.

## Текущий функционал

нативный Windows x64 GUI (eframe/egui) для синтеза аудиокниг моделями
Shtorm-PocketTTS-RU v2 fast/slow (ONNX, CPU и CUDA RTX 3060): FP32 (режим
по умолчанию, поведение побитово неизменно) и явный выбор INT8
(динамически-квантованные main/flow/decoder + всегда-FP32 encoder/text,
быстрее на CPU, на CUDA — экспериментальный режим с предупреждением);
чанкование/char_rules/паузы с golden-паритетом к Python, потоковая запись
WAV/MP3/Opus без накопления аудио в памяти, одиночный и безопасный пакетный
режим, портативная сборка без установки (модели/ORT/ffmpeg/VC++ runtime),
настраиваемые EOS (−4/5/3 teratts-android по умолчанию), явный флаг
перезаписи с атомарной заменой, тёмная тема. Приложение читает только
свой `PocketTTS-GUI-Rust.json` (импорта Python-настроек нет; настройки из
прежнего `shtorm_gui_settings.json` переносятся один раз при старте —
G6.5).

## G6.5 — что сделано (текущий этап: переименование в PocketTTS-GUI-Rust)

- **EXE/крейт**: `crates/gui` — package `pockettts-gui-rust`, lib
  `pockettts_gui_rust`, bin `PocketTTS-GUI-Rust` → собирается
  **`target\release\PocketTTS-GUI-Rust.exe`** (второго EXE под старым
  именем нет). Дочерние процессы гибрида спавнятся через `current_exe()`
  (как и раньше) — переименование не затронуло Named Pipes/Job
  Object/watchdog. ORT env name — `PocketTTS-GUI-Rust`.
- **GUI**: заголовок окна `eframe::run_native`/`ViewportBuilder` и верхняя
  панель — `PocketTTS-GUI-Rust` (подпись «нативный GUI» убрана по ТЗ);
  MessageBox об ошибках аргументов, справка `--help`, имя потока синтеза
  `pockettts-synth`. Иконка/компоновка G6.4 не менялись.
- **Файл настроек**: `PocketTTS-GUI-Rust.json` рядом с exe. Миграция
  (`app.rs::with_conf_path`): нового файла нет + есть прежний
  `shtorm_gui_settings.json` (тот же каталог) → чтение прежнего, перенос
  атомарной записью в новый (unknown-ключи сохраняются), прежний файл НЕ
  удаляется/не изменяется; повреждённый прежний → защитная политика
  `Unreadable` (ничего не перезаписывается); повреждённый НОВЫЙ не
  подменяется старыми настройками; сбой переноса → диагностика в
  `load_note`, повтор при сохранении/закрытии (пустой снимок).
  Диагностические `--portable-*` читают прежний файл только чтением.
  Внутренние ключи JSON (`temperature`, `model`, `device`, …) не менялись.
- **Portable**: новые комплекты — каталоги `PocketTTS-GUI-Rust-Portable-*`;
  `build-portable.ps1` отвергает destination с именем `ShtormTTS-Portable*`,
  кладёт `PocketTTS-GUI-Rust.exe` + `PocketTTS-GUI-Rust.json` (+example),
  manifest `product = "PocketTTS-GUI-Rust portable"`. Прежние комплекты
  (`g62/g623/g63/…`) — исторические артефакты, не переименовывались.
- **Portable G6.5 собран и принят (headless)**:
  `C:\PocketTTS-GUI-Rust\dist\PocketTTS-GUI-Rust-Portable-2026-11-12-g65-final`
  — 60 файлов, 3611 MiB, git `c3c9074` dirty=false, exe SHA256
  `D41C175DEF327BD5A4A6BB718E08877954A7CEE50C276D6CE17D006D78FBF5BD`,
  `-HardLinkPayload` (диск C: заполнен; лог `out/g65_portable_build.log`).
  Проверено из комплекта с CWD `C:\`: portable-check OK (всё exe-relative);
  `--portable-selftest-hybrid` — 2 процесса/4 воркера/6/6 OK; в
  manifest/README-PORTABLE/THIRD_PARTY_NOTICES упоминаний ShtormTTS нет;
  миграция: EXE в песочнице с только `shtorm_gui_settings.json`
  (model=FastInt8, UTF-8 без BOM) → portable-check выбирает FastInt8
  (read-only fallback). Реальный CUDA-прогон и визуальная проверка GUI из
  комплекта — за пользователем.
- **Скрипты/документация**: smoke `g611/g612/g62` и headless-gpu — новое
  имя EXE/настроек/процесса (`Get-Process PocketTTS-GUI-Rust`); README,
  portable-шаблоны (README-PORTABLE/NOTICES), AGENTS.md, актуальные разделы
  docs/ — новое имя; README один раз отмечает прежнее имя
  ShtormTTS-Windows. Исторические отчёты этапов (G6_*.md, CUDA_PROFILE_*,
  SAFETY_AUDIT, записи приёмок прежних комплектов) не переписывались.
- **Не переименовано (осознанно)**: модели `Shtorm-v2 Fast/Slow` и их
  каталоги `ru-v2-fast|slow`; крейт `shtorm-engine` (движок, не
  приложение); диагностические env-переменные `SHTORM_*`
  (`SHTORM_GUI_TEST_DEVICE`, `SHTORM_G62_FAKE`, `SHTORM_CUDA_IO_BINDING`,
  `SHTORM_GUI_BATCH_POOL`) — внутренние, CLI-флаги при этом не содержат
  имени приложения; рабочий каталог репозитория
  `C:\PocketTTS-GUI-Rust\ShtormTTS-Windows` (план миграции — в конце
  файла); серия NAS-архивов `ShtormTTS-Windows-full-*`.
- **Тесты**: +4 миграционные (перенос с сохранением значений/unknown-ключей
  и неприкосновенностью прежнего файла; повреждённый прежний → Unreadable
  без перезаписи; повреждённый новый не подменяется; FirstRun без обоих
  файлов). Итоги — в «Результаты последних проверок».
- **Рабочий каталог репозитория НЕ переименован** — см. «План миграции
  каталога» в конце файла (безопасный переезд вынесен в отдельный шаг по
  ТЗ).

## G6.4 — что сделано (этап завершён)

- **Отчёт**: `docs/G6_4_RESPONSIVE_GUI.md`.
- **Окно**: стартовый размер — по РАБОЧЕЙ области монитора запуска (без
  панели задач) и его DPI (`crates/gui/src/window.rs`): 85 % ширины / 82 %
  высоты, ограничения 560…1440 × 480…960 логических точек, минимум не
  больше экрана. Позиционирование — однократно через Win32 `SetWindowPos`
  (физические пиксели) до первого кадра, без resize-циклов. На 1366×768
  рабочая область 1366×728 → окно 1080×688 клиента.
- **Компоновка**: верхняя панель (название + краткий статус загрузки
  настроек), центральная прокручиваемая форма (`ScrollArea`, solid-
  полоса), нижняя закреплённая панель (кнопки/статус/прогресс/ошибки) и
  отдельный журнал с собственной прокруткой и регулируемой высотой
  (перетаскивание верхней кромки, авто-скрытие при высоте окна < 460).
- **Адаптивность**: две колонки, когда фактическая ширина ≥
  `two_columns_threshold()` (~616 пт, выведено из минимальных размеров
  содержимого: подпись 150 + ползунок 80 + значение 56 + отступы), иначе
  одна; форма в жёстком слоте `content_w` (≤1160) и центрируется; строки
  путей — LTR с фиксированной кнопкой «Обзор…» 84 точки; длинные
  неразрывные пути получают мягкие переносы (U+200B); подписи — ячейка
  150 точек, растущая по фактическому тексту (не более 45 % ширины).
- **G6.4-type-e03342f (размеры шрифтов по выбору заказчика)**: Body/
  Button 15, Small/Monospace 14, Heading 19 — как в e03342f (G6.4-fix);
  `configure_style` задаёт `text_styles` этими значениями, геометрия
  строк синхронно 26 пт / отступы (10, 8) / иконка 16+5 / «Обзор…» 92 /
  запас значений 64; вспомогательный текст — `.small()` (14 пт) с
  контрастным цветом; runtime-тест `typography_and_spacing_are_readable`
  фиксирует диапазоны 15/14/≥Body+3 (DPI-масштабирование — egui,
  глобальный `pixels_per_point` не увеличивается); высота строки 24, отступы
  (8, 4), `indent` 18, иконка чекбокса 14+4; кнопка «Обзор…» 84, запас
  под значение ползунка 56; второстепенный текст 12 пт с контрастным
  цветом (серый 178 на тёмной, 88 на светлой) вместо `.small().weak()`;
  цвета валидно/проблема/предупреждение зависят от темы; заголовки секций
  Heading 15. Блок «Модель и устройство» — строго вертикальный: модель →
  каталог → разрешённый путь → устройство → onnxruntime.dll → подсказка
  → воркеры → предупреждения INT8 (две колонки в блоке запрещены ТЗ).
  Длинный путь модели переносится мягкими ZWSP-точками.
- **Сохранено без изменений**: все настройки и их сериализация (старые
  конфиги, unknown-key round-trip), FP32/INT8, CPU/CUDA, пакетные режимы
  1×2/2×2, EOS/паузы, отмена, автосохранение G6.2.3, GUI без консоли.
  Движок/IPC/ONNX/CUDA/Job Object не затрагивались.
- **Проверки**: `cargo fmt --all -- --check`; clippy 0; `cargo test
  --release` — 273 passed / 0 failed / 31 ignored (весь workspace, из них
  `shtorm-gui` 148); однократный `cargo build --release`. GUI-приёмка на
  реальном release EXE (до fix, базовая сборка `bb2ea85`): ресайз
  620…1350, maximize/restore, прокрутка формы и журнала, пакет 4 файла,
  отмена, длинные кириллические пути/ошибки валидации, ComboBox у нижнего
  края, hybrid 2×2 selftest. Скриншоты — `out/g64/shots/`, журнал —
  `out/g64/acceptance_run2.log`.
- **Ограничение**: реальные 125/150/200 % DPI на стенде недоступны
  (монитор 1366×768@100 %); матрица DPI покрыта юнит-тестами расчёта
  окна, визуально проверены доступные размеры окна.

## G6.3 — что сделано (предыдущий этап)

- **Отчёт**: `docs/G6_3_INT8.md` (исследование графов, фактическое
  распределение EP по ORT-профилю, реализация, бенчмарки 8×3, качество,
  регрессии, GUI-приёмка, portable).
- **Движок**: `ModelPrecision::{Fp32,Int8}` в `LoadOptions` (дефолт Fp32);
  единый `GraphStems`; INT8 = `flow_lm_main_int8/flow_lm_flow_int8/
  mimi_decoder_int8` + FP32 `mimi_encoder/text_conditioner` (INT8-версий
  этих графов нет). Отсутствие файла — явная ошибка, fallback запрещён.
  Интерфейсы всех трёх INT8-графов побайтово идентичны FP32 (protobuf +
  ORT-метаданные) — KV-cache/I/O Binding/DSP не менялись.
- **GUI**: ОДИН список «Модель» из 5 пунктов — `Shtorm-v2 Fast (FP32)`
  (дефолт-семантика прежняя), `Fast (INT8)`, `Shtorm-v2 Slow (FP32)`,
  `Slow (INT8)`, `Свой каталог ONNX`; отдельного поля точности НЕТ.
  Сериализация `"Fast"/"Slow"/"FastInt8"/"SlowInt8"/"Custom"` — старые
  конфиги как прежде; unknown-key round-trip и автосохранение G6.2.3
  работают (E2E 9/9). Подсказка состава при INT8; предупреждение (не
  блокировка) при CUDA+INT8.
- **Передача по цепочке**: `GuiSettings → pipeline_options →
  PipelineOptions.precision → LoadOptions` каждого Pocket (пул/гибрид);
  IPC `Cmd::Init` несёт GuiSettings — новые варианты доходят до дочерних
  процессов без изменений протокола; CLI synthesize/smoke/bench — флаг
  `--precision`.
- **Факты CUDA (ORT-профиль)**: `MatMulInteger`/`DynamicQuantizeLinear`
  CUDA EP НЕ выполняет — все квант-узлы на CPU EP, на 2 чанка main
  3610 D2H + 7220 H2D Memcpy. Warm-замер: CUDA INT8 в **2.7× медленнее**
  FP32 (+167…+175%); I/O Binding совместим и активен. Режим оставлен
  доступным, помечен экспериментальным (предупреждение в GUI).
- **Бенчмарки (3 прогона × 12 чанков, медиана с/чunk)**: CPU Fast
  1.973→1.338 (**−32.2%**), CPU Slow 2.409→1.797 (**−25.4%**); private
  bytes CPU −52…−55% (475→213 / 499→240 МБ); CUDA Fast 0.400→1.101,
  Slow 0.433→1.154 (регрессия, см. выше). VRAM почти не экономится
  (+1461→+1137 МБ cold).
- **Качество INT8**: длинный текст 9 чанков 4/4 режимов — длительности
  −0.2…−0.4%, тишина/пики/клиппинг сопоставимы, NaN/Inf/обрывов нет;
  детерминизм (seed → побитово тот же WAV). Слушательские WAV —
  `out/g63/wav/quality_*.wav`. Человеческое прослушивание не проводилось.
- **FP32 не изменился**: WAV побитово = эталонному бинарю af005f7
  (fast/slow CPU, fast CUDA); real-батареи CPU и CUDA (matrix, overwrite
  WAV/MP3/Opus, batch overwrite mixed, batch cpu, eos parity, cuda pool
  12/12 45.5 с, cuda hybrid 12/12 42.7 с VRAM к базе) — зелёные.
- **Проверки**: fmt OK; clippy 0; `cargo test --release` — **264 passed /
  0 failed / 31 ignored** (+5 юнит и ignored-real `real_batch_cpu_int8`,
  полный путь GUI, INT8≠FP32 — доказательство реальной загрузки).
- **Portable**: `dist\ShtormTTS-Portable-2026-11-11-g63-final-v2` — чистое
  дерево `d615532` (dirty=false), 60 файлов (+6 INT8-графов), 3610.9 MiB,
  exe SHA256 `4AE97D21…DBF88D7`, hardlink-payload (диск C: заполнен).
  Приёмка 9/9: манифест/SHA256, portable-check, FP32/INT8 × CPU/CUDA
  selftest (в логе реальная загрузка `flow_lm_main_int8`), INT8 batch 2/2,
  настройки восстановлены. Каталог `...-g63-final` (без -v2) собран из
  dirty-дерева — не эталон, не удалялся. `g623-final` и прежние не тронуты.

## Архитектура (кратко; подробно — AGENTS.md, docs/ARCHITECTURE.md)

- `crates/shtorm-engine` — ONNX-движок (порт teratts-android), FP32-only,
  `Device::{Cpu,Cuda}`; CUDA: I/O Binding состояний main — обычный путь
  (`io_states.rs`; реверс `SHTORM_CUDA_IO_BINDING=0`; только main-граф).
- `crates/text-processing` — chunking (golden 96), char_rules (314),
  паузы (20; задокументированное расхождение приоритетов с Python).
- `crates/audio-processing` — `stream.rs`: `StreamingWav` (уникальный
  `.partial`, create_new), `finish()` закрывает контейнер, отдельная
  необратимая `FinalizedWav::publish()` (MoveFileW без замены /
  MoveFileExW REPLACE|WRITE_THROUGH при overwrite), RIFF-лимит.
- `crates/app-core` — `pipeline.rs` (`synthesize_stream` с фазами
  `RunPhase::{Generating,Finalizing,Publishing}`, `StreamError` c
  `publish_failed`), `pool.rs` (воркеры, backpressure, отмена), `sink.rs`
  (`AudioSink::finish` + `FinalizedSink::publish`; WavSink/FfmpegSink),
  CLI-бинари (smoke/bench/synthesize).
- `crates/gui` — `settings.rs` (round-trip, атомарная запись),
  `app.rs` (форма, фазы → отключение «Стоп» и статус «Сохранение
  результата…»), `job.rs` (execute_job/execute_batch, безопасность путей:
  проверка ДО создания каталогов, `create_dir_all_no_reparse`,
  повторная валидация), `batch.rs` (план/обход/отчёт), `resources.rs`
  (exe-relative резолвер), `main.rs` (+ `--portable-*` режимы).
- `tools/build-portable.ps1` — портативный комплект; `tests/golden/` —
  golden-кейсы; `docs/` — подробные документы.

## G5.1 — что сделано (этап G5.1)

- **Порядок проверки путей** (`gui/job.rs`): `ensure_output_path_safe`
  (reparse-точки, принадлежность каталогу результата, совпадение с
  текстом/голосом/моделью) строго ДО создания каталогов; недостающие
  каталоги создаёт `create_dir_all_no_reparse` (без следования по
  junction/symlink); после создания — повторная валидация. Повторная
  проверка предотвращает обнаруженные сценарии подмены через junction,
  но НЕ гарантирует абсолютной защиты от конкурентной подмены пути между
  проверкой и открытием (присущее check-then-open окно остаётся).
- **Фазы и точка решения о публикации**: `AudioSink::finish()` (закрыть
  контейнер) отделён от `FinalizedSink::publish()` (необратимый
  перенос/замена); решение — единая точка между генерацией и
  финализацией. Отмена до неё → Cancelled без публикации; после неё —
  конвейер доходит до конца, UI отключает «Стоп» и показывает «Сохранение
  результата…» (в пакете «Стоп» возвращается между файлами), статус
  честно Completed.
- **Сообщения перезаписи** (одна семантика в одиночном/пакетном режиме):
  «ФАЙЛ ОБНОВЛЁН (старый заменён)» только при реально существовавшем
  файле; «ГОТОВО (создан новый файл)»; «Пропущено» при выключенной
  перезаписи; «ОТМЕНЕНО … замена НЕ выполнена — старый файл сохранён
  побайтово»; «ОШИБКА ПУБЛИКАЦИИ» — сбой публикации, старый файл не
  изменён. `replaced_existing` отличает замену от создания.
- **Тесты**: барьерные тесты конкурентной отмены (Barrier, без sleep);
  песочницы %TEMP% — junction в родителе результата (отказ ДО создания),
  create_dir_all_no_reparse, выход внутри каталога модели.

## G5.2 — что сделано (текущий этап: финальная проверка + комплект)

- **Реальный клик-проход GUI** (впервые): ручной визуальный контроль
  пользователем в живом окне + автоматизированный UIA-проход
  (System.Windows.Automation + скриншоты). Подтверждено руками: запуск,
  кириллица; переключение тёмной/светлой темы; модель Fast/Slow; CPU/CUDA
  и «Воркеров вручную»; выбор голосового WAV через файловый диалог
  («Обзор…», rfd); форматы WAV/MP3/Opus с раздельными пресетами; флажок
  перезаписи сохраняется после перезапуска; синтез кнопкой «Запустить
  синтез» (прогресс K/N чанков, отзывчивость), «Стоп» во время генерации,
  повторный запуск после отмены до Completed (в песочнице остались
  `.partial` и диагностический журнал отмены + готовый WAV). UIA-проходом:
  отсутствие импорта Python-настроек, EOS-список без «Авто» (только числа),
  дефолты −4/5/3 в JSON, свёртки, кнопки журнала.
- **Найден и исправлен баг темы** (коммит G5.2): при `theme_dark=true`
  окно стартовало со светлым дефолтом eframe — `theme_applied`
  инициализировался равным настройке, `set_visuals` не вызывался ни разу.
  Теперь первый кадр применяет тему из настроек (замер средней яркости
  окна при старте: 32.1 против ~205 до фикса; регрессионный тест
  `first_frame_must_apply_theme`).
- **Наблюдения UI (не блокеры, без правок оформления)**: exe консольной
  подсистемы — рядом с окном открывается консоль (нужна для
  `--portable-*` диагностики в stdout); при полностью раскрытых секциях и
  окне ~807 px нижние секции уходят за край — пользователь разворачивает
  окно или сворачивает секции; JSON настроек с BOM от внешнего редактора
  не читается — честное «настройки не загружены» + дефолты (безопасно);
  UIA rect'ы элементов за клипом egui смещены относительно рендера
  (ограничение автоматизации, не приложения).
- **Финальный портативный комплект**:
  `C:\PocketTTS-GUI-Rust\dist\ShtormTTS-Portable-2026-11-10-g52-final` —
  git `44014e5` (dirty=false), 54 файла, 3403.2 MiB, exe SHA256
  `3BE40CA88AAC2F59BE25F6F2B50AB4DAFE7A670EA70765136A2505FAF99BC888`;
  CUDA I/O Binding включён по умолчанию (лог «io binding active» в
  selftest). Подробности проверок — `docs/PORTABLE_BUILD.md` (раздел G5.2).

## CUDA-P2B.1 — что сделано (предыдущий этап исследования)

- Отчёт: `docs/CUDA_PROFILE_P2B1.md` (таблицы A/B/C, Python, график
  `out/cuda_p2b1/p2b1_gpu_throughput.svg`). Исходники Rust/GUI/Python-
  проект/модели/комплекты не менялись; новые инструменты —
  `tools/bench-cuda-multiprocess.ps1`, `bench-cuda-gpu-monitor.ps1`,
  `bench-cuda-cpu-sampler.ps1` (raw — `out/cuda_p2b1/`).
- Стенд: 13 чанков/64.01 с речи, seed 42, temp 0.3, steps 1, EOS −4/5/3,
  FP32/TF32=0, I/O binding on; каждый процесс — свой `Pocket`/ORT CUDA EP,
  свой WAV. Прогрев + 3 повтора. Барьера нет (NAS-блокер, исходники не
  менялись): внешние окна по таймстемпам логов; старты A3 ≤64 мс,
  одновременность 98–99%.
- **A (независимые процессы × 1 воркер)**: 1→2→3 процесса — throughput
  8.34→9.76→10.05 речи-с/с синтеза (**+17%/+21%**), wall группы
  9.81→15.71→22.14 с, окно процесса 7.68→13.11→19.00 с, GPU 42→72→80%,
  VRAM 2.75→4.90→7.05 ГБ, main.run 6.0→11.2→16.5 мс/кадр.
- **B (1 процесс × 1/2/3 воркера)**: окно 7.76→6.78→6.60 с
  (**+14%/+18%**), main.run 6.0→10.7→15.6 мс/кадр, GPU 43→45→48%,
  VRAM 2.75→4.83→6.87 ГБ; третий воркер +2.7% за +2 ГБ.
- **C (равный объём)**: 3 задания последовательно 29.27 с (6.56 речи-с/с)
  vs параллельно 22.14 с (8.67) → speedup **1.32×**, не 3×.
- **Python/PyTorch** (тот же текст): 1/2/3 процесса — 17.32/11.15/9.52 с
  синтеза (1.82×); 3 независимых задания 35.43 с (7.55 речи-с/с).
  Абсолютно Rust быстрее (A3 22.14 с / 10.05), но 7.05 vs 3.23 ГБ VRAM.
- **Причина**: не один процесс ORT (3 процесса ≡ 3 воркера), не intra-op
  потоки (threads 1/2/4 ≡), не GPU/PCIe/VRAM/питание (76 Вт из 170,
  mem ctrl 28%, PCIe <0.7 ГБ/с). Покадровая латентность: ~540 CUDA-ядер
  + 222 CPU-узла + синхронизации на кадр, GPU простаивает ~57% при
  1 воркере. Отдельные процессы добавляют +58% GPU-busy на текст
  (WDDM time-slicing контекстов); воркеры одного процесса — нет.
- **WAV**: 50/50 файлов SHA256 `5ca845c0…` = эталону P1/P2A.
- **Проверки**: fmt OK, clippy 0, `cargo test` 168 passed / 0 failed /
  18 ignored, release OK.
- **Решение**: многопроцессный режим GUI **не внедрять** (3 процесса —
  2.6× VRAM и 3× работа загрузки моделей за +21%); максимум 2 воркера
  в одном процессе (+14%, 4.8 ГБ). CUDA-P2B.2 — покадровый путь
  ORT/CUDA, не параллелизм.

## CUDA-P2B.2 — что сделано (предыдущий этап исследования)

- Отчёт: `docs/CUDA_PROFILE_P2B2.md`. HEAD `5cdf088` с верифицированным
  бэкапом на NAS; новые файлы — `crates/app-core/src/bin/diag_p2b2.rs`
  (runner `analyze`/`split`/`pool`/`process`, 7 unit-тестов) и
  `tools/bench-cuda-p2b2.ps1` (launcher матрицы). GUI и обычный алгоритм
  пакета **не менялись**; многопроцессный режим не внедрялся.
- Текст пользователя (только чтение): 10 081 Б, UTF-8 без BOM, 39 CRLF,
  5 860 символов, 818 слов, 39 абзацев, **77 чанков** (max_tokens 50).
  Три части по чанкам: 24/27/26 (3 020/3 801/3 260 Б); конкатенация
  побайтово = исходник (SHA256 `8a6eb548…`) — проверено и байтами, и хешем.
- Стенд: 3 файла, прогрев + 3 повтора на режим, порядок A/B чередовался;
  голос — эталон P2B.1 (контроль на Microsoft Brian.wav дал то же
  соотношение). 24 прогона, 0 ошибок, rc=0.
- **Результаты** (warm wall, речь 410.2 с / 77 чанков): A1 48.53 с
  (1.00×), A2 43.19 (1.12×), A3 41.14 (1.18×), B1 48.46 (1.00×),
  B2 43.71 (1.11×), B3 41.47 (1.17×). Три последовательных одиночных
  запуска CLI — 54.40 с: постоянная модель даёт **−7.6%** (1 воркер) и
  **−16.7%** (2 воркера, 45.29 с cold).
- **Процессы не лучше воркеров**: A2/A3 на 1.2%/0.8% быстрее B2/B3 при том
  же объёме, но B тратит +39%/+72% GPU-busy, +2.2%/+3.1% VRAM и +5.5%/+7.2%
  `main.run`. GPU util: A 42–46%, B 64–79% (в конце B2 падает к 44% — как
  только остаётся один процесс). VRAM 2.74/4.84/6.94 ГБ (A) против
  2.74/4.95/7.15 (B).
- **Третий воркер**: +5.0% на трёх файлах, в установившемся режиме (−7%)
  хуже двух (steady gain 1.33× у 2 воркеров против 1.24× у 3).
- **Переиспользование модели подтверждено**: ровно 1/2/3 `Pocket`
  (5/10/15 ONNX-сессий), переход между файлами 0–1 мс, повтор файла на том
  же `Pocket` даёт **побайтово тот же WAV**, что и свежий запуск; 72/72 WAV
  матрицы = эталону SHA256. Детерминизм, отсутствие переноса состояния и
  независимость от назначения воркера/процесса — доказаны.
- **Рекомендация**: один процесс, постоянный пул, **2 воркера** (4.8 ГБ):
  +20% throughput на трёх файлах, до +33% на длинной очереди; 3 воркера не
  брать; многопроцессный режим не внедрять. Переиспользование пула в GUI —
  отдельным заданием.
- Проверки: fmt OK, clippy 0 предупреждений, `cargo test --release` —
  **175 passed / 0 failed / 18 ignored**, release OK.

## G6.2 — что сделано (текущий этап)

- **Архитектура 2×2**: GUI-процесс — диспетчер (preflight, общая очередь,
  прогресс; ONNX в нём НЕ грузится), два ДОЧЕРНИХ процесса того же exe во
  внутреннем режиме `--internal-batch-worker <канал>` — по 2 постоянных
  `Pocket` (всего 4 Pocket / 20 ONNX-сессий). IPC — Windows Named Pipes
  (duplex, OVERLAPPED I/O, кадры u32+JSON, проверка PID клиента,
  PIPE_REJECT_REMOTE_CLIENTS); дочерние процессы в Job Object
  KILL_ON_JOB_CLOSE. Новые модули `gui/ipc.rs`, `gui/hybrid.rs`.
- **Диспетчер**: общая очередь — освободившийся воркер ЛЮБОГО процесса берёт
  следующий файл; state machine Pending→Assigned→Generating→Finalizing/
  Publishing→Completed/Skipped/Failed/Cancelled; ровно один терминальный
  результат на файл (дубль `file_finished` игнорируется с диагностикой);
  отчёт в порядке плана. Per-file seed разрешает диспетчер, воркер ставит на
  постоянный Pocket (паритет G6.1).
- **Отказоустойчивость**: гибель процесса (в т.ч. CUDA OOM) — разрыв IPC +
  код выхода; его незавершённые файлы Failed с диагнозом, очередь доделывает
  выживший, автоповтора нет; watchdog 300 с на молчащий процесс с назначенным
  файлом; гонка «assign между FileFinished и WorkerError» закрыта (воркер
  отвергает накопленные назначения, диспетчер закрывает busy-файл);
  shutdown с эскалацией kill только своих детей (15 с).
- **Отмена/закрытие**: стоп → нет новых назначений, cancel обоим процессам,
  генерация рвётся между чанками, Finalizing/Publishing дорабатывают
  (G5.1), незапущенные — Skipped «отменено до запуска», затем shutdown и
  выход процессов. Повторный пакет штатный.
- **VRAM**: выбор режима в GUI (`BatchCudaMode`, дефолт Economy — гибрид НЕ
  включается молча). Префлайт 2×2: 4×2355+1500 МБ; при нехватке — откат на
  1×2 с явным объяснением в журнале; <4 кандидатов — тоже экономичный.
- **Sink**: `STDIN_STALL_TIMEOUT` 1 с → 5 с — 4 одновременных ffmpeg под
  CUDA-нагрузкой давали ложные «ffmpeg не читает stdin» на Opus-старте
  (реальные Opus-сбои воспроизводились 2–4 файла из 12; после повышения —
  12/12). Обнаружение зависшего энкодера сохраняется (тесты sink зелёные).
- **Проверки**: real CUDA — 12/12 WAV побитово = 1×2 (и 6/6 на ctrl6),
  MP3/Opus 12+12, overwrite, cancel+повтор (11 доделано), taskkill PID
  ребёнка (10 готово / 2 Failed, без зависаний и сирот), VRAM возвращается к
  базе; headless EXE `--portable-selftest-hybrid` (fake-движок, 2 процесса ×
  2 воркера, 6/6, сирот 0); smoke `tools/g62_hybrid_smoke.ps1` ALL PASS;
  unit/E2E — реальные дочерние процессы через Named Pipe без GPU.
  `cargo test --release` — **229 passed / 0 failed / 30 ignored**; clippy 0;
  fmt OK; release OK.
- **Бенчмарк реального GUI (main12, прогрев + 3 повтора)**: 1×2 t4 warm
  **43.64 с** (10.41 реч-с/с), 2×2 t4 warm **38.79 с** (11.70; **−11.1%**,
  cold −7.1%), 2×2 t2 warm 39.32 с (+1.4% к t4 — в пределах дрейфа сессии,
  в P2B.3 было −2.7%); VRAM 4.9 / 9.3 ГБ. Оверхед GUI/IPC ≈ 0: совпадение с
  диагностическим H22 P2B.3 (38.88) в пределах 0.2%.
- **Portable g62**: комплект собран в НОВЫЙ каталог
  `C:\PocketTTS-GUI-Rust\dist\ShtormTTS-Portable-2026-11-10-g62-final`
  (54 файла, 3404 MiB, git `94d084f` dirty=false, exe SHA256
  `D2CCAFBD5E46B4F77D543EB56C7F4ACA6A76647B9B67D4DE39D86F461776FA26`);
  частичный `...-g62` не переиспользован. Проверки из комплекта с CWD `C:\`:
  CHECK OK (всё exe-relative), CUDA WAV + MP3 (комплектный ffmpeg), cancel →
  повтор, CUDA batch 2/2 (пул 1×2), hybrid fake 2×2 6/6; модули
  onnxruntime/cuDNN/cuBLAS/MSVC — из комплекта, из системы только драйвер
  `nvcuda.dll`; сирот 0. Чистая Windows VM не проверялась (не заявляется).

## G6.2.1 — что сделано (текущий этап)

- **Отчёт**: `docs/G6_2_1_LIFECYCLE.md` (причины зависаний, диаграмма
  жизненного цикла, правила завершения Named Pipes, порядок финальных
  событий, startup timeout/watchdog, политика Job Object, таблица E2E).
- **Дефект №1 (init-error deadlock)**: фатальная ошибка
  `build_worker_env()` больше не делает `reader.join()` бесконечным. Новый
  `finish_child()`: единственный writer сливает очередь (`WorkerError` →
  `Exiting`), затем `CancelIoEx` снимает ожидающее чтение, потоки
  джойнятся с ограничением (5 с + 2 с), при невосстановимом зависании —
  принудительный `exit(code)`. `ipc.rs`: `PipeEnd::cancel_io()` и
  `disconnect()`; `ERROR_OPERATION_ABORTED` на границе кадра = EOF.
- **Дефект №2 (жизнеспособность)**: в `Dispatch` — `ProcState`
  (Starting/Initializing/Ready/Busy/Stopping/Failed/Exited),
  `child_can_initialize` (живой НЕ готовый воркер, а не «живой PID»),
  `init_settled`, `startup_timeout_expired`, `fail_if_no_capacity`.
  `run_hybrid`: startup timeout 120 с (kill только своего PID; файлы
  Failed), проверка `try_wait()` раз в 100 мс **и без назначенных файлов**
  (авария при загрузке), watchdog 300 с сохранён. Очередь завершается
  Failed, если Ready/Busy-воркеров и способных инициализироваться
  процессов не осталось; преждевременного завершения во время легитимной
  инициализации нет.
- **Дефект №3 (финальные события)**: `Exiting` теперь отправляется через
  тот же `ev_tx` ПОСЛЕ `join` всех воркеров (`FileFinished` → `Stopped` →
  `Exiting`), writer дописывает FIFO, затем EOF. Прямая параллельная
  запись в канал и `process::exit(0)` до слива удалены. E2E-E проверяет
  порядок и отсутствие дубликатов.
- **Дефект №4 (Job Object fail-closed)**: `ChildJobGuard::ready()`;
  `assign()` при отсутствии job — ошибка; спавнер убивает свой процесс и
  возвращает Err; `run_hybrid` при любом отказе запуска/назначения
  завершает уже созданные свои процессы и не начинает синтез;
  `execute_batch_hybrid` проверяет job ДО первого процесса и отдаёт
  понятный Failed с предложением экономичного 1×2. Guard живёт весь
  пакет; `KILL_ON_JOB_CLOSE` проверен E2E-I (kill изолированного
  диспетчера → детей нет).
- **Новые E2E (fake, реальные процессы + Named Pipe, без CUDA)**: A
  init-failure первого процесса; B отказ обоих; C kill PID до Ready;
  D частичная инициализация (3/4 воркеров, `init_settled=3`); E порядок
  финальных событий; F разрыв IPC при завершении; G отказ создания Job;
  H отказ AssignProcessToJobObject; I гибель диспетчера. J — прежние
  `hybrid_e2e_fake_*` (2×2, cancel, child_killed). Всего в `hybrid::tests`
  — 24 теста (было 14).
- **Попутно**: `HybridOutcome` получил `child_exit_codes` (проверка кодов
  выхода в тестах); частичная инициализация сообщается в UI фактическим
  числом (`BatchWorkersReady` без «дотягивания» до 2/4).
- **Проверки**: fake E2E — все 24 hybrid-теста зелёные (последовательно);
  полный `cargo test --release --lib` — см. «Результаты последних
  проверок»; `cargo fmt --all -- --check` и
  `cargo clippy --all-targets -- -D warnings` — чисто. Реальные
  CUDA-регрессии и portable/визуальная проверка — по итогам этапа
  (см. отчёт и раздел ниже).

## G6.2.2a — что сделано (предыдущий этап; отдельного дока нет)

- **Отчёт**: фрагментов нет — сводка в коммите `5e53b37`; код в
  `gui/ipc.rs`, `gui/hybrid.rs`, `gui/job.rs`.
- **Дефект №1 (deadlock disconnect)**: `PipeEnd` — состояния
  Open/Closing/Disconnected; `disconnect()` переводит в Closing и снимает
  операции `CancelIoEx` БЕЗ захвата `write_lock` (зависшая запись
  прерывается отменой, а не освобождением мьютекса); активный writer
  координируется ограниченным try_lock-ожиданием; новые отправки после
  Closing отклоняются, затем `DisconnectNamedPipe`. Ни один поток не
  остаётся заблокированным на write_lock.
- **Дефект №2 (бесконечное overlapped_wait)**: каждая запись ждёт не
  дольше `WRITE_WAIT_TIMEOUT` (10 с); по таймауту — адресная отмена своей
  операции и ПОДТВЕРЖДЕНИЕ завершения; при неподтверждённой отмене буферы
  передаются фоновому «косильщику» (use-after-free исключён). То же в
  accept (таймаут подключения). `run_hybrid`: сбой доставки
  Assign/Cancel завершает СВОЙ дочерний PID, файлы — явный Failed, цикл
  диспетчера не блокируется.
- **E2E**: K (зависшая запись + конкурентный disconnect), L (стресс 3
  отправителя × closing), M1/M2 (зависший читатель), N (разрыв посреди
  кадра), O (гонка отмены, 40 раундов), P (политика ожидания + реальный
  косильщик). `cargo test --release`: 248 passed / 30 ignored; CUDA 2×2
  40.8 с / 1×2 44.2 с, паритет WAV, cancel/overwrite/MP3/Opus зелёные.
- **Portable g622-final** собран из `5e53b37` (dirty=false) —
  `C:\PocketTTS-GUI-Rust\dist\ShtormTTS-Portable-2026-11-10-g622-final`;
  GUI-приёмка 2×2 из комплекта — `out/g622_gui_acceptance.ps1`.

## G6.2.3 — что сделано (текущий этап)

- **Отчёт**: `docs/G6_2_3_GUI_AUTOSAVE.md` (политика сохранения, машина
  состояний, обработка ошибок, обоснование GUI-подсистемы, тесты,
  ограничения).
- **Автосохранение настроек при штатном закрытии** (`gui/app.rs`): явная
  машина `CloseFlow` — Idle / WaitingForJob / Saving / SaveFailed / Closing
  (вместо `close_pending`). Крестик при живом задании по-прежнему: отмена →
  CancelClose → завершение потока (публикация дорабатывает) → автосохранение
  → Close. В Closing индуцированный собственным Close `close_requested` НЕ
  отменяется — цикл Close↔CancelClose исключён (юнит-тест). `on_exit` —
  страховка для выхода мимо штатного потока (та же политика), на Drop не
  полагаемся.
- **Политики**: конфиг прочитан — save только при изменениях (снимок при
  старте; сессия без правок не создаёт tmp-файлов); файла нет (FirstRun) —
  создание разрешено; конфиг существует, но не читается — автосохранение
  ЗАПРЕЩЕНО (файл не перезаписывается, причина в статусе при старте и в
  журнале). Ошибка записи — окно удерживается, диалог «Настройки не
  сохранены»: «Повторить сохранение» / «Выйти без сохранения», старый JSON
  цел (атомарная запись прежняя).
- **Без консоли** (`gui/main.rs`): release-бинарь —
  `#![cfg_attr(all(target_os="windows", not(debug_assertions)),
  windows_subsystem="windows")]`; PE subsystem=2 (debug — 3, логи в
  терминале). Диагностика в том же EXE, вывод — через явные redirects;
  ошибка аргументов без stderr (двойной клик) — MessageBoxW. Все продакшн-
  спавны консольных детей (`ffmpeg` probe + sink, `nvidia-smi`×3,
  дочерние worker-процессы) — `app_core::hide_console()` (CREATE_NO_WINDOW).
- **Тесты**: +7 юнит app (headless egui: close_requested через
  RawInput/ViewportEvent::Close, проверка viewport-команд CancelClose/Close)
  — всего `cargo test`: **255 passed / 0 failed / 30 ignored**; fmt/clippy
  чисто. E2E на реальном release-exe (`out/g623_gui_e2e.ps1`, UIA):
  A1–A7 и B1–B5 — ALL PASS (см. отчёт §7; песочница
  `C:\ShtormG623E2E_*`, скриншоты в `shots/`). Smoke G6.1.1/G6.2 — ALL PASS.
- **Реальные CUDA-регрессии (RTX 3060)**: single CUDA 9.4 с / CPU 39.2 с,
  1×2 pool, 2×2 hybrid 12/12 (2 процесса, 4 Pocket, 40.9 с, VRAM к базе),
  hybrid cancel/overwrite/MP3/Opus, single overwrite WAV, batch CPU —
  зелёные.
- **G6.2.3-fix (небольшой дефект)**: после повреждённого конфига успешное
  РУЧНОЕ сохранение переводило файл в корректное состояние, но
  `settings_load` оставался `Unreadable` — автосохранение при закрытии
  молча пропускалось и последние правки терялись. Исправление: логика
  кнопки «Сохранить настройки» вынесена в общий метод `manual_save()`
  (используется и тестами); при `Ok(())` — снимок обновляется и состояние
  становится `Loaded`; при ошибке `Unreadable` сохраняется, повреждённый
  JSON не тронут. +4 регрессионных теста (Unreadable→ручное
  сохранение→правки→закрытие→reload; ошибка ручного сохранения; закрытие
  без ручного сохранения; Loaded→ручное сохранение→закрытие без правок —
  без повторной записи). Машина CloseFlow, атомарная запись и защита
  unknown-key не менялись; portable не пересобирался (изменение только
  состояния загрузки настроек).
- **Portable**: финальный комплект
  `C:\PocketTTS-GUI-Rust\dist\ShtormTTS-Portable-2026-11-11-g623-final`
  — git `4579ca9` dirty=false, 54 файла, 3404.1 MiB, exe SHA256
  `602F9DCB729BF51E6230296CC55E3D20F479B7852896F3965826941E9803D54B`
  (промежуточный `...-g623-autosave-no-console` от `9a74f6c` оставлен без
  изменений; продуктовый код одинаков). Структура без изменений;
  `tools/portable/README.txt` дополнен.
  Проверки из комплекта с CWD `C:\` (`out/g623_portable_acceptance.ps1`):
  portable-check OK (всё exe-relative); автосохранение в комплекте + повторное
  открытие (тема Off), no-change закрытие байт-в-байт; реальные CUDA WAV и
  MP3 (комплектный ffmpeg) без console-окон; реальный 2×2 — «4 воркера,
  Pocket загружен 4, процессов CUDA: 2», 4/4 WAV; закрытие при активном 2×2
  → отмена, автосохранение, exit 0, сирот 0, console-окон 0 — **ALL PASS**.
  Подробности — `docs/PORTABLE_BUILD.md` раздел G6.2.3.
  `g62-final`/`g622-final` не изменялись.

## G6.1.1 — что сделано (предыдущий этап)

- **Дефект №1 (потеря preflight FileDone)**: `BatchStarted{total, workers:0}`
  отправляется в `execute_batch` сразу после `plan_batch` — ДО preflight
  обоих путей; пул после `spawn_workers` шлёт новое
  `BatchWorkersReady{workers}`, которое обновляет только `batch_state.workers`
  (без пересоздания состояния и сброса счётчиков); последовательный путь —
  `BatchWorkersReady{1}` вместо собственного `BatchStarted` (двойного
  `BatchStarted` больше нет нигде). `app.rs`: дедупликация `FileDone` по
  `done_indices` с диагностикой в журнале (не молча); при `workers=0` статус
  честно показывает «воркеры готовятся…». Пакет, завершившийся до загрузки
  воркеров (всё пропущено / пул не запустился), не показывает работающих
  воркеров.
- **Дефект №2 (опечатка флага открывала GUI)**: новый модуль
  `gui/src/cli.rs` — строгий парсер: без аргументов — GUI; ровно одна
  диагностическая команда (`--portable-check/-selftest/-selftest-batch/
  -selftest-cancel`); `--help`/`-h`/`/?` — справка (exit 0); опции
  `--device cpu|cuda` / `--format wav|mp3|opus` / `--hold-ms <u64>` — только
  с командой (до или после), значение обязательно и валидно; любые
  неизвестные/повторные/лишние аргументы — сообщение в stderr + справка,
  **exit 2, окно не открывается, Pocket не грузится** (выход до
  `eframe::run_native`). Инцидентный флаг `--portable-batch-selftest`
  воспроизводится тестом.
- **Тесты**: +13 юнит (Test A–F пакетного состояния по §4, порядок событий
  execute_batch, 4 CLI-теста) — итого **207 passed / 0 failed / 23
  ignored**; smoke EXE в изолированной песочнице (`tools/g611_cli_smoke.ps1`)
  — ALL PASS (9 ошибочных вариантов exit 2 без окна, help/check, GUI без
  аргументов жив ≥4 с и закрыт exit 0); headless GPU
  (`tools/g611_headless_gpu.ps1`) — ALL PASS (пул 2/2, отмена/повтор,
  сиротских ffmpeg 0). Real CUDA: новый
  `real_batch_cuda_pool_partial_skip_events` (6 существуют + 6 синтез:
  ранние Skipped до `BatchWorkersReady`, счётчики событий == BatchReport,
  Pocket 2 загрузки, существующие побайтово целы) + регрессии
  pool/cancel/overwrite/matrix/overwrite_wav/batch_cpu — все зелёные;
  VRAM без утечки (584→722 МБ в тесте, 554 МБ после серии).
- **Визуальная приёмка**: полным «глазами» на идущем пакете не выполнялась
  (как и в G6.1); доступными средствами подтверждены открытие/закрытие
  обычного окна, headless-пакет пула, реальный порядок событий смешанного
  пакета (соответствует UI-модели Test A) и совпадение счётчиков с отчётом.
  Подробности и ограничения — `docs/G6_1_1_FIXES.md` §6–7.

## G6.1 — что сделано (предыдущий этап)

- **Постоянный пул в пакетном CUDA**: `app-core/persistent.rs` (слот
  `WorkerSlot`, одалживание `Loaned`+`loaned_real_worker_factory` с per-file
  seed, параллельный `spawn_workers`, динамическая очередь
  `run_dynamic_queue` с отравлением слота при сбое движка/панике);
  `pipeline::synthesize_stream_with_worker_factory` (файл целиком на одном
  внешнем Pocket, workers=1); `RealWorker::set_seed` (say_chunk пересеивает
  RNG на каждый чанк → переиспользование Pocket идентично свежей загрузке);
  `diagnostics::gpu_free_mb` (VRAM-префлайт N×2355+900 МБ).
- **GUI**: `batch.rs` — `preflight_batch` (все решения ДО воркеров:
  конфликты/пути/существующие результаты) + `run_prepared_parallel`
  (параллельный раннер) + прежний последовательный `run_batch`;
  `job.rs` — `execute_batch` выбирает путь (CUDA и ≥2 кандидатов → пул;
  `SHTORM_GUI_BATCH_POOL=0` — диагностический откат), авто 2 воркера /
  ручной выбор не игнорируется, префлайт с деградацией до 1 (авто) или
  предупреждением (ручной), сбой загрузки пула → честный Failed всех
  файлов-кандидатов без неопределённого состояния; ошибка движка отравляет
  Pocket (не переиспользуется), publish_failed — нет.
- **UI**: per-file модель `BatchUiState` — полоса «файлы K/N (готово X |
  ошибок Y | пропущено Z)» + строка на каждый активный файл (чанки/фаза);
  события параллельных файлов различаются по индексу; «Стоп» доступен, пока
  хоть один активный файл в Generating (публикующиеся дорабатывают).
  Отмена/публикация/семантика G5/G5.1 не менялись (см. G6-док §5–7).
- **Real-проверки (RTX 3060, набор main12 из P2B.3, seed 42, Леванов)**:
  паритет — пул 2 воркера, Pocket загружен ровно 2 раза, все 12 WAV
  ПОБИТОВО = пофайловому пути, 77/77 чанков, VRAM без утечки (592→697 МБ),
  сиротских ffmpeg 0; отмена (готовое цело, повтор доделал 11/12);
  overwrite=false побайтово цел / =true «обновлён» без .partial; MP3+Opus
  12+12 контейнеров; GUI-exe `--portable-selftest-batch` (headless) — пул 2,
  2 загрузки, 2/2. Бенчмарк: old 69.3 → pool1 51.4 (−25.9%, 1 Pocket) →
  pool2 43.5 с (−37.3%, 2 Pocket, 4.84 ГБ) — совпадает с diag P2B.3 A2
  (43.57 с). Полной визуальной проверки живого окна на идущем пакете НЕ
  было (см. G6-док §11; пользователь открывал окно с пустыми тестовыми
  настройками).
- **Найден и исправлен латентный дефект A4**: `panic_text(&p)` по
  `&Box<dyn Any>` ансайзится в TypeId Box — текст паники терялся
  («неизвестная паника»); теперь `p.as_ref()` (pool.rs 2 места +
  persistent.rs). Флейк-тест `random_seed_resolved_once_and_reported`
  стабилизирован (одинаковые наносекунды таймера Windows в release).

## CUDA-P2B.3 — что сделано (предыдущий этап)

- Отчёт: `docs/CUDA_PROFILE_P2B3.md`. Новые файлы —
  `crates/app-core/src/bin/diag_p2b3.rs` (команда `hybrid`: N процессов ×
  W воркеров, общая claim-очередь, гейт готовности всех Pocket всех
  процессов, 4 unit-теста) и `tools/bench-cuda-p2b3.ps1` (launcher с
  VRAM-префлайтом). GUI и штатный batch pipeline **не менялись**.
- Стенд: тот же текст пользователя (77 чанков, 410.2 с), сбалансированное
  DP-разбиение по абзацам на **12 файлов (5–8 чанков)** и контрольный
  набор **6 файлов (11–16)**; конкатенация побайтово = исходник (SHA256
  `8a6eb548…` до и после). Матрица a1/a2/a3/a4/b2/**h22**/b4, прогрев + 3
  повтора, порядок чередовался; доп. серия threads=2 (h22, a4).
- **H22 (2×2) — быстрее всех**: main12 38.88 ± 0.55 с warm (1.30×, 10.70
  реч-с/с), ctrl6 39.65 ± 0.88 (1.23×); диапазоны повторов не
  пересекаются ни с одним конкурентом. Против A2 −10.8%, A4 **−17.6%**,
  B4 −8.6%, A3 −9.9%. Steady gain 1.38× (максимум; A4 1.13×, B4 1.25×).
- **A4 (1×4) — провал**: 47.19 с, медленнее A2/A3; чанк 2334 мс. Не CPU
  (threads=2 даёт лишь −3%), не VRAM — сериализация 4 stateful-циклов
  ORT в одном процессе.
- **B4 (4×1) нестабилен по VRAM**: единственный CUDA OOM серии (BFC-arena
  на декодере, 4 контекста, пик 9.4 ГБ) — 1 раунд из 4; claim-очередь
  сохранила пакет (11/12), раунд исключён, статистика по r1/r3/r4.
- threads=2: h22 37.82 с (11.00 реч-с/с) — ещё −2.7%; a4 45.79 — отставание
  сохраняется.
- Паритет: все WAV всех валидных раундов (450 матрицы + t2 + прогревы)
  побайтово = одиночным запускам CLI; переход файл→файл 0.7–1.8 мс; VRAM
  после каждого раунда возвращается к базе (~550 МБ); 4 Pocket = 9.1–9.4 ГБ.
- **Рекомендация G6**: базовый режим 1×2 (4.9 ГБ); «максимум скорости» на
  12-ГБ картах — гибрид 2×2 (9.2 ГБ) с префлайтом VRAM ≥ ~10.3 ГБ и
  откатом на 1×2; 1×3/1×4/4×1 не внедрять.
- Проверки: fmt OK, clippy 0, `cargo test --release` — **179 passed /
  0 failed / 18 ignored**, release OK.

## Результаты последних проверок (2026-11-12, Windows, release)

- **G6.5 (переименование)**: `cargo fmt --all -- --check` OK;
  `cargo clippy --all-targets --release -- -D warnings` — 0;
  `cargo test --release` — **277 passed / 0 failed / 31 ignored** (+4
  миграционных); `cargo build --release` — единственный
  `target\release\PocketTTS-GUI-Rust.exe` (PE subsystem=2 WINDOWS_GUI;
  устаревший артефакт `shtorm-gui.exe` удалён). Реальный EXE:
  `--help` — «PocketTTS-GUI-Rust — запуск:», exit 0; smoke
  `tools/g611_cli_smoke.ps1` 14/14 ALL PASS (exit-коды/справка/portable-
  check/GUI открывается и закрывается exit 0); `tools/g612_cli_smoke.ps1`
  ALL PASS; `tools/g62_hybrid_smoke.ps1` ALL PASS (fake 2×2: 2 процесса, 4
  воркера, 6/6, сирот 0 — дочерние процессы нового EXE через
  `current_exe()`). Real: `real_batch_cpu` ok (пакет 5 файлов, 9.7 с);
  CUDA `real_batch_cuda_hybrid` — 12/12, 4 воркера, Pocket 4, процессов
  CUDA 2, 41.2 с, VRAM 552→683 МБ; `real_batch_cuda_hybrid_cancel` —
  отмена+повтор 11 готово/1 пропущено, ok. `build-portable.ps1`
  отвергает `ShtormTTS-Portable-*` (проверено, каталог не создаётся).
  Полный лог тестов — `out/g65_test_full.log`. Визуальная проверка
  заголовка окна и portable-сборка — за пользователем (по ТЗ).
- **G6.3** (для истории): `cargo fmt --all -- --check` OK;
  `cargo clippy --all-targets --release -- -D warnings` — 0; `cargo test
  --release` — **264 passed / 0 failed / 31 ignored** (+5 новых G6.3 и
  ignored-real `real_batch_cpu_int8`); FP32 WAV побитово = бинарю `af005f7`
  (fast/slow CPU, fast CUDA); real-батареи CPU (matrix, overwrite
  wav/mp3/opus, batch overwrite mixed, batch cpu, eos parity) и CUDA
  (matrix, overwrite, pool 12/12 45.5 с, hybrid 12/12 42.7 с) — зелёные;
  UIA-E2E комбобокса `out/g63_gui_e2e4.ps1` — 9/9 (клик-выбор Slow (INT8),
  автосохранение, предупреждение CUDA+INT8, legacy-семантика, unknown-key);
  portable-приёмка `out/g63_portable_acceptance.ps1` — 9/9. Бенчмарки и
  профили — `out/g63/` (bench_cpu.txt, bench_cuda.txt, prof_cuda_int8/),
  слушательские WAV — `out/g63/wav/`.
- **G6.2.3 + G6.2.3-fix** (для истории): `cargo fmt --all -- --check` OK;
  `cargo clippy --all-targets --release -- -D warnings` — 0; `cargo test
  --release` — **259 passed / 0 failed / 30 ignored** (2 контрольных
  прогона подряд; +7 close-flow, +4 ручное-сохранение/Unreadable); `cargo build --release` OK;
  PE subsystem release=WINDOWS_GUI (debug=CONSOLE). E2E реального EXE
  (`out/g623_gui_e2e.ps1`): A1/A3 тема+свёртки round-trip, A2 MaxSpeed в
  JSON (в юнит-тесте), A4 закрытие при активной генерации (cancel+save+
  exit 0, сирот 0), A5 read-only JSON → диалог+retry+exit без сохранения
  (файл цел), A6 unknown key, A7 повреждённый конфиг не перезаписан,
  B1/B2 без новых console-окон, B3 fake 2×2 (2 процесса/4 воркера/6 файлов),
  B4/B5 диагностика+ExitCode — **ALL PASS**. Smoke `tools/g611_cli_smoke.ps1`
  и `tools/g62_hybrid_smoke.ps1` — ALL PASS. Real CUDA: single CUDA 9.4 с /
  CPU 39.2 с, 1×2 pool, 2×2 hybrid 12/12 (2 процесса, 4 Pocket, 40.9 с),
  hybrid cancel/overwrite/MP3/Opus, overwrite_wav, batch_cpu — зелёные.
- `cargo test --release` (G6.2.2a, для истории) — **248 passed / 0 failed /
  30 ignored**; clippy/fmt чисто; CUDA 2×2 40.8 с / 1×2 44.2 с, паритет,
  cancel/overwrite/MP3/Opus/гибель ребёнка зелёные, сирот нет.
- **CUDA P2A.1-бенчмарк G5.2** (13 чанков/64.01 с, 1 воркер, bench_clean,
  после прогрева, 3 прогона): 9.37 / 9.42 / 9.50 с, RTF 0.134–0.136,
  wall 9.6–9.8 с. Фон на момент замера: GPU ~17% (DWM/оверлей NVIDIA/
  медиа-плеер), CPU 21%, VRAM 605 MiB системными; монитор-прогон:
  GPU util avg 42.9% / max 49%, VRAM max 2770 MiB. **WAV SHA256
  `5CA845C0…BD83FF` = эталону P1/P2A/P2A.1 во всех прогонах** — путь
  вычислений идентичен, отличие от 8.79–8.89 с объясняется фоновой
  загрузкой стенда, не кодом. `SHTORM_CUDA_IO_BINDING=0` включает legacy
  (33.21 с, RTF 0.474, тот же SHA256).
- **Портативность g52-final** (копия `C:\ShtormG52PortTest`, запуск из
  `C:\`): `--portable-check` OK (все пути из каталога exe); CPU WAV
  selftest RTF 0.968; CUDA WAV/MP3/Opus RTF 0.387/0.404/0.404 с
  комплектным ffmpeg и «io binding active»; batch 2/2 (подкаталог
  сохранён); cancel → Cancelled на 1/6 + повтор → Completed (RTF 0.167);
  модули CUDA-прогона — все ORT/cuDNN/cublas/MSVC DLL из комплекта, из
  системы только драйвер nvcuda и API-set; GUI-окно открывается, тема
  при старте тёмная (38.9), «Лог чанков» toggle+save → JSON true/false,
  настройки после теста восстановлены из example (SHA256 равен).

## Актуальные ограничения

- **CUDA INT8 (G6.3) — экспериментальный режим**: работает корректно, но
  в ~2.7× медленнее FP32 (квант-узлы `MatMulInteger`/
  `DynamicQuantizeLinear` CUDA EP не поддерживает — они на CPU EP с
  покадровыми Memcpy; доказано ORT-профилированием, docs/G6_3_INT8.md §3).
  GUI предупреждает, но не блокирует и не меняет выбор. Для INT8
  рекомендован CPU (там он на 25–32% быстрее FP32 и вдвое легче по RAM).
- Точности не переключаются молчаливо: INT8 без любого из трёх
  `_int8.onnx` — явная ошибка с именем файла; FP16/BF16/TF32 запрещены
  по-прежнему.
- ORT грузится в процесс GUI один раз: смена CPU↔CUDA — перезапуск
  приложения (сообщение в UI). Скрытого fallback CPU↔CUDA нет.
- После начала необратимой публикации отмена не отзывает замену — UI
  отключает «Стоп» и показывает «Сохранение результата…»; это заданное
  поведение единой точки решения, а не гонка.
- CUDA I/O Binding: только main-граф (flow/decoder — обычный путь),
  статические формы состояний; 2 воркера дают ~4% wall на одиночном файле,
  но в пакете пул 2 воркера даёт −37% (G6.1).
- Постоянный пул (G6.1/G6.6): пакетные CPU И CUDA с ≥2 файлами-кандидатами
  (G6.6 перевёл CPU-пакеты с пофайлового пути на пул; пакеты из 1 файла и
  `SHTORM_GUI_BATCH_POOL=0` — прежний пофайловый путь); полный список —
  `docs/G6_PERSISTENT_POOL.md` §12 и `docs/G6_6_PARALLEL_PROCESSING.md` §13
  (в т.ч. визуальная проверка живого окна на идущем пакете не выполнялась).
- Гибрид/мультипроцесс P×W (G6.2/G6.2.1/G6.6): только пакет, только
  осознанный выбор (пресет «Производительный» CUDA или ручной «Свой»;
  CPU-мультипроцесс — только «Свой», выигрыша не показал) и префлайт
  свободной VRAM (иначе экономичный пул с записью в журнал); автоповтора
  файлов после гибели процесса НЕТ (Failed с диагнозом); watchdog 300 с,
  startup timeout 120 с; `SHTORM_G62_FAKE=1` — тестовый fake-движок без
  ONNX; при отказе Windows Job Object мультипроцесс fail-closed
  (предлагается однопроцессная конфигурация); полный список —
  `docs/G6_2_HYBRID_POOL.md` §13 и `docs/G6_2_1_LIFECYCLE.md` §11.
- **G6.2.1 — portable/визуальная проверка не выполнялась в этой среде**:
  release собран, fake/real CUDA регрессии пройдены, но живое GUI-окно 2×2
  и portable-комплект требуют интерактивного рабочего стола и отдельного
  прогона; это единственный незакрытый пункт приёмки G6.2.1 (код и тесты
  готовы).
- Денойз DPDFNet: РЕАЛЬНЫЙ инференс впервые выполнен в BUG-DENOISE
  (CPU FP32/INT8, CUDA-Pocket, P=2 IPC, batch, SRT; модель Ceva-IP/DPDFNet
  из HF-кэша; downstream-доказательство побитовым пересчётом). С
  BUG-DENOISE.1 стандартный полный комплект содержит ОДИН общий файл
  `models/denoiser/dpdfnet2_48khz_hr.onnx`; приложение принимает legacy
  копию в каталоге выбранной модели, повреждённый shared даёт Failed без
  fallback (см. README-PORTABLE и AGENTS); decode_steps>1 не мерили.
- WAV > ~4 ГиБ — явная ошибка (RF64/разбиение — будущая функция).
- RTF GUI включает загрузку моделей (короткие тексты: RTF>1 — норма).
- Портативный комплект проверен на машине разработки; чистая Windows VM
  без Python/Torch/ORT/FFmpeg не проверялась. Модели/голос без
  подтверждённой лицензии на редистрибуцию (личное использование).
- **G6.2.3 — GUI без консоли**: release-exe — Windows GUI-подсистема
  (консольного окна нет ни у GUI, ни у дочерних worker-процессов,
  `ffmpeg`/`nvidia-smi` спавнятся с CREATE_NO_WINDOW). Диагностика
  `--portable-*` в том же EXE; вывод и ExitCode доступны через явно
  перенаправленные stdout/stderr (System.Diagnostics.Process, PowerShell
  redirect, pipes). При запуске из интерактивного `cmd.exe` без redirect
  cmd не ждёт GUI-приложение — для сценариев использовать redirect.
  MessageBox для ошибок аргументов — только когда stderr отсутствует вовсе.
- **G6.2.3 — автосохранение настроек**: только при штатном закрытии окна
  (Диспетчер задач/`taskkill /F`/завершение сеанса — без сохранения);
  конфиг, не прочитанный при старте (в т.ч. JSON с BOM от внешнего
  редактора), автоматически НЕ перезаписывается — политика осознанная;
  ошибка записи требует выбора пользователя (Повторить / Выйти без
  сохранения).
- UI: при полностью раскрытых секциях и окне ~807 px нижние секции уходят
  за край — свернуть секции или развернуть окно.
- README-PORTABLE.txt комплектов до g52-final включительно содержит
  формулировку «Existing audio files are never overwritten» — с G5
  неточно: перезапись возможна явным чекбоксом (атомарно, после успешного
  синтеза). Исходник `tools/portable/README-PORTABLE.txt` исправлен для
  будущих сборок; комплект g52-final задним числом не менялся.

## Сборка / запуск / проверки (Windows, Git Bash)

```bash
export PATH="$HOME/.cargo/bin:$PATH"
cargo build --release
cargo test && cargo clippy --all-targets   # норма: 0 failed / 0 warning
# реальные проверки GUI (по ОДНОМУ устройству на процесс):
cargo test -p pockettts-gui-rust --release --lib real_matrix_device -- --ignored --nocapture
SHTORM_GUI_TEST_DEVICE=cuda cargo test -p pockettts-gui-rust --release --lib \
  real_matrix_device -- --ignored --nocapture
cargo test -p pockettts-gui-rust --release --lib real_overwrite_wav -- --ignored --nocapture
cargo test -p pockettts-gui-rust --release --lib real_overwrite_mp3_opus -- --ignored --nocapture
cargo test -p pockettts-gui-rust --release --lib real_ffmpeg_error_existing_result -- --ignored --nocapture
cargo test -p pockettts-gui-rust --release --lib real_batch_overwrite_mixed -- --ignored --nocapture
cargo test -p pockettts-gui-rust --release --lib real_batch_cpu -- --ignored --nocapture
cargo test -p pockettts-gui-rust --release --lib real_eos_parity -- --ignored --nocapture
# unit/E2E G6.2 (без GPU: реальные дочерние процессы + fake-движок)
cargo test -p pockettts-gui-rust --lib hybrid::
cargo test -p pockettts-gui-rust --lib ipc::
# smoke реального EXE (fake-гибрид + CLI внутреннего режима)
powershell -NoProfile -ExecutionPolicy Bypass -File tools/g62_hybrid_smoke.ps1
# real-тесты гибрида G6.2 (по одному на процесс)
SHTORM_GUI_TEST_DEVICE=cuda cargo test -p pockettts-gui-rust --release --lib \
  job::tests::real_batch_cuda_hybrid -- --exact --ignored --nocapture --test-threads=1
# ... real_batch_cuda_hybrid_cancel / _overwrite / _mp3_opus / _child_killed
#   и бенчмарк real_batch_cuda_hybrid_bench (~15 мин)
# real-тесты пула G6.1 (по одному на процесс; набор P2B.3 main12 в out/cuda_p2b3):
SHTORM_GUI_TEST_DEVICE=cuda cargo test -p pockettts-gui-rust --release --lib \
  job::tests::real_batch_cuda_pool -- --exact job::tests::real_batch_cuda_pool --ignored --nocapture --test-threads=1
# … так же real_batch_cuda_pool_cancel / real_batch_cuda_pool_overwrite /
#   real_batch_cuda_pool_mp3_opus / real_batch_cuda_bench (~11 мин)
# CUDA-бенчмарк P2A.1 (13 чанков, binding):
bash out/p2a1/bench_clean.sh auto 1 <tag>
```
Настройки real-тестов: ru-v2-slow, voice
`C:\PocketTTS-GUI\examples\Microsoft Brian Speed 1.wav`, ffmpeg
`C:\PocketTTS-GUI\ffmpeg\ffmpeg.exe`, seed 42, threads 4 (CPU 2w / CUDA 1w).

## CPU-MULTIPROCESS (2026-11-12, этап завершён)

Исследование многопроцессного CPU-пула перед G6.6 —
`docs/CPU_MULTIPROCESS_RESEARCH.md` (сырые данные `out/cpu_multiprocess/`).
Вывод: разделение одинакового числа Pocket между процессами НЕ даёт
преимущества — A: 2×1/T4 ≡ 1×2/T4 (1.00×; Fast INT8 — на 2.9% медленнее),
B: 2×2/T1 ≡ 4×1/T1 ≡ 1×4/T1 (0.99–1.00×); CPU util (~45–49% от 8 логических)
не растёт, RAM не экономится, латентность первого WAV одинакова. Паритет
WAV между всеми конфигурациями с равным T — побитовый (12/12). Рекомендация
G6.6: ОДИН процесс + постоянный пул Pocket (2×T4 баланс / 4×T1 максимум),
настройка процессов пользователю не нужна. Production-код не менялся
(только новые скрипты out/, диагностические прогоны diag_p2b3 без правок).

## CPU-RESEARCH-2 (2026-11-12, контрольная серия завершена)

Дополнение к исследованию CPU-пула — раздел 11
`docs/CPU_BATCH_WORKERS_RESEARCH.md`: корректный эталон — реальный GUI
CPU-batch W2T4 (не W1T4). Итог: постоянный CPU-пул W2T4 даёт против GUI
**1.26× (Slow FP32) … 1.44× (Fast INT8)** wall (−21…−30%), короткий пакет
4 файлов — 1.23×; W4T1 — 1.35× (Slow FP32) при 3.3 ГБ и латентности
первого файла ×2.9; **T=4 оставить** (W2T2 не быстрее, T=4 побитово
совместим). Паритет: seq W2T4 ≡ pool W2T4 SHA256 на всех 4 моделях.
Budget ~33 мин; production-код не менялся (только скрипты out/, без
коммита — артефакты). Внедрение пула — отдельным заданием; схема настроек
и адаптивное Auto — в §11 раздела «Итоговые рекомендации».

## CPU-RESEARCH (2026-11-12, этап завершён)

Исследование CPU batching/воркеров — `docs/CPU_BATCH_WORKERS_RESEARCH.md`
(полные таблицы, методика, рекомендации). Кратко: CPU-пакеты сегодня
последовательные (пул только для CUDA); постоянный CPU-пул W2T2 дал бы
−33% (FP32) / −37% (INT8) wall пакета, W4T1 — −38/−46% при 3.1 ГБ;
загрузка модели на CPU <2 с, поэтому выигрыш пула — параллелизм, не
переиспользование. Одиночный файл: дефолт GUI W2T4 оптимален
(сбалансированно), W4T1 +6..9% за +1.3 ГБ. WAV побитово зависит только от
T (не от W и не от seq/pool). Единственное изменение кода — диагностический
флаг `--precision` в `diag_p2b3` (коммит `0831648`); NAS-бэкап `350a39b`
создан до изменений. Внедрение CPU-пула — только по отдельному заданию.

## NEXT TASK (НЕ НАЧИНАТЬ без явного задания)

G6.5 завершён (переименование в PocketTTS-GUI-Rust; portable
`PocketTTS-GUI-Rust-Portable-2026-11-12-g65-final` собран и принят
headless — осталась визуальная проверка GUI пользователем и реальный
CUDA-прогон из комплекта). Возможные направления (только по явному
заданию):

1. **Финальная приёмка комплекта g65** — визуальная проверка заголовка
   окна `PocketTTS-GUI-Rust v1.0` из комплекта + реальный CUDA
   selftest/batch; после неё — запись раздела G6.5 в
   `docs/PORTABLE_BUILD.md`.
2. **Оптимизация покадрового пути ORT/CUDA** (по смыслу P2B.1 §13):
   убрать 222 CPU-EP узла/кадр и межEP-синхронизации main-графа
   (переэкспорт с shape-операциями на CUDA/статическими формами), затем
   сократить ~540 запусков ядер/кадр (фьюзинг, при возможности ORT CUDA
   Graph), flow/decoder I/O Binding. При 1 воркере 630 мс/чанк и util ≈ 42%
   — по-прежнему latency-bound.
3. **Слушательская оценка INT8** — автоматические метрики сопоставимы
   (docs/G6_3_INT8.md §5), но человеческое прослушивание пар
   `out/g63/wav/quality_*` не проводилось.
4. **Переименование рабочего каталога репозитория** — см. план ниже;
   выполняется отдельным заданием после закрытия всех сессий ZCode.

Не начинать: INT4 / FP16 / BF16 / TF32 / переэкспорт ONNX / статическое
квантование под CUDA-опы / денойз с реальной моделью / чистую Windows VM /
перевод CPU-пакетов на пул — без отдельного задания.

## План миграции каталога репозитория (G6.5, отложено)

Рабочий каталог `C:\PocketTTS-GUI-Rust\ShtormTTS-Windows` НЕ переименован
в этапе G6.5: приоритет — имя выпускаемого приложения; перенос корня
репозитория среди открытых сессий ZCode и с ~20 абсолютными путями в
скриптах/доках — риск без выигрыша для пользователя. Безопасный план:

1. Закрыть все сессии ZCode и скрипты, использующие абсолютный путь.
2. `Rename-Item C:\PocketTTS-GUI-Rust\ShtormTTS-Windows PocketTTS-GUI-Rust`
   (одиночный `Rename-Item` каталога; никакого объединения с внешним
   каталогом `C:\PocketTTS-GUI-Rust` — цель НЕ существует, коллизии нет;
   git-репозиторий переезд безразличен).
3. Обновить абсолютные пути: `tools/g611_cli_smoke.ps1`,
   `tools/g612_cli_smoke.ps1`, `tools/g611_headless_gpu.ps1`,
   `tools/g62_hybrid_smoke.ps1`, `tools/bench-cuda-multiprocess.ps1`,
   `AGENTS.md` (строка проекта), `HANDOFF.md`, исторические скрипты `out/`
   (по мере использования).
4. Прогнать `cargo build --release` + smoke-скрипты из нового пути;
   серия NAS-архивов может остаться `ShtormTTS-Windows-full-*` (историческое
   имя) либо переключиться на `PocketTTS-GUI-Rust-full-*` с новой записи.

## Подробные документы

- `docs/SAFETY_AUDIT.md` — инцидент и постоянные правила безопасности.
- `docs/G6_3_INT8.md` — INT8-модели v2 (исследование, CUDA EP-профиль,
  реализация, бенчмарки, качество, portable).
- `docs/G6_2_3_GUI_AUTOSAVE.md` — автосохранение настроек при закрытии
  (машина состояний, политики ошибок/повреждённого конфига) и запуск GUI
  без консоли (GUI-подсистема, сохранение headless-диагностики).
- `docs/GUI_PLAN.md` — план и фактическое состояние GUI.
- `docs/G3_BATCH.md` — пакетный режим, оценка переиспользования пула.
- `docs/G6_PERSISTENT_POOL.md` — постоянный пул CUDA-воркеров в пакете
  (архитектура, семантика отмены/ошибок, паритет, бенчмарки, G6.2).
- `docs/G6_1_1_FIXES.md` — исправления G6.1.1: порядок batch-событий
  (BatchStarted до preflight, BatchWorkersReady), CLI-диспетчеризация,
  таблица тестов, реальный смешанный сценарий skip/synth.
- `docs/PORTABLE_BUILD.md` — портативные комплекты (g52-final актуален;
  прежние комплекты не перезаписывать без задания).
- `docs/CUDA_PROFILE_P1.md`, `docs/CUDA_PROFILE_P2A.md`,
  `docs/CUDA_PROFILE_P2B1.md`, `docs/CUDA_PROFILE_P2B2.md`,
  `docs/CUDA_PROFILE_P2B3.md` — диагностика и оптимизация CUDA (методика,
  замеры, выводы; P2B.2 — постоянный пул против процессов; P2B.3 — гибрид
  2×2 против 1×4/4×1).
- `docs/BENCHMARKS.md`, `docs/FEATURE_PARITY.md`, `docs/ARCHITECTURE.md`,
  `docs/NEXT_STEPS.md`.
- История этапов (A1–A5, G1–G5, CUDA-P1/P2A/P2A.1/P2B.1/P2B.2) — `git log`
  и документы выше; сырые данные — `out/`.
