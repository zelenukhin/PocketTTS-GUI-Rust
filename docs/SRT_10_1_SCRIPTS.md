# SRT.10.1 — приёмочные и диагностические скрипты в Git

Этап SRT.10.1 (2026-11-29): сохранение в Git приёмочных/диагностических
скриптов SRT.10 и нормативного комплекта спецификации G7, которые раньше
существовали только как untracked-файлы `out/`. Устранены машинозависимые
пути. **Скрипты в рамках SRT.10.1 НЕ запускались** (прямое указание
пользователя): работоспособность изменённых версий не подтверждалась
повторным прогоном; результаты приёмки SRT.10 (HANDOFF.md, раздел SRT.10)
относятся к исходным версиям скриптов.

## Скрипты приёмки SRT.10 (`out/`)

| Файл | Назначение | Параметры | Правка SRT.10.1 |
|---|---|---|---|
| `srt10_exe_diagnostics.ps1` | Часть A: read-only диагностика комплекта — `--help`/`--portable-check` всех 4 EXE (CWD=`C:\`, проектные env сняты, проверка что пути резолвятся внутрь комплекта) | `-Kit <каталог комплекта>` (обязателен) | Убран машинозависимый дефолт `-Kit`; без параметра — usage, exit 2 |
| `srt10_sandbox_acceptance.ps1` | Часть B: независимая копия комплекта (robocopy, без hardlink) в %TEMP% → selftest CPU/CUDA, batch/cancel, GUI-смоук ×4, изоляция конфигов, SRT-EXE selftest | `-Kit <каталог комплекта>` (обязателен) | Убран машинозависимый дефолт `-Kit` (usage, exit 2;-kit не найден — exit 1) |
| `srt10_sandbox_acceptance_b2.ps1` | Часть B2: продолжение на песочнице части B — batch (корректный критерий ≥2 FILE), cancel, GUI-смоук ×4, изоляция, no-DLL TXT-тест | `-Sandbox <путь из части B>` | Без изменений (переносим изначально) |
| `srt10_acceptance_full.ps1` | Полная батарея на ГОТОВОЙ песочнице вне %TEMP% (см. SRT.10): guard полноты payload, selftest CPU wav/mp3/opus + cpu-EXE + CUDA wav/opus, batch/cancel, GUI-смоук ×4, изоляция конфигов, SRT-EXE selftest, TXT без SoundTouchDLL, финальный guard целости | `-Sandbox <каталог>` (обязателен) | Без изменений |
| `srt10_srt_gui_acceptance.ps1` | РЕАЛЬНАЯ приёмка SRT через GUI комплекта (UIA/AccessKit): конфиг srt.json, клик «Запустить синтез», ожидание публикации, проверка журнала таймингов (темпо ×2.0 капа, честное опоздание, «Озвучено реплик: 5 из 6»), формат/длительность через комплектный ffmpeg, для CUDA — факт в nvidia-smi | `-Sandbox` (обязателен), `-Device cpu\|cuda`, `-Format wav\|mp3\|opus`, `-Mode single\|batch`, `-TimeoutSec`, `-WorkRoot` | Без изменений |
| `srt10_uia_probe.ps1` | UIA-зонд: запуск SRT-EXE с приёмочным конфигом и дамп всех automation-элементов (диагностика «почему кнопка недоступна») | `-Sandbox` (обязателен), `-SrtFile`, `-WaitSec` | Без изменений |
| `srt10_make_zip.py` | Создание ZIP портативного комплекта (ZIP_DEFLATED, уровень 6, детерминированный порядок обхода) | `python srt10_make_zip.py <каталог комплекта> <zip>` | Убраны жёсткие пути → аргументы командной строки (usage, exit 2) |
| `srt10_verify_zip.py` | Верификация ZIP: CRC всех записей (testzip), состав == каталогу комплекта, распаковка в отдельный каталог, SHA256 критичных файлов kit==extracted, итоговый SHA256/размер ZIP | `python srt10_verify_zip.py <комплект> <zip> <каталог распаковки>` | Убраны жёсткие пути (комплект/zip/каталог распаковки) → аргументы |

Порядок части B → B2: часть B печатает `SANDBOX_LEFT: <путь>`, его передают
в `-Sandbox` части B2.

## Нормативные материалы G7

| Файл/каталог | Что это | Ссылки из Git |
|---|---|---|
| `out/teratts_android_chunking_spec/` (10 .md + golden/3 .json) | Комплект спецификации режима чанкования «TeraTTS Android» (G7): SPEC.md и раскрытия + golden-эталоны (android_reference 99 чанков, cases, windows_reference) | `crates/text-processing/src/android_chunking.rs:15` («Нормативные документы»), `docs/G7_SPEC_CORRECTIONS.md:8,202,207` |
| `out/chunking_android_vs_windows/verification/harness_validation.md` | Отчёт валидации исследовательского harness: эквивалентность harness и производственных алгоритмов обеих платформ (77/77 побуквенно и др.) | `crates/text-processing/src/android_chunking.rs:8` («эквивалентность доказана verification/harness_validation.md») |

Правка SRT.10.1 в комплекте: `SPEC.md` §«Исходные данные» — персональный путь
эталонного TXT заменён на `<user>\Documents\…` (конвенция `6d10c10`;
SHA256/размер/структура — без изменений, это машинозависимый идентификатор
исходника).

## Исправление `out/srt9_memory_probe.ps1` (уже был в Git)

Устранены оба машинозависимых пути, алгоритм измерения не менялся:

- путь репозитория `C:\PocketTTS-GUI-Rust\ShtormTTS-Windows` →
  вычисляется от расположения скрипта: `(Join-Path $PSScriptRoot "..")`
  (скрипт лежит в `out/`, корень — на уровень выше);
- путь ONNX-моделей `C:\Users\<user>\Downloads\pocket_tts_android\build\onnx` →
  параметр `-OnnxBase` или существующая переменная окружения
  `SRT_TEST_ONNX_BASE`; без них — явная ошибка, exit 2 (молчаливого
  fallback нет, по философии проекта);
- остальное без изменений: сэмплирование private bytes процессов
  `target\*` раз в 300 мс, критерий PASS `3 passed; 0 failed`.

## Зависимости и окружение

- Windows PowerShell 5.1 (все .ps1 пишут ASCII-вывод; `srt10_srt_gui_acceptance.ps1`
  и `srt10_uia_probe.ps1` содержат кириллицу и сохранены в UTF-8 с BOM).
- `robocopy` (независимая копия комплекта), `nvidia-smi` (CUDA-факт в
  `srt10_srt_gui_acceptance.ps1`), `UIAutomationClient` (UIA-скрипты,
  требуют интерактивного десктопа — headless-сессии не подходят).
- Python 3 (standard library only) для `srt10_make_zip.py`/`srt10_verify_zip.py`.
- Сам портативный комплект (4 EXE + модели + ffmpeg + ORT + SoundTouchDLL)
  — собирается `tools/build-portable.ps1`, в Git не входит.

## Известные ограничения

- Скрипты частей A/B ждут каталог комплекта с датой SRT.10 в имени — имя
  задаётся параметром, но структурные ожидания (4 EXE, `models\ru-v2-*`,
  `voice\reference.wav`, `ffmpeg\ffmpeg.exe`, `onnxruntime\cpu|cuda\…`,
  `SoundTouchDLL.dll`) соответствуют комплектам SRT.10+.
- `srt10_acceptance_full.ps1` создаёт no-DLL-копию в `C:\SRT10_nodll_<guid>`,
  `srt10_srt_gui_acceptance.ps1` — рабочие каталоги в `-WorkRoot`
  (дефолт `C:\SRT10_gui_work`): сознательно ВНЕ %TEMP% (внешняя очистка
  %TEMP% снесла payload копий среди сессии SRT.10 — см. HANDOFF SRT.10).
- Ожидания журнала таймингов в `srt10_srt_gui_acceptance.ps1`
  («Озвучено реплик: 5 из 6», капа ×2.0, сжатие реплики [3], честное
  опоздание [5], допуск длительности ±2 с) привязаны к встроенному
  тестовому SRT-материалу — при изменении параметров синтеза их не
  трогать без пересмотра (критерии PASS/FAIL этапа).
- Каталог `out/` в целом остаётся областью диагностических артефактов:
  сохранённые скрипты — адресно добавленные исключения, .gitignore
  не менялся.
