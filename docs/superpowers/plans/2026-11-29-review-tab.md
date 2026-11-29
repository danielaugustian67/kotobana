# Review Tab and Forgotten Words Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or
> superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the Review tab placeholder with free practice of learned words, kanji and grammar, plus a synced
list of forgotten words. Words get on the list by hand (🔖) or by a wrong answer.

**Architecture:**
- A `ForgottenWords` store (local first, synced to the server's existing `/sync/user_srs_cards`) is owned by
  `HomeScreen` and passed down to:
  - the vocabulary lesson;
  - the goal check, through the Learning Path's `runStep`;
  - the new `ReviewScreen`.
- Review quizzes are `CheckQuestion` lists run by the existing `GoalCheckScreen` in a new `review` mode.

**Tech Stack:** Flutter 3.47 / Dart; `flutter_secure_storage`, `uuid` and `AuthApi`, all already in the project.

**Spec:** docs/superpowers/specs/2026-11-29-review-tab-design.md

## Global Constraints

- **No server change.** Rows match the `user_srs_cards` columns:
  - `card_type: 'word'`, `direction: 'jp_to_meaning'`, `state: 'relearning'`;
  - `ease: 2.5`, `is_orphan: false`;
  - `item_id` at most 256 bytes; `label_snapshot` at most 1024 bytes (truncate the meaning).
- **Keys and ids:**
  - Word key: `'<word>|<reading>'`.
  - Row id: `Uuid().v5(<the app namespace used by lessonRowId>, 'card:word:<key>')`.
- **Exit rule:** 2 right answers in Review on 2 different **local** days, or removal by the user.
- **Quiz size:** 10 questions, or fewer when fewer items exist. Only already-finished material is used.
- **UI copy (English):**
  - Screen and labels: `'Review'`, `'Forgotten words'`, `'Practice'`, `'See list'`, `'Free practice'`.
  - Categories: `'Vocabulary'`, `'Kanji'`, `'Grammar'`, `'Nothing learned yet'`.
  - Results and buttons: `'Practice done'`, `'Remove'`.
  - 🔖 tooltip: `'Mark as forgotten'` when off the list, `'Forgotten · tap to unmark'` when on it.
- **No new dependencies.** Format with `dart format -l 120 lib test`. `flutter analyze lib test` must be clean.
- **Not a git repo:** there are no commit steps. Record progress in the ledger instead.
- **Test pitfall:**
  - `VocabProgress._queue` is static and hangs later `testWidgets` when writes run inside them. Seed stored state with
    `FlutterSecureStorage.setMockInitialValues`.
  - `ForgottenWords` therefore uses a **per-instance** queue. One instance is shared from Home.

## Review Focus

1. **A forgotten word with no meaning (`meaning == ''`)** can be marked, but never becomes a practice question. Its
   answer would be blank. Covered in Task 4.
2. **A forgotten key no longer in `vocab.json`** still shows in See list from `label_snapshot` and can be removed.
   Practice skips it. Covered in Tasks 4 and 5.
3. **Right answers at 23:59 and 00:01** count as two days. Two right answers on the same day count once. Covered in
   Task 1 with an injected clock.
4. **Re-forgetting a word removed on another device:**
   - the pull applies remote removals, which are not skipped like lesson rows;
   - a re-mark keeps `reps`, so its newer `client_updated_at` wins.
   Covered in Task 1.
5. **Closing a Review quiz midway** keeps the answers already given; they were recorded on pick. Covered in Task 2.

---

### Task 1: `ForgottenWords` store with sync

**Files:**
- Create: `lib/features/review/forgotten_words.dart`
- Test: `test/forgotten_words_test.dart`. Copy the `FakeSync` pattern from `test/vocab_progress_test.dart`, with the
  path `/sync/user_srs_cards`.

**Interfaces:**
- Produces:
  - `String wordKey(VocabWord w)`, returning `'${w.word}|${w.reading}'`.
  - `class ForgottenCard`:
    - fields: `key`, `meaning`, `int reps`, `int lapses`, `int streak`, `DateTime? lastRight`, `DateTime created`,
      `DateTime updated`, `DateTime? removed`;
    - `bool get onList => removed == null`;
    - `toJson()` / `fromJson()` in the server's row shape.
  - `class ForgottenWords({FlutterSecureStorage? storage, AuthApi? api, String? userId, DateTime Function() clock = DateTime.now})`:
    - storage key `'forgotten_words'`, or `'forgotten_words:$userId'`;
    - `Future<Map<String, ForgottenCard>> load()`: all cards, including removed ones;
    - `Future<void> mark(VocabWord w)`: puts the word on the list. Streak becomes 0. If it was off the list,
      `lapses += 1` and `removed = null`. `reps` is kept;
    - `Future<void> unmark(String key)`: sets `removed`;
    - `Future<void> right(String key)`: `reps += 1`. If `lastRight` is null or on an earlier local day, then
      `streak += 1` and `lastRight = now`. At `streak == 2`, `removed = now`. A key that is not on the list does
      nothing;
    - `Future<Map<String, ForgottenCard>> sync()`:
      - push pending rows;
      - pull pages of 1000 with `since` minus 5 minutes, as `VocabProgress.sync` does;
      - keep `card_type == 'word'` rows;
      - a remote row replaces the local one when `(reps, client_updated_at)` is greater;
      - removed rows apply too.

- [ ] **Step 1: Write the failing tests.** Use a clock the test can move. Seed `{'auth_token': 'T'}`.
  - `mark adds a word once`:
    - after two `mark(w)` calls, `load()` has one card with `onList`, `lapses == 1` and `meaning == w.meaning`.
  - `right twice on the same day counts once, on two days removes it`:
    - 23:58 → `streak 1`;
    - 23:59 → still `streak 1`, `reps 2`;
    - next day 00:01 → `onList == false`.
  - `a wrong answer resets the streak`:
    - `right`, then `mark` → `streak == 0`, still `onList`.
  - `re-marking a removed word brings it back`:
    - `unmark`, then `mark` → `onList`, `lapses == 2`, `reps` unchanged.
  - `sync pushes the server row shape`:
    - the pushed row has `card_type 'word'`, `item_id` equal to the key, `state 'relearning'`,
      `direction 'jp_to_meaning'`, `interval_days` equal to the streak, and `deleted_at` null or set;
    - the id is the v5 of `'card:word:<key>'`.
  - `sync applies a pulled removal and keeps a newer local re-mark`:
    - a pulled row with higher `reps` and `deleted_at` set → `onList == false`;
    - a pulled row with lower `reps` → the local card is kept.
  - `a corrupt store starts empty`.
- [ ] **Step 2: Run** `flutter test test/forgotten_words_test.dart`. Expected: FAIL, because the import does not
  exist.
- [ ] **Step 3: Implement** in `lib/features/review/forgotten_words.dart`.
  - Mirror `VocabProgress`: `_read`/`_write` JSON of `{cards, pending, since}` and the same `AuthException` handling.
  - The queue is a per-instance `Future<void> _queue`.
  - Export the app namespace from `vocab_progress.dart` (rename `_appNamespace` to `appNamespace`) rather than
    copying it.
- [ ] **Step 4: Run** the same command. Expected: PASS. Then run `flutter test test/vocab_progress_test.dart`.
  Expected: PASS, since the namespace was only renamed.

### Task 2: Marking in the vocabulary lesson and the goal check

**Files:**
- Create: `lib/features/review/forget_toggle.dart`
- Modify:
  - `lib/features/learn/goal_check.dart` (`CheckQuestion`, `GoalCheckScreen`)
  - `lib/features/learn/path_goals.dart` (`buildGoalCheck` word questions; make `_question` public)
  - `lib/features/vocab/vocab_lesson_screen.dart` (`_WordCard`, `_pick`, `_Result`)
- Test:
  - `test/vocab_lesson_test.dart`
  - `test/goal_check_test.dart`

**Interfaces:**
- Consumes: `ForgottenWords`, `wordKey` (Task 1).
- Produces:
  - `CheckQuestion` gains `final VocabWord? word` as a named constructor parameter. It is the word the question is
    about.
  - `CheckQuestion choiceQuestion(math.Random random, String ask, String prompt, String answer, Iterable<String> pool, {String? speak, String? reading, String? hint, VocabWord? word})`.
    This is the renamed `_question`.
  - `GoalCheckScreen` gains:
    - `ForgottenWords? forgotten`;
    - `bool review = false`. In review mode the result title is always `passTitle`, and a right answer to a word
      question calls `forgotten.right(wordKey(word))`.
  - `VocabLessonScreen` gains `ForgottenWords? forgotten`.
  - `class ForgetToggle extends StatefulWidget({required VocabWord word, required ForgottenWords forgotten, bool initial = false})`:
    - an `IconButton` showing `CupertinoIcons.bookmark` or `bookmark_fill`, with the tooltips from Global Constraints;
    - tapping calls `mark` or `unmark`.
  - `class ForgetList extends StatelessWidget({required List<VocabWord> words, required ForgottenWords forgotten, required Set<String> marked})`:
    one row per word (word, reading, meaning) with a `ForgetToggle`. Used on both result pages.
- Behaviour:
  - A wrong pick on a question with a `word` calls `forgotten.mark(word)`. That word starts marked on the result page.
  - Everything is a no-op when `forgotten` is null. Every existing caller and test is unchanged.

- [ ] **Step 1: Write the failing tests.**
  - `vocab_lesson_test`: `the word card's bookmark marks the word as forgotten`.
    - Tap tooltip `'Mark as forgotten'`.
    - `forgotten.load()` has the key, and the tooltip now reads `'Forgotten · tap to unmark'`.
  - `vocab_lesson_test`: `a wrong pick marks the word and the result lists it marked`.
    - Answer one question wrong, then finish.
    - The result shows every lesson word.
    - The missed word's toggle shows `bookmark_fill`, and the others show `bookmark`.
  - `goal_check_test`: `a wrong answer to a word question marks that word; a kanji question marks nothing`.
  - `goal_check_test`: `review mode counts a right answer and always shows passTitle`.
    - Seed a card. Answer right.
    - `reps == 1`.
    - With 0 right answers, the title is still `'Practice done'`.
  - `goal_check_test`: `closing a review midway keeps the answers given`.
    - Answer one wrong, then close.
    - The word is on the list.
- [ ] **Step 2: Run** `flutter test test/vocab_lesson_test.dart test/goal_check_test.dart`. Expected: the new tests
  FAIL, and the old ones pass.
- [ ] **Step 3: Implement** per the Interfaces.
  - `buildGoalCheck` passes `word: w` on its word questions.
  - The result pages put `ForgetList` under the score, inside the existing scrollable area, so 10+ words fit at
    320×700.
- [ ] **Step 4: Run** the same command, then `flutter test test/path_goals_test.dart test/hints_test.dart`.
  Expected: all PASS.

### Task 3: One store from Home through every lesson path

**Files:**
- Modify:
  - `lib/features/home/home_screen.dart`
  - `lib/features/vocab/vocabulary_screen.dart`
  - `lib/features/learn/learn_screen.dart`
  - `lib/features/learn/goal_screen.dart`
  - `lib/features/learn/step_runner.dart`
- Test:
  - `test/goal_screen_test.dart`
  - `test/vocabulary_screen_test.dart`

**Interfaces:**
- Consumes: `ForgottenWords`, plus the `forgotten` parameters from Task 2.
- Produces:
  - An optional `ForgottenWords? forgotten` on `VocabularyScreen`, `LearnScreen`, `GoalScreen`, and `runStep(...)`
    (a named parameter).
  - `runStep` passes it to `VocabLessonScreen` and `GoalCheckScreen`.
  - `_HomeScreenState` owns `late final _forgotten = ForgottenWords(api: widget.api, userId: widget.userId)` and
    passes it to all of them.

- [ ] **Step 1: Write the failing tests.**
  - `goal_screen_test`: `the Words step's cards can be marked forgotten`.
    - Pass `forgotten`, tap Words.
    - Tooltip `'Mark as forgotten'` is found.
  - `vocabulary_screen_test`: `a vocabulary lesson's cards can be marked forgotten`. Same check.
- [ ] **Step 2: Run** `flutter test test/goal_screen_test.dart test/vocabulary_screen_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the plumbing.
- [ ] **Step 4: Run** the same command plus `test/learn_screen_test.dart test/widget_test.dart`. Expected: PASS.

### Task 4: Learned material and practice questions

**Files:**
- Create: `lib/features/review/review_data.dart`
- Test: `test/review_data_test.dart`

**Interfaces:**
- Consumes:
  - `LevelData`, `goalSteps`, `doneIn`;
  - `buildVocabLessons`, `buildGrammarLessons`;
  - `choiceQuestion` (Task 2), `ForgottenCard` (Task 1).
- Produces:
  - `typedef Learned = ({List<VocabWord> words, List<KanjiEntry> kanji, List<GrammarPoint> points})`.
  - `Learned learnedItems(LevelData data, {required Set<String> pathDone, required Set<String> vocabDone, required Set<String> grammarDone, required Set<String> written})`.
    It returns the union, de-duplicated by key, of:
    - **words:** those in finished vocab lessons (ids in `vocabDone`), plus the `VocabLesson.words` of finished path
      vocab steps;
    - **kanji:** those in finished path kanji steps (`List<KanjiEntry>`), plus every `data.kanji` entry whose
      character is in `written`;
    - **points:** those in finished grammar lessons, plus the `GrammarLesson.points` of finished path grammar steps.
  - Practice builders. Each returns up to `n` questions, with distractors from the same level in `data`:
    - `List<CheckQuestion> wordPractice(List<VocabWord> words, LevelData data, math.Random random, {int n = 10})`:
      - `ask 'What does this word mean?'`, `prompt: w.word`, `reading: w.reading`;
      - `hint: meaningHint(w.meaning)`, `word: w`;
      - words with an empty meaning are skipped.
    - `List<CheckQuestion> kanjiPractice(List<KanjiEntry> kanji, LevelData data, math.Random random, {int n = 10})`:
      - `ask 'How is this read?'` on `examples.first`, with `reading` set;
      - kanji with no examples are skipped.
    - `List<CheckQuestion> grammarPractice(List<GrammarPoint> points, LevelData data, math.Random random, {int n = 10})`:
      - `ask 'What does this pattern mean?'`, `prompt: inlineReadings(p.pattern)`, `answer: p.meaning`.
  - `List<VocabWord> forgottenWords(Map<String, ForgottenCard> cards, LevelData data)`: the on-list cards found in
    `data.words`. Cards with unknown keys are left out.

- [ ] **Step 1: Write the failing tests.** Use the real assets, parsed with `File(...).readAsStringSync()` as in
  `test/widget_test.dart`.
  - `learnedItems unions path steps and skill lessons`:
    - with goal 1's vocab and grammar steps done, and N5 vocab lesson 1 done, the words contain both sets with no
      duplicates;
    - `written {'人'}` adds 人 to the kanji.
  - `practice gives at most 10 questions, fewer when fewer items`:
    - 3 words → 3 questions;
    - 30 words → 10 questions;
    - every answer index points at the right meaning or reading.
  - `a word without a meaning never becomes a question`.
  - `forgottenWords skips removed cards and unknown keys`.
- [ ] **Step 2: Run** `flutter test test/review_data_test.dart`. Expected: FAIL, because the import does not exist.
- [ ] **Step 3: Implement** in `review_data.dart`.
- [ ] **Step 4: Run** the same command. Expected: PASS.

### Task 5: The Review tab

**Files:**
- Create: `lib/features/review/review_screen.dart`
- Modify: `lib/features/home/home_screen.dart`. In `2 => ReviewScreen(...)`, drop the Review placeholder.
- Test:
  - `test/review_screen_test.dart`
  - `test/widget_test.dart`: the bottom-tabs test now expects `'Forgotten words'` instead of `'Coming soon'` on
    Review.

**Interfaces:**
- Consumes: Tasks 1, 2 and 4.
- Produces: `class ReviewScreen extends StatefulWidget({required ForgottenWords forgotten, required VocabProgress pathProgress, required VocabProgress vocabProgress, required VocabProgress grammarProgress, WrittenKanji? written, Future<LevelData> Function() loadData = loadLevelData, math.Random? random})`.
  - **On open:** `forgotten.sync()`, then the progress loads, then `learnedItems`.
  - **Layout,** per the spec sketch:
    - a title `'Review'`;
    - the forgotten card: `'Forgotten words'`, the on-list count, `'Practice'` and `'See list'`;
    - the heading `'Free practice'`;
    - three tiles, each with the learned count.
  - **Forgotten card:**
    - `Practice` is disabled when `forgottenWords(...)` is empty;
    - otherwise it pushes `GoalCheckScreen(review: true, passTitle: 'Practice done', forgotten: forgotten, questions: wordPractice(...))`.
  - **See list** pushes a page listing on-list cards by `meaning` (the label snapshot) with key text, each with a
    `'Remove'` button that calls `unmark`.
  - **Tiles:**
    - each opens its practice in review mode;
    - a tile with zero learned items is disabled and shows `'Nothing learned yet'`.
  - **Returning** from any pushed page reloads the counts.

- [ ] **Step 1: Write the failing tests.** Seed storage and inject `loadData` from parsed assets.
  - `with nothing learned, every tile reads Nothing learned yet and Practice is disabled`.
  - `forgotten words show their count and Practice runs a review quiz of them`:
    - seed 2 cards → `'2'`;
    - tap Practice → `GoalCheckScreen` with 2 questions.
  - `See list removes a word`:
    - tap `'Remove'` → the count drops to `'1'`.
  - `the Vocabulary tile practises learned words`:
    - seed path goal 1's vocab step done → the tile shows the learned count;
    - tap → `GoalCheckScreen`.
  - `a forgotten key missing from the data still lists and can be removed`.
- [ ] **Step 2: Run** `flutter test test/review_screen_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** `ReviewScreen` and wire it into Home.
- [ ] **Step 4: Run** the whole suite with `timeout 500 flutter test > "$TEMP/ft.log"`. Expected: everything passes
  except the known `grammar_content_test` N2 count, which comes from other, unrelated work.
- [ ] **Step 5: Emulator check** with screenshots:
  - the Review tab, empty;
  - after marking a word in the Learning Path *Words* step: the count, Practice, and See list's Remove.
