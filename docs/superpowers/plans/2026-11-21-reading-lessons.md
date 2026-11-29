# Reading Lessons Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Home "Reading" row opens a list of reading lessons (N5 → N1, all open). A lesson is one short
passage with furigana; romaji and English show only when a sentence is tapped; then 3–4 comprehension questions;
progress saved and synced like Grammar. 20 N5 passages ship with this plan.

**Architecture:** Content in `assets/data/reading_n<level>.json`. Pure Dart in `lib/features/reading/reading_data.dart`
(parse, lessons, option shuffling, validation), two screens (list, lesson). Reuses Grammar's `rubiesOf`, `kanaOf`,
`Furigana`, `inlineReadings` and `VocabProgress(kind: 'reading')` without changing them.

**Tech Stack:** Flutter; existing `flutter_secure_storage`, `http`, `uuid`, `flutter_tts`.

**Spec:** `docs/superpowers/specs/2026-11-21-reading-lessons-design.md`

## Global Constraints

- **Kanji with hiragana:** every kanji (U+4E00–U+9FFF, U+3400–U+4DBF, 々) in `title` and `ja` sits inside
  `{kanji|kana}`. Questions and options are English.
- **Hidden help:** a sentence's romaji and English are not in the widget tree until that sentence is tapped; tapping
  again hides them. Revealing never changes the score.
- **Copy:** English. Types shown as `Story`, `Sign`, `Message`, `Schedule` (from `story|sign|message|schedule`).
- **Lessons:** one passage per lesson, levels 5 → 1, file order; id `reading-n<level>-l<n>` (n 1-based). All open;
  the first not done is *continue*.
- **Quiz:** questions in file order; each question's 4 options shuffled. Score = correct / questions. Leaving the
  result page by X or back still saves the score; closing earlier pops null.
- **Progress:** `VocabProgress(kind: 'reading', api:, userId:)` (key `reading_progress`, pulls `reading-` ids).
- **Separation:** no change under `lib/features/learn/`, `lib/features/kanji/`, `lib/features/vocab/`,
  `lib/features/grammar/`. `home_screen.dart` only gains the Reading branch, its state, and its total.
- **Missing level file** is skipped; a file that fails to parse shows `Couldn't load reading.`

## Review Focus

- **Help stays hidden:** no romaji/English text of an untapped sentence is findable, on the reading step or while
  answering questions.
- **Long passage on a 320 px screen while answering:** question, options and passage scroll together with no
  overflow.
- **Reading, Grammar and Vocabulary progress stay apart** (one shared static write queue, three storage keys).
- **The `from` sentence is marked only after answering**, and the mark moves with each question.
- **Content breaking the rules** (bare kanji in a title, `from` out of range, duplicate options, wrong type) fails
  `test/reading_content_test.dart`.

---

### Task 1: Reading data and validation

**Files:**
- Create: `lib/features/reading/reading_data.dart`
- Test: `test/reading_data_test.dart`

**Interfaces:**
- Consumes: `rubiesOf`, `Ruby` from `grammar/grammar_data.dart`.
- Produces:
  - `const readingTypes = {'story': 'Story', 'sign': 'Sign', 'message': 'Message', 'schedule': 'Schedule'}`.
  - `class ReadingSentence { ja, romaji, en }`.
  - `class ReadingQuestion { q, List<String> options, int answer, int from }`.
  - `class ReadingPassage { id, level, type, title, List<ReadingSentence> sentences, List<ReadingQuestion> questions }`
    with `static List<ReadingPassage> parse(String json, int level)` and `static Future<List<ReadingPassage>> loadAll()`
    (levels 5 → 1, missing file skipped, parse error rethrown; same as `GrammarPoint.loadAll`).
  - `class ReadingLesson { id, level, number, passage }`; `List<ReadingLesson> buildReadingLessons(List<ReadingPassage>)`.
  - `List<ReadingQuestion> shuffleOptions(List<ReadingQuestion> qs, Random random)`: same order, each one's options
    shuffled and `answer` remapped.
  - `List<String> readingProblems(List<ReadingPassage>)`: one line per broken rule.

- [ ] **Step 1: Write the failing tests** (inline JSON fixtures):
  - `'passages become one lesson each, N5 first'`: 2 N5 + 1 N4 → ids `reading-n5-l1, reading-n5-l2, reading-n4-l1`,
    numbers `[1, 2, 1]`.
  - `'options are shuffled but the answer follows'`: for 20 seeds, `options[answer]` is the authored right option,
    the option set is unchanged, and `from` is unchanged.
  - `'content problems are reported'`: valid fixture → `[]`; each flagged: bare kanji in `title`, bare kanji in a
    sentence, broken markup `{まえ}`, type `poem`, 1 sentence, 9 sentences, 2 questions, 5 questions, 3 options,
    duplicate options, `answer` 4, `from` = sentence count, duplicate id.
- [ ] **Step 2: Run** `flutter test test/reading_data_test.dart` — Expected: FAIL (file not found).
- [ ] **Step 3: Implement.** Bare kanji = a `Ruby` with `reading == null` whose text matches the kanji range;
  broken markup = such a ruby containing `{`, `}` or `|`.
- [ ] **Step 4: Run** `flutter test test/reading_data_test.dart` — Expected: PASS.

### Task 2: Reading lesson screen

**Files:**
- Create: `lib/features/reading/reading_lesson_screen.dart`
- Test: `test/reading_lesson_test.dart`

**Interfaces:**
- Consumes: Task 1; `Furigana`, `inlineReadings` (`grammar/furigana.dart`); `kanaOf`; `speakJapanese`
  (`vocab/vocab_lesson_screen.dart`); `levelColor` (`learn/learn_screen.dart`).
- Produces: `ReadingLessonScreen({required ReadingLesson lesson, Future<void> Function(String) speak = speakJapanese,
  math.Random? random})`, popping `double` score or null.
  - Step 0: type label, title (`Furigana`, not chunked), one tile per sentence keyed `sentence-$i` (tap toggles
    romaji + English under it) with a `Play audio` button speaking `kanaOf(ja)`; button `Start questions`.
  - Steps 1..n: question text, options keyed `option-$i` (right one gets key `answer-correct` once answered, wrong
    pick `answer-wrong`), then the passage tiles below; once answered the `from` tile is wrapped in key `evidence`.
    Button `Next` / `See result` (enabled once answered).
  - Result: `Lesson complete`, `$correct/$total`, button `Done`. Tooltip `Close lesson`.

- [ ] **Step 1: Write the failing tests** (fixture: 3 sentences with kanji, 3 questions):
  - `'romaji and English stay hidden until a sentence is tapped'`: romaji/en of sentence 0 not found; tap
    `sentence-0` → both found, sentence 1's still not; tap again → hidden.
  - `'kanji show their hiragana and audio speaks kana'`: `find.text('毎朝')`, `find.text('まいあさ')`; tap first
    `Play audio` → recorded kana.
  - `'questions keep the passage and mark the answer sentence after answering'`: after `Start questions`,
    `sentence-0` found, `evidence` not found; pick `option-0` → `evidence` found and contains `sentence-<from>`.
  - `'all right gives n/n and pops 1.0'`.
  - `'X on the result page and system back pop the score; closing earlier pops null'`.
  - `'audio that fails never blocks the lesson'`.
  - `'long passage on a 320 px screen has no overflow'`: 8 long sentences, view 320×640 logical, all revealed, on
    reading step and on a question; `tester.takeException()` null.
- [ ] **Step 2: Run** `flutter test test/reading_lesson_test.dart` — Expected: FAIL.
- [ ] **Step 3: Implement** following `grammar_lesson_screen.dart` (PopScope, progress bar, tiles, result).
- [ ] **Step 4: Run** `flutter test` — Expected: all pass.

### Task 3: N5 reading content

**Files:**
- Create: `assets/data/reading_n5.json`
- Test: `test/reading_content_test.dart`

- [ ] **Step 1: Write the failing test** `'every bundled reading file follows the content rules'`: `loadAll()` not
  empty; `readingProblems(all)` empty; N5 has ≥ 20 passages; each of the 4 types appears ≥ 3 times in N5.
- [ ] **Step 2: Run** `flutter test test/reading_content_test.dart` — Expected: FAIL (no N5 file).
- [ ] **Step 3: Write 20 N5 passages**, types rotating (story, sign, message, schedule, …), 3–6 sentences, N5
  vocabulary and N5 grammar only, spaces between phrases, Hepburn romaji (は wa, を o, へ e), 3–4 questions each
  whose answer needs the text (not general knowledge), distractors that appear plausible from the text (other
  times, places, people in the same passage).
- [ ] **Step 4: Run** `flutter test test/reading_content_test.dart` — Expected: PASS.

### Task 4: Reading page and Home wiring

**Files:**
- Create: `lib/features/reading/reading_screen.dart`
- Modify: `lib/features/home/home_screen.dart` (Reading branch, `_readingProgress`, `_readingDone`, `_loadReading`,
  `_openReading`, `_skills` Reading `done: 0, total: 20`)
- Test: `test/reading_screen_test.dart`, `test/widget_test.dart`

**Interfaces:**
- Produces: `int readPassages(List<ReadingLesson>, Map<String, LessonResult>, {int? level})` (count of done
  lessons); `ReadingScreen({VocabProgress? progress, Future<List<ReadingPassage>> Function() loadPassages =
  ReadingPassage.loadAll})` — load, then sync; opening a lesson completes then syncs.
  - Header `'$read / $total passages read'`; level header `N$level` + `'$read / $total'`.
  - Tile semantics `'N$level Lesson $n, ${inlineReadings(title)}, $Type, $status'` (status `done, x/y` /
    `continue` / `new`, x/y = right answers / questions).
  - Error: `Couldn't load reading.`

- [ ] **Step 1: Write the failing tests:** `reading_screen_test.dart`: `'lists passages by level, all open, first to
  continue'` (3 N5 + 1 N4), `'finishing a passage saves it and moves continue on'`, `'a file that fails to load
  shows the error'`. `widget_test.dart`: `'Reading opens its passage list and shows real N5 progress'` (`0/20`,
  then `0 / 20 passages read`, no `Coming soon`); drop the Reading entry from the placeholder test.
- [ ] **Step 2: Run** those tests — Expected: FAIL.
- [ ] **Step 3: Implement** following `grammar_screen.dart` and the Grammar branch in Home.
- [ ] **Step 4: Run** `flutter analyze` and `flutter test` — Expected: `No issues found!`, all pass.
