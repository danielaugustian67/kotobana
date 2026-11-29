# Grammar Lessons Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Home "Grammar" row opens a list of grammar lessons (N5 → N1, all open). A lesson shows pattern cards
with furigana example sentences and audio, then a quiz (fill the blank, order the sentence, pick the meaning).
Progress is saved on the device and synced to the backend when signed in. N5 content ships with this plan.

**Architecture:** Content lives in hand-written `assets/data/grammar_n<level>.json` files. Pure Dart in
`lib/features/grammar/` parses the furigana markup, builds lessons and quizzes, and validates content. Progress
reuses the Vocabulary store (`VocabProgress`) with a new `kind` parameter. There are two screens, the lesson list
and the lesson, plus one `Furigana` widget.

**Tech Stack:** Flutter. Existing `flutter_secure_storage`, `http`, `uuid` and `flutter_tts`. Shared helpers:
`toRomaji` is not used, since romaji is authored; `speakJapanese` and `levelColor` are.

**Spec:** `docs/superpowers/specs/2026-11-21-grammar-lessons-design.md`

## Global Constraints

- **Kanji with hiragana.** A kanji never appears without its hiragana. In content, every kanji (U+4E00–U+9FFF,
  U+3400–U+4DBF, 々) sits inside `{kanji|kana}`. Romaji is shown under every example sentence.
- **Copy.** UI copy and explanations are in English. There is no Indonesian.
- **Lessons.** 4 patterns per lesson, one level per lesson, levels in order 5, 4, 3, 2, 1. Lesson id is
  `grammar-n<level>-l<n>`, with n 1-based. All lessons are open, and the first lesson not done is marked *continue*.
- **Quiz.** Each pattern gets 3 questions: `blank`, `order` (one of its examples, random) and `meaning` (one of its
  examples, random). All questions in a lesson are shuffled.
  - Blank options are shuffled.
  - Meaning distractors are 3 distinct `en` strings from other patterns' examples of the same level, never equal
    to the answer.
  - An order answer is right when the tapped chunks join to the same text as the example. Identical chunks are
    therefore interchangeable.
  - Score = correct / questions. Leaving the result page by X or by back still saves the score.
- **Progress.**
  - Store: `VocabProgress(kind: 'grammar', api:, userId:)`.
  - Storage key `grammar_progress` (+ `:<userId>`).
  - Pull keeps only `grammar-` ids.
  - Vocabulary keeps `kind: 'vocab'` and the key `vocab_progress`. Its behavior and tests are unchanged.
- **Separation.**
  - Nothing under `lib/features/learn/` changes.
  - `home_screen.dart` only gains the Grammar branch, its state and its total.
  - Nothing under `lib/features/vocab/` changes except the `kind` parameter of `VocabProgress`.
- **Missing levels.** A level whose asset file is missing is not shown. A level file that fails to parse makes
  the page show `Couldn't load grammar.`
- **Audio.** `speakJapanese` speaks the kana version of the sentence. Audio failure never blocks a lesson.

## Review Focus

- **Grammar and Vocabulary progress stay apart.**
  - A grammar result never shows on the Vocabulary page, and the reverse.
  - Both stores syncing in one session never lose a write.
  - Each store pulls only its own ids.
- **Long example sentences on a 320 px wide screen** wrap between chunks, with no overflow and no word split
  mid-chunk.
- **Order question with two identical chunks** (e.g. two `を`) accepts either order.
- **Last lesson of a level with fewer than 4 patterns:** the list, the quiz (3 × patterns) and the score use the
  real count.
- **Content that breaks the rules** (a kanji outside markup, romaji chunk count ≠ Japanese chunk count, a blank
  without exactly one `___`) fails `test/grammar_content_test.dart` instead of shipping.

---

### Task 1: Progress store takes a lesson kind

**Files:**
- Modify: `lib/features/vocab/vocab_progress.dart`
- Test: `test/vocab_progress_test.dart`

**Interfaces:**
- Produces:
  - `VocabProgress({FlutterSecureStorage? storage, AuthApi? api, String? userId, String kind = 'vocab'})`.
  - Key: `'${kind}_progress'`, plus `':$userId'` when a user id is given.
  - Pull keeps only ids starting with `'$kind-'`.

- [ ] **Step 1: Write the failing tests** in `test/vocab_progress_test.dart`:
  - `'grammar and vocabulary progress never mix'`:
    - `VocabProgress(kind: 'grammar').complete('grammar-n5-l1', 1)`.
    - `VocabProgress().load()` is empty.
    - `VocabProgress(kind: 'grammar').load()` has the key `grammar-n5-l1`.
    - Stored keys are `grammar_progress` and no `vocab_progress` entry.
  - `'each kind pulls only its own rows'`:
    - FakeSync pull returns `row('vocab-n5-l1', …)` and `row('grammar-n5-l1', …)`.
    - The grammar store's `sync()` keys are exactly `['grammar-n5-l1']`.
    - The vocab store's `sync()` keys are exactly `['vocab-n5-l1']`.
- [ ] **Step 2: Run** `flutter test test/vocab_progress_test.dart`.
  Expected: FAIL (no named parameter `kind`).
- [ ] **Step 3: Implement.** Add the `kind` field. Key and pull filter derive from it. Update the doc comment to
  "lesson results of one kind (vocab, grammar)".
- [ ] **Step 4: Run** `flutter test`.
  Expected: all pass, including every existing Vocabulary test.

### Task 2: Grammar data, furigana markup, lessons, quiz and validation

**Files:**
- Create: `lib/features/grammar/grammar_data.dart`
- Test: `test/grammar_data_test.dart`

**Interfaces:**
- Produces:
  - `class Ruby { const Ruby(this.text, [this.reading]); final String text; final String? reading; }`.
  - `List<List<Ruby>> chunksOf(String marked)`: splits on `/` and trims each chunk. `{k|r}` becomes
    `Ruby(k, r)`. A run of other text becomes `Ruby(text)`.
  - `String plainOf(String marked)`: kanji text without markup or `/`. Example:
    `{写真|しゃしん}を / {撮|と}って` → `写真を撮って`.
  - `String kanaOf(String marked)`: the same with readings in place of kanji. Example: `しゃしんをとって`.
  - `class GrammarExample { ja, romaji, en }` and `class GrammarBlank { ja, options, answer }`.
  - `class GrammarPoint { id, level, pattern, meaning, form, note, List<GrammarExample> examples, GrammarBlank blank }`.
  - `static List<GrammarPoint> GrammarPoint.parse(String json, int level)`.
  - `static Future<List<GrammarPoint>> GrammarPoint.loadAll()`:
    - loads `assets/data/grammar_n5.json` … `grammar_n1.json`, levels 5 → 1;
    - skips a missing file (rootBundle throws);
    - rethrows a parse error.
  - `class GrammarLesson { id, level, number, List<GrammarPoint> points }`.
  - `const pointsPerLesson = 4`.
  - `List<GrammarLesson> buildGrammarLessons(List<GrammarPoint> all)`.
  - `enum GrammarQuizKind { blank, order, meaning }`.
  - `class GrammarQuestion { point, kind, GrammarExample? example, List<String> options, int answer }`.
    `options` holds: the shuffled blank options (`blank`), the shuffled chunks of `example.ja` as marked strings
    (`order`), or 4 `en` strings (`meaning`). `answer` is -1 for `order`.
  - `bool orderIsRight(GrammarQuestion q, List<String> tapped)`: true when `plainOf(tapped.join())` equals
    `plainOf(q.example!.ja)`.
  - `List<GrammarQuestion> buildGrammarQuiz(GrammarLesson lesson, List<GrammarPoint> levelPoints, Random random)`.
  - `List<String> grammarProblems(List<GrammarPoint> points)`: one line per rule broken.

- [ ] **Step 1: Write the failing tests** in `test/grammar_data_test.dart`. Fixtures are inline JSON.
  - `'furigana markup splits into chunks, plain text and kana'`:
    - `chunksOf('{写真|しゃしん}を / {撮|と}っても / いいですか。')` has 3 chunks.
    - The first chunk is `[Ruby('写真','しゃしん'), Ruby('を')]`.
    - `plainOf(...) == '写真を撮ってもいいですか。'`.
    - `kanaOf(...) == 'しゃしんをとってもいいですか。'`.
  - `'lessons hold 4 patterns of one level, N5 first'`: 9 N5 points and 2 N4 points give ids
    `grammar-n5-l1, -l2, -l3, grammar-n4-l1` and sizes `[4, 4, 1, 2]`.
  - `'quiz asks blank, order and meaning once per pattern'`:
    - A 4-point lesson gives 12 questions, each `(point, kind)` exactly once.
    - Blank: `options[answer]` equals the authored right option.
    - Meaning: 4 distinct options, and `options[answer]` is the example's `en`.
    - Order: `options` is a permutation of the example's chunks.
  - `'order accepts identical chunks in either place'`: an example `を / {本|ほん} / を`. Tapping the two `を`
    chunks either way round gives `orderIsRight` true. A wrong order gives false.
  - `'content problems are reported'`. `grammarProblems` flags each of these:
    - a kanji outside markup (`写真を…`);
    - a romaji chunk count that differs;
    - a blank with no `___`;
    - duplicate blank options;
    - an answer out of range;
    - a duplicate id;
    - fewer than 2 examples.

    A valid fixture gives `[]`.
- [ ] **Step 2: Run** `flutter test test/grammar_data_test.dart`.
  Expected: FAIL (file not found).
- [ ] **Step 3: Implement** `grammar_data.dart`. The markup regex is `\{([^|}]+)\|([^}]+)\}`. The kanji test is
  `[一-鿿㐀-䶿々]` on the text left after removing markup.
- [ ] **Step 4: Run** `flutter test test/grammar_data_test.dart`.
  Expected: PASS.

### Task 3: Furigana widget and grammar lesson screen

**Files:**
- Create: `lib/features/grammar/furigana.dart`, `lib/features/grammar/grammar_lesson_screen.dart`
- Test: `test/grammar_lesson_test.dart`

**Interfaces:**
- Consumes: Task 2 types. `speakJapanese` from `vocab/vocab_lesson_screen.dart`. `levelColor` from
  `learn/learn_screen.dart`.
- Produces:
  - `Furigana(String marked, {double fontSize = 20, Color? color})`:
    - a `Wrap` of chunks;
    - each chunk is a non-breaking `Row` of rubies;
    - each kanji ruby is a `Column(reading at fontSize × 0.5, text)`.
  - `GrammarLessonScreen({required GrammarLesson lesson, required List<GrammarPoint> levelPoints,
    Future<void> Function(String) speak = speakJapanese, math.Random? random})`. It pops a `double` score, or
    `null` when closed before the result page.
  - Steps: one card per point, showing pattern, meaning, `Form: …`, note, then each example as `Furigana`, romaji
    (spaces, no `/`), `en` and a 🔊 that speaks `kanaOf(ja)`. Then the questions, then the result
    (`Lesson complete`, `$correct/$total`).
  - Buttons: `Next` / `Start quiz` / `Check` (order, once all chunks are used) / `Next` / `See result` / `Done`.
    Tooltips: `Close lesson`, `Play audio`.
  - Keys, as in Vocabulary: `option-$i`, `answer-correct`, `answer-wrong`. Order chunks are `chunk-$i` in the pool
    and `placed-$i` in the answer row.

- [ ] **Step 1: Write the failing tests** in `test/grammar_lesson_test.dart`. Use a fixture lesson of 2 points
  and a fake speak.
  - `'cards show pattern, form and furigana examples with romaji and audio'`:
    - `find.text('〜てもいいです')`, `find.text('Form: Verb て-form + もいいです')`.
    - Both `find.text('写真')` and `find.text('しゃしん')`.
    - `find.text('shashin o tottemo ii desu ka')`.
    - Tapping `Play audio` records `'しゃしんをとってもいいですか。'`.
  - `'quiz: blank, order and meaning, then the score is popped'`:
    - Answer every question right; order is done by tapping `chunk-*` in the right order, then `Check`.
    - The result shows `6/6`. `Done` pops `1.0`.
  - `'a placed chunk goes back when tapped'`.
  - `'X on the result page and system back still pop the score'`.
  - `'audio that fails never blocks the lesson'`.
  - `'long sentences wrap on a 320 px screen without overflow'`: set
    `tester.view.physicalSize = Size(320 * 3, 640 * 3)`, use a 12-chunk example, and expect
    `tester.takeException()` to be null.
- [ ] **Step 2: Run** `flutter test test/grammar_lesson_test.dart`.
  Expected: FAIL.
- [ ] **Step 3: Implement** both files, following `vocab_lesson_screen.dart`'s structure and styling: `PopScope`,
  `_Option`-style tiles and a progress bar.
- [ ] **Step 4: Run** `flutter test`.
  Expected: all pass.

### Task 4: Grammar page and Home wiring

**Files:**
- Create: `lib/features/grammar/grammar_screen.dart`
- Modify: `lib/features/home/home_screen.dart` (Grammar branch, `_grammarProgress`, `_grammarDone`,
  `_loadGrammar`, `_openGrammar`)
- Test: `test/grammar_screen_test.dart`, `test/widget_test.dart`

**Interfaces:**
- Produces:
  - `int learnedPatterns(List<GrammarLesson> lessons, Map<String, LessonResult> results, {int? level})`.
  - `GrammarScreen({VocabProgress? progress, Future<List<GrammarPoint>> Function() loadPoints = GrammarPoint.loadAll})`.
    It loads, then syncs. Opening a lesson calls `complete` and then `sync`.
  - Header: `'$learned / $total patterns learned'`. Each level shows `N$level` and `'$learned / $total'`.
  - Tile semantics label: `'N$level Lesson $n, $preview, $count patterns, $status'`, where preview is the patterns
    joined with ` · ` and status is `done, x/y` / `continue` / `new`.
  - Errors: `Couldn't load grammar.`

- [ ] **Step 1: Write the failing tests.**
  - `test/grammar_screen_test.dart`:
    - `'lists lessons by level, all open, first to continue'` (fixture: 6 N5 points and 1 N4 point).
    - `'finishing a lesson saves it and moves continue on'`.
    - `'a level file that fails to load shows the error'`.
  - `test/widget_test.dart`: `'Grammar opens its lesson list and shows real N5 progress'`. Home shows
    `0/<N5 count>`. After the tap, no `Coming soon` and `0 / <total> patterns learned`.
- [ ] **Step 2: Run** `flutter test test/grammar_screen_test.dart test/widget_test.dart`.
  Expected: FAIL.
- [ ] **Step 3: Implement** `grammar_screen.dart`, following `vocabulary_screen.dart`. In Home, add the
  `Grammar` branch beside the Vocabulary one. Pass `done:` and the real N5 total (set the `_skills` Grammar
  `total` to the N5 pattern count from Task 5; until then, the fixture count). `_loadGrammar` runs on start and
  after the page closes. Touch nothing else in Home.
- [ ] **Step 4: Run** `flutter test`.
  Expected: all pass.

### Task 5: N5 grammar content

**Files:**
- Create: `assets/data/grammar_n5.json`
- Modify: `lib/features/home/home_screen.dart` (Grammar `total` = N5 pattern count)
- Test: `test/grammar_content_test.dart`

- [ ] **Step 1: Write the failing test** `'every bundled grammar file follows the content rules'`:
  - `GrammarPoint.loadAll()` is not empty;
  - `grammarProblems(all)` is empty;
  - N5 has at least 60 patterns;
  - every N5 pattern has at least 3 examples.
- [ ] **Step 2: Run** `flutter test test/grammar_content_test.dart`.
  Expected: FAIL (no N5 file).
- [ ] **Step 3: Write `grammar_n5.json`.** About 80 N5 patterns in the usual N5 syllabus order: です/だ, は, か,
  も, の, これ/それ/あれ, ここ/そこ/あそこ, に/へ/で/を/と/から/まで, ます forms, ません, ました, ましょう,
  ませんか, たい, て-form uses (てください, ています, てもいいです, てはいけません, てから), adjectives, ない
  form uses (ないでください, なければなりません), た form (たことがある, たり〜たり), が好き/上手, あります/います,
  counters, 〜から (because), 〜けど, 〜前に, 〜後で, 〜とき, comparisons (より, ほうが, いちばん), and so on.
  Per pattern:
  - meaning, form and a one-line note;
  - 3 examples, chunked with `/`, with authored Hepburn romaji (particles は→wa, を→o, へ→e) and an English
    translation;
  - one blank whose 3 wrong options are plausible forms of the same word.

  Use only N5-level vocabulary where possible.
- [ ] **Step 4: Run** `flutter test test/grammar_content_test.dart`.
  Expected: PASS. Then set the Home total and run `flutter analyze` and `flutter test`.
  Expected: `No issues found!`, all pass.
