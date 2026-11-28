# WINDOWS_INTEGRATION.md — Архитектура режима «TeraTTS Android» в
# PocketTTS-GUI-Rust

База: HEAD `3a862fe` (master). Все пути и имена функций — фактические.
Принцип: **одна точка ветвления, ноль изменений в воркерах/движке/IPC**.

## 1. Компоненты и файлы

| Компонент | Файл | Изменение |
|---|---|---|
| Перечисление режима | `crates/text-processing/src/lib.rs` | `pub enum ChunkingMode {Standard, TeraTtsAndroid}` (+ serde: `"standard"`/явный `rename = "teratts_android"`) — либо в новом модуле android_chunking и реэкспорт |
| Android-чанкер | `crates/text-processing/src/android_chunking.rs` | НОВЫЙ модуль: порты функций (§2) + `android_chunk_pipeline` |
| План файла | `crates/app-core/src/pipeline.rs::build_file_tasks` (:703-734) | ветвление по `opts.chunking` |
| Опции | `crates/app-core/src/pipeline.rs::PipelineOptions` (:19-50) | `+ chunking: ChunkingMode`, `+ max_chunk_chars: u32` |
| GUI-настройки | `crates/gui/src/settings.rs::GuiSettings` (:122) | `+ chunking_mode: ChunkingMode` (default Standard), `+ max_chunk_chars: u32` (default 150) |
| GUI-форма | `crates/gui/src/app.rs` (блок «Параметры генерации», ползунок «Макс. токенов» :1091-1093) | переключатель + условный ползунок |
| GUI→Pipeline | `crates/gui/src/job.rs::pipeline_options` (:298) | прокинуть 2 поля |
| CLI | `crates/app-core/src/bin/synthesize.rs` (Args :23, max_tokens :73) | `+ --chunking standard\|android`, `+ --max-chunk-chars N` |
| Воркеры/пул/IPC | `pool.rs`, `worker.rs`, `persistent.rs`, `gui/chunkpipe.rs`, `gui/hybrid.rs` | БЕЗ ИЗМЕНЕНИЙ (Task уже несёт всё) |
| Тесты | `tests/golden/` + юнит-тесты модуля | НОВЫЕ golden (не трогая существующие) |

## 2. Состав модуля `android_chunking.rs`

Портируются из проверенного harness (дословные копии `ec0537f`; harness:
`android_tera.rs` = tera.rs, `android_helper.rs` = блок helper.rs:371-528,
`android_pocket.rs` = pocket.rs-фрагменты, `android_kotlin.rs` = порты KT):

**Из tera.rs (Pocket-релевантное подмножество):** `pause_split`,
`trailing_pause`, `abbrev_before`, `ABBREV`, `split_asides`,
`ASIDE_MIN_LETTERS`, `PAUSE_*`, `ASIDE_PAUSE_S`, `PARAGRAPH_MARK`,
`paragraph_pause`-значение (передаётся параметром, без глобального static),
`is_scene_break`, `PAUSE_SCENE`, `pre_normalize`, `pin_fixed_stress`,
`FIXED_STRESS`, `is_pinned`, `acute_to_plus`, `clean_plus`, `dashes_to_pauses`
(+DASH_SPACED/DASH_LEADING/COMMA_RUN/STOP_COMMA/WS), `add_punct_spaces`,
`add_number_spaces`, `latin_caps_to_russian` (+LETTER_NAMES, WORD_ACRONYMS,
NOT_ROMAN, roman_value, spell_acronym, LATIN_WORD, cyrillic_neighbour),
`spell_signs`, `spell_leftover_digits` (+DIGIT_RUN, spell_run, spell_ru,
ru_triad, ru_plural, RU_*), `prepare_pocket`, `plus_to_acute`, `RU_VOWELS`,
`is_cyr`, `CYR`.

НЕ переносятся (Tera-движок/рантайм): `prepare`, `wrap_tags`, `skip_unknown`,
`is_known`, `token_ids`, `strip_stress`, `comma_quotes`, `cap_short_reply`,
`latent_len`, `speech_end`, `fade_out`, `trim_edges`, noise/latency-static.

**Из helper.rs:** `chunk_text`, `split_sentences`, `ABBREVIATIONS`
(англ., helper-версия), `MAX_CHUNK_LENGTH` (не используется — max_len
параметр).

**Из pocket.rs:** только `POCKET_MAX_CHUNK_CHARS = 150` как DEFAULT (сам
`prepare` НЕ нужен — его выполняет движок `shtorm-engine::Pocket::prepare_text`,
побайтово идентичный).

**Kotlin-порты (из android_kotlin.rs, fancy-regex):**
`split_into_sentences` (лимит — параметр, константа 300), java_split,
protect/restore_abbreviations, SENTENCE_SPLIT (разложенный lookbehind),
COMMA_SPLIT, volatile-punct regex; `paragraph_units` — НОВЫЙ вариант без
fastStart (порт KT:240-265 минус :250-257, как в `gen_cases.rs::
paragraph_units_nofs`); `SCENE_BREAK`, `is_scene_break` (KT-вариант =
tera-вариант, достаточно одного).

**Нормализационные чистки (K3):** footnote-паттерны + invisibleChars +
oddHyphen (regex-порт KT:315-329).

План пауз вызова — логика `android_call.rs::call_pocket` (helper.rs:826-952
Pocket-ветка), параметризованная `paragraph_pause_s`/`pause_scale`/`silence=0.02`.

Зависимости: `regex` (новая прямая для крейта; уже в дереве через
fancy-regex), `fancy-regex` (есть), `unicode-normalization` (есть),
`serde` (есть). Новых тяжёлых зависимостей нет; JNI/ONNX-зависимостей нет.

## 3. Точка ветвления и контракт плана

```rust
// pipeline.rs
pub fn build_file_tasks(raw_text: &str, opts: &PipelineOptions)
    -> Result<(Vec<String>, Vec<Task>)>
{
    match opts.chunking {
        ChunkingMode::Standard => { /* СУЩЕСТВУЮЩИЙ код без изменений */ }
        ChunkingMode::TeraTtsAndroid => {
            let opts_a = AndroidChunkOptions {
                max_chunk_chars: opts.max_chunk_chars as usize,
                paragraph_pause_s: opts.paragraph_pause_s,
                pause_scale: opts.pause_scale,
                call_chunk_limit: 300,
            };
            let plan = text_processing::android_chunk_pipeline(raw_text, &opts_a);
            anyhow::ensure!(!plan.is_empty(), "текст пуст — нечего синтезировать");
            // ... см. §4 (маппинг в Task)
        }
    }
}
```

`Task {index, model_text, pause_s}` НЕ меняется:

- `model_text` = `chunk.model_text` (prepare_pocket-вывод, U+0301). Чанки с
  `model_text = None` (нет кириллицы) в план НЕ попадают (движок Windows
  упал бы на пустом тексте; Android их пропускает) — фиксируются строкой в
  `plan.notes` (см. §5).
- `pause_s` = `chunk.pause_s` (Some могут быть 0.0 — хвост вызова без знака;
  sink пишет 0 сэмплов, пол не наводится).
- `index` — сквозной 0-based индекс ПО ПЛАНУ (после исключения отброшенных):
  seed = base_seed + index (существующая политика; перенумерация из-за
  отброшенных чанков допустима — см. §7).
- `texts` (журнал) = chunk.text («+»-нотация) — формат журнала не меняется.

**Контракт выравнивания (SPEC_CORRECTIONS 0.4).** `build_file_tasks`
возвращает `FilePlan { texts, tasks, notes }`, где `texts[i]` соответствует
`tasks[i]` ПОКА ЧАНКАМИ (1:1, плотная нумерация реально синтезируемых
задач): отброшенные чанки НЕ остаются в `texts` (иначе `texts[i]`
относился бы к одному чанку, а `tasks[i]` — к другому; потребителей
`texts`/`tasks`/индексов несколько — журнал чанков `synthesize_stream_impl`
строит строки по `enumerate(texts)` с таймингами по `task.index`, chunkpipe
берёт `tasks`). Пропущенные чанки и сцены фиксируются в `notes: Vec<String>`
(строки вида `[i] (пропущено: нет кириллицы) <text>`), которые попадают в
журнал чанков отдельными строками-заметками после шапки (нумерацию чанков
не сдвигают) и в журнал выполнения GUI. Порядок склейки и публикации не
меняется; `Task` и IPC-протокол не меняются.

char_rules: в Android-режиме НЕ применяются (фронтэнд чанка — собственный
Android; в моделях ru-v2 runtime.json отсутствует; фиксируется в журнале,
если правила были заданы).

## 4. Сцены-разделители (интеграция паузы)

Юнит-сцена (`⁂`) не производит чанков. Пауза `1.3 × pause_scale` вливается в
`pause_s` ПРЕДЫДУЩЕГО чанка плана (арифметика сборки «речь + пауза после»
эквивалентна Android: пауза абзаца/знака чанка, затем 1.3 с тишины):

```
pause_prev = match pause_prev { None => None, Some(p) => Some(p + 1.3*scale) }
```

- Сцена в начале файла (нет предыдущего чанка): пауза не вставляется
  (ведущей тишины конвейер не поддерживает); в журнал пишется строка-заметка.
- Сцены подряд: суммируются (2 сцены = 2.6 с — как в Android: два вызова
  по 1.3 с).
- Последний юнит файла — сцена: пауза после последнего чанка не вставляется
  в Windows и в Android-эталоне файла не существует (файл кончается) —
  отбрасывается (эквивалентно None).

## 5. Отброшенные чанки и пустые планы

- `prepare_pocket → None`: чанк исключается и из `tasks`, и из `texts`
  (выравнивание 1:1, см. §3); строка-заметка уходит в `plan.notes`.
- **Пауза отброшенного чанка не теряется и не дублируется** (паритет
  арифметики Android: тишина у Android эмитится ДО следующего чанка, поэтому
  отброшенная фраза оставляет свою паузу): пауза отброшенного чанка
  ПРИБАВЛЯЕТСЯ к `pause_s` предыдущего сохранённого чанка плана; если
  отброшенных подряд несколько — прибавляются все. Отброшенный чанк в самом
  начале файла (нет предыдущего): пауза не вставляется (ведущей тишины
  конвейер не поддерживает — та же политика, что у сцены в начале файла),
  фиксируется заметкой. Отброшенный чанк в конце файла: пауза и так None —
  эквивалентно.
- Все чанки отброшены / текст пуст / только сцены: `Err("текст пуст — нечего
  синтезировать")` — та же семантика ошибки, что в Standard.
- `max_chunk_chars = 0` — явная ошибка плана («max_chunk_chars должен быть
  ≥ 1»), одинаково в GUI и CLI (SPEC_CORRECTIONS 0.6).

## 6. Пути синтеза — почему ничего больше не меняется

Все производственные пути строят план через `build_file_tasks`:

| Путь | Использование |
|---|---|
| CLI `synthesize` | `synthesize_stream` → `build_file_tasks` |
| GUI одиночный TXT | `execute_job` → `synthesize_stream_pooled` → `build_file_tasks` |
| GUI пакет (пул G6.7) | `execute_batch_chunk_pool` → `synthesize_stream_pooled` |
| GUI пакет (мультипроцесс chunkpipe) | диспетчер строит `build_file_tasks`, чанки раздаёт `Cmd::AssignChunk` c `Task` |
| persistent workers | те же Task-объекты |

Воркер получает `Task.model_text` → `Pocket::say_chunk` (prepare_text, BPE,
лимиты кадров, anti-repeat, seed) — режим чанкования воркеру не виден.
IPC-протокол (`Cmd::Init` несёт GuiSettings; новые поля доехали бы и так, но
они нужны только диспетчеру) не меняется; версия протокола не меняется.
Порядок сборки, отмена, фазы G5.1, публикация — не затрагиваются.

## 7. Детерминизм и seed

- Внутри режима: seed = base + индекс чанка (как Standard); при фиксированной
  конфигурации (модель/голос/seed/топология/устройство/настройки) вывод
  воспроизводим побитово, в т.ч. CPU/CUDA 1w≡2w при равном T — гарантия
  проекта, не зависит от чанкера.
- Число и порядок чанков в Android-режиме отличаются от Standard → шум
  конкретного чанка отличается — ЭТО ОЖИДАЕМО (разные входы); побитовое
  равенство WAV между режимами НЕ требуется и НЕ достигается.
- Отброшенные чанки (None) не занимают индексов задач: seed-последовательность
  плотная. Отдельно задокументировать: один и тот же чанк в Standard и
  Android-режимах может получить разные seed (разный index) — детерминизм
  «внутри режима» сохраняется.
- **Границы побитовых утверждений (SPEC_CORRECTIONS 0.2):** обязательны —
  одинаковый план чанков во всех топологиях, одинаковая передача seed,
  одинаковая логика EOS/anti-repeat и воспроизводимость внутри фиксированной
  конфигурации; паритет 1w≡2w при равном T на одном устройстве — как
  гарантировано проектом. Побитовое сравнение МЕЖДУ разными топологиями
  (особенно мультипроцессными CUDA) — дополнительная проверка, не критерий
  приёмки: по данным прежних экспериментов возможны единичные расхождения
  сэмплов/пограничных EOS-кадров; расхождение — повод исследовать и
  задокументировать, не блокер.

## 8. Anti-repeat / лимиты кадров

Не меняются: `say_chunk` считает `speech_limit_frames` и `max_frames` по
фактическому `prepared` каждого чанка; двухпопытная схема и флаг
`opts.anti_repeat` — как в Standard. Тесты: TEST_PLAN.md §6 (событие
anti-repeat в Android-режиме обрабатывается штатно: повторный синтез чанка
на том же seed).

## 9. Диагностика

- Журнал чанков (`write_chunk_log`): тексты чанков обеих режимов в одном
  формате; для Android-режима допускаются строки-заметки (пропущенные чанки,
  сцены) — парсер журнала не пострадает (это отдельные строки с пояснением).
- Диагностическое поле `boundary_kind` остаётся в структуре модуля; в
  производственный Task не входит (не нужна конвейеру). Доступно в тестах
  и, при необходимости, в diag-бинарях.

## 10. Что НЕ меняется (контрольный список)

ONNX-графы и точности, temperature, flow steps, EOS (порог/хвосты),
anti-repeat, голосовой референс, денойзер, brightness, CUDA/CPU, P/W/C/T,
алгоритм записи WAV (StreamingWav/FfmpegSink, .partial, публикация G5.1),
seed-политика, существующий Standard-конвейер (chunk_pipeline, terminate,
soft_break, chunk_pause_s), все существующие golden-тесты, IPC/протокол
воркеров, portable-структура (новых файлов моделей нет).

## 11. Альтернативы, отвергнутые

- Отдельная реализация плана в каждом воркере/пути — дублирование, рассинхрон
  CLI/GUI; отвергнуто (единый build_file_tasks).
- Pause-only `TaskKind` для сцен — требует изменений pool/collector; отвергнуто
  в пользу вливания в pause_s предыдущего чанка (§4).
- Вынос `max_chunk_chars` в Kotlin-лимит (300) — меняет группировку фраз;
  отвергнуто (SPEC.md §7).
- Расширение `Chunk` (Standard) полями Android-режима — смешение семантик;
  отвергнуто (отдельная структура AndroidChunk + конвертация в Task).
