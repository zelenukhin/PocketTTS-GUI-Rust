# Валидация исследовательского harness (2026-11-14)

Вопрос: действительно ли harness (`out/chunking_android_vs_windows/harness/`)
воспроизводит производственные алгоритмы обеих платформ?

## Windows — эквивалентен (доказано на реальных прогонах)

- Harness вызывает **производственный крейт** `text-processing` через
  path-зависимость: `chunk_pipeline(text, 50)`, `to_model_stress_notation`,
  `chunk_pause_s(chunk, is_last, 0.9, 1.0)` — те же функции, что в
  `build_file_tasks` (`crates/app-core/src/pipeline.rs:703-734`). Параметры
  соответствуют CLI-прогонам (max_tokens 50 → лимит 200 Б; пауза абзаца 0.9;
  pause_scale 1.0 — видно в заголовке `A_run.log`: «чанков-лимит 50 | паузы
  ×1.00 | абзац 0.90 с»).
- `char_rules` не применялся — корректно: в каталоге ru-v2 нет `runtime.json`,
  CLI сам его не находит (run2 старой серии подключал Python-runtime.json
  вручную; на тексты чанков в журнале это не влияло — сверка ниже).
- **Сверка с тремя реальными прогонами синтеза** (полный CLI, HEAD `3a862fe`):
  журнал чанков каждого прогона против `windows_chunks.json`, 77/77 текстов
  **побуквенно идентичны** при соответствии `[N]лог = i N−1`:
  - `run2` (Slow FP32, Леванов, seed 42, char_rules on) — 77/77;
  - `run4` (Slow FP32, без char_rules) — 77/77;
  - `A_windows_full_log.txt` (fast FP32, A/B-тест) — 77/77.
- Лимиты кадров anti-repeat чанков совпадают с журналом run2 до кадра:
  JSON i=16/71/73 → 98/87/108 кадров = 7.84/6.96/8.64 с (README run2:
  «98 кадров = 7.8 с», «87 = 7.0 с», «108 = 8.6 с»).
- `prepared_text` harness вычислен `android_pocket::prepare` — дословной
  копией `teratts-android pocket.rs:398-418`; она построчно совпадает с
  производственной `Pocket::prepare_text`/`Pocket::prepare`
  (`crates/shtorm-engine/src/pocket.rs:928-955`): срез кавычек `" \` “ ” « » „`,
  схлопывание пробелов, заглавная первая, точка на «голом» конце, 8 пробелов
  при <5 словах, eos_extra 5/3. Поле `tokens` — BPE той же моделью
  (tokenizer.model ru-v2-fast, одна у платформ, см. model_ab-отчёт).
- Журнал чанков пишет 1-based номера: `pipeline.rs:564` — `writeln!(w,
  "[{}] {}", c.index + 1, c.text)`. Все расхождения нумерации в отчётах
  сводятся к этому (см. verification_report.md, раздел C).

## Android — эквивалентен в пределах заявленных допущений

- Дословность копий (diff, 2026-11-14):
  - `src/android_tera.rs` == `teratts-android@ec0537f rust/src/tera.rs` целиком;
  - блок `helper.rs:371-528` (chunk_text, split_sentences, константы) — идентичен;
  - `pocket.rs` (константа 27, speech_limit_frames, prepare) — идентичен;
  - `vendor/*.orig` == текущие файлы репозитория (HEAD `ec0537f`, ветка teratts).
- Юнит-тесты tera.rs в harness: **18 passed / 0 failed** (перепроверено 2026-11-14).
- `android_call.rs` — порт `TextToSpeech::call` Pocket-ветки (helper.rs:826-952):
  та же структура (split_asides → pause_split → chunk_text(фраза, 150) с
  паузой фразы на последней части), тот же план пауз (стык ≥0.02, aside ≥0.25,
  хвост вызова: paragraph → max(знак, 0.9), utterance_end → ×scale за вычетом
  латентности). Отличие: ONNX-инференс заменён фиксацией текста
  `pre_normalize → prepare_pocket → Pocket::prepare` — это ровно текстовый путь
  `_infer` (helper.rs:712-722). Латентность EMA принята 0 — консервативно
  (пауза не сокращается).
- Kotlin-порт (`android_kotlin.rs`) сверен с оригиналами:
  - `TextNormalizer.splitIntoSentences` (TextNormalizer.kt:438-556) — построчный
    перенос: защита аббревиатур плейсхолдерами, разрез по
    `(?<=[.!?]['"”’]?)\s+(?=['"“‘]?[\p{L}\d])|(?<=;)\s+`, commaSplit >300 c
    удалением конечных `,`/`;`, volatile-пробел `([!?,;])(['"”’]?)\s*$ → " $1$2"`
    (дефолты PunctuationPrefs: tight*=false), склейка ≤300. Lookbehind переменной
    длины разложен на две альтернативы фиксированной длины — множество матчей
    идентично. Длина в Kotlin (UTF-16) vs Rust (chars) — для кириллицы BMP
    совпадает (задокументировано).
  - `SpokenProgress.splitSentences/sentenceStarts/endsSentence` (KT:53-99) —
    перенесены; char-индексы == UTF-16 для BMP.
  - `paragraphUnits/fastStart` (SupertonicTextToSpeechService.kt:240-278),
    `quickStartSplit` (PlaybackService.kt:241-250) — построчные порты,
    включая особый случай «одно предложение = не абзац».
- **Поведенческая валидация**: строгая последовательная словная проекция всех
  чанков обеих сторон на исходник — 808/808 слов без пропусков, вставок и
  перестановок (tts и player; см. gen_artifacts.py, assertions). Прежняя
  пословная проверка analyze.py (841/841 по словам с пунктуацией) согласуется.

## Остающиеся ограничения (не влияют на выводы о границах чанков)

1. Kotlin-уровень исполнён как порт, не JVM: расхождение возможно только в
   regex-деталях; на этом тексте пословная целостность и границы сходятся.
2. Homograph-словарь (`homo.resolve` в `_infer`) не моделируется — меняет
   только расстановку ударений внутри слов, не границы и не пунктуацию.
3. `utterance_end_pause` сокращается на runtime-латентность Android (EMA) —
   в harness латентность 0 (пауза НЕ сокращена, консервативно).
4. Роли плеера (VoicePlan) не моделировались — меняют голос, не границы.
5. Проверки «микрочанков» вида «А я» в реальном приложении не выполнялись
   (нужен Android-стенд); поведение следует из дословного кода.
