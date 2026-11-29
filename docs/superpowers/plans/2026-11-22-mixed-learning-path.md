# Mixed Learning Path Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the Learn tab's kanji-only path into one N5 → N1 path that interleaves the existing kanji, vocab,
grammar, listening, speaking and reading lessons, with a 10-question quiz per unit.

**Architecture:** `kanji_path.dart` builds units from every skill's existing lesson list (spread evenly per level),
keeps unlocking in `nodeStates`, and migrates old kanji ids. A new `unit_quiz.dart` builds and shows the quiz. `LearnScreen`
loads all content plus the per-skill progress Home already owns, opens each skill's existing lesson screen, and saves
the score with that skill's progress.

**Tech Stack:** Flutter / Dart, flutter_secure_storage, flutter_test. No new dependencies.

**Spec:** `docs/superpowers/specs/2026-11-22-mixed-learning-path-design.md`

## Global Constraints
- Skill order inside a unit: kanji, vocab, grammar, listening, speaking, reading, then quiz, then chest.
- Units per level = ceil(level lessons / 7); skill lesson j of n goes to unit floor(j × units / n).
- Ids: skill lessons keep theirs (`vocab-n5-l3`, `speaking-n5-l1`, …); kanji lessons `kanji-n5-l7`; quiz
  `path-n5-u3-quiz`; chest `path-n5-u3-chest`.
- Migration: old `n<L>-u<U>-l<l>` → `kanji-n<L>-l<(U-1)*4+l>`; old `-review` / `-chest` ids dropped.
- Quiz: 10 questions, 4 options each, only from the unit; pass at 70% (`quizPass = 0.7`).
- Not a git repo: no commit steps. Format `dart format -l 120 lib test`; analyze `flutter analyze lib test`.

## Review Focus
- Progress must be the same store Home uses: `VocabProgress` keys by userId, so a default `VocabProgress()` in Learn
  would read a different store. Learn must take Home's instances (Task 4 test).
- Returning to the Home tab after finishing a path lesson should show the new count (Task 4).
- A unit with fewer than 10 quizzable items (e.g. a reading-only tail unit) must still build a quiz without
  crashing or repeating the same question; a unit with none skips the quiz node (Task 1 + 2 tests).
- Kanji examples can be empty for some N1 kanji: kanji questions skip those (Task 2 test).
- A learner with old kanji progress opens the new path on the right lesson (Task 1 migration test).

---

### Task 1: Mixed path builder, unlocking, migration

**Files:**
- Modify: `lib/features/learn/kanji_path.dart`
- Test: `test/kanji_path_test.dart` (rewrite the two unit tests; widget test moves to Task 4)

**Interfaces:**
- Produces:
  - `enum Skill { kanji, vocab, grammar, listening, speaking, reading }`
  - `class PathNode { const PathNode(this.id, this.type, {this.skill, this.lesson}); final String id; final NodeType type; final Skill? skill; final Object? lesson; }`
    — `lesson` is `List<KanjiEntry>` for kanji, else the skill's lesson object (`VocabLesson`, `GrammarLesson`,
    `ListeningLesson` for listening and speaking, `ReadingLesson`). `NodeType.intro` = lesson, `review` = quiz, `chest`.
  - `class PathContent { kanji: List<KanjiEntry>, vocab: List<VocabLesson>, grammar: List<GrammarLesson>, listening: List<ListeningLesson>, speaking: List<ListeningLesson>, reading: List<ReadingLesson> }`
  - `List<PathUnit> buildPath(PathContent c)` (replaces `buildKanjiPath`; kanji lessons are 5 kanji, `kanjiPerLesson` stays)
  - `Map<String, NodeState> nodeStates(List<PathUnit> units, Set<String> done)` — chest opens only once the quiz id is done.
  - `Set<String> migrateKanjiIds(Set<String> old)`; `KanjiProgress.load()` applies it.

- [ ] **Step 1: Write failing tests** in `test/kanji_path_test.dart`, building content from the real assets
  (`assets/data/kanji.json`, `vocab.json`, `grammar_n5.json`, `reading_n*.json`) with the existing builders:
  - `every lesson of every skill is in the path once, in order, one level per unit`: collect `node.id` of intro
    nodes; equals the union of all skill lesson ids + `kanji-n<L>-l<k>`, no duplicates; per skill, ids keep their
    original order; every unit's lessons share the unit's level.
  - `N5 has 26 units of at most 7 lessons + quiz + chest`: `units.where((u) => u.level == 5).length == 26`; every
    unit's last two nodes are quiz then chest (unless no quizzable lesson, see next); intro count ≤ 7 + 1 rounding.
  - `inside a unit lessons follow skill order`: `skill.index` is non-decreasing over intro nodes.
  - `quiz opens after the unit, chest after the quiz`: no done → first node current, quiz and chest locked; all unit
    lessons done → quiz open, chest locked, next unit's first lesson current; + quiz id → chest open.
  - `old kanji ids migrate`: `migrateKanjiIds({'n5-u2-l3', 'n5-u1-review', 'n5-u1-chest'}) == {'kanji-n5-l7'}`.
- [ ] **Step 2: Run** `flutter test test/kanji_path_test.dart` — expect compile failure (`buildPath` undefined).
- [ ] **Step 3: Implement** in `kanji_path.dart`. Spread per level with the constraint formula; ids per Global
  Constraints. Keep `PathUnit(number, level, nodes)`.
- [ ] **Step 4: Run** `flutter test test/kanji_path_test.dart` — PASS.

### Task 2: Unit quiz questions

**Files:**
- Create: `lib/features/learn/unit_quiz.dart` (data part)
- Test: `test/unit_quiz_test.dart`

**Interfaces:**
- Consumes: `PathUnit`, `PathNode`, `Skill` (Task 1).
- Produces:
  - `const quizPass = 0.7; const quizLength = 10;`
  - `class UnitQuestion { const UnitQuestion(this.prompt, this.options, this.answer, {this.speak}); final String prompt; final List<String> options; final int answer; final String? speak; }`
    — `speak` is kana to play (listening questions show no Japanese text, prompt is 'What does this mean?').
  - `class QuizPools { words: List<VocabWord>, kanji: List<KanjiEntry>, sentences: List<GrammarExample> }` — same-level distractor pools.
  - `List<UnitQuestion> buildUnitQuiz(PathUnit unit, QuizPools pools, math.Random random)`
  - `bool hasQuiz(PathUnit unit)` — true when the unit has a vocab, kanji (with examples), grammar or listening lesson; Task 1 uses it to leave out quiz nodes.

Item kinds: vocab word → meaning; kanji example word → reading; grammar example or listening sentence → its English
(`speak: kanaOf(ja)`). Speaking and reading lessons give no items. Split the 10 round-robin over the kinds present,
items drawn without repeats; if fewer than 10 items exist, the quiz is that many questions.

- [ ] **Step 1: Write failing tests** (unit from Task 1's real N5 path):
  - `10 questions, 4 distinct options, answer is the right one` for N5 unit 1.
  - `questions only use the unit's own items`: every vocab prompt is a word of the unit's vocab lessons, etc.
  - `two units share no question`: prompts of unit 1 ∩ unit 2 is empty.
  - `a small unit gives fewer questions, never repeats`: a hand-built unit with one vocab lesson of 3 words → 3 questions.
  - `kanji with no examples are skipped`: unit of N1 kanji with `examples` empty → no kanji question, no crash.
- [ ] **Step 2: Run** `flutter test test/unit_quiz_test.dart` — FAIL (undefined).
- [ ] **Step 3: Implement** in `unit_quiz.dart`.
- [ ] **Step 4: Run** — PASS. Re-run Task 1 tests (quiz node rule) — PASS.

### Task 3: Unit quiz screen

**Files:**
- Modify: `lib/features/learn/unit_quiz.dart` (add the screen)
- Test: `test/unit_quiz_test.dart`

**Interfaces:**
- Produces: `UnitQuizScreen({required List<UnitQuestion> questions, required Color color, Future<void> Function(String kana, {bool slow}) speak = speakJapanese})`.
  Pops the score (correct / questions) when finished, `null` when closed early. Same look as the other lesson screens
  (close button, progress bar, options as buttons, green/red feedback, Next), ends on `LessonComplete`. Below
  `quizPass` the result shows 'Try again' (pops the score; Learn keeps the quiz open).

- [ ] **Step 1: Write failing widget tests** (pattern of `test/speaking_test.dart`: push from a TextButton, capture pop):
  - all right → pops `1.0`; 6 of 10 right → result shows 'Try again', pops `0.6`; close early → pops `null`;
  - a listening question shows a 'Play sentence' button and calls `speak` with its kana.
- [ ] **Step 2: Run** — FAIL. **Step 3: Implement.** **Step 4: Run** — PASS.

### Task 4: Learn screen wiring

**Files:**
- Modify: `lib/features/learn/learn_screen.dart`, `lib/features/home/home_screen.dart:245,270`
- Test: `test/kanji_path_test.dart` (widget test), `test/widget_test.dart` (Learn tab test still passes)

**Interfaces:**
- Consumes: Tasks 1–3.
- Produces: `LearnScreen({KanjiProgress? progress, Map<Skill, VocabProgress>? skills, Future<PathContent> Function()? loadContent})`.
  Default `skills` = a `VocabProgress(kind: …)` per skill kind ('vocab', 'grammar', 'listening', 'speaking', 'reading');
  Home passes its own five instances.

Behavior:
- Load content + `KanjiProgress` + all five skill results; `done` = kanji/quiz/chest ids ∪ skill ids whose status is 'done'.
- Opening a lesson pushes that skill's existing lesson screen with the same arguments its menu passes (level pools);
  a non-null score → `skills[skill].complete(id, score)`; kanji `true` → add id to `KanjiProgress`.
- Quiz → `UnitQuizScreen`; score ≥ `quizPass` → quiz id done. Chest as today.
- Header: '$done of $total lessons done'. Banner preview: the unit's first kanji lesson's kanji, else the first vocab
  lesson's first three words. Node title/subtitle per skill, e.g. 'Vocabulary' / 'Lesson 9 · 10 words';
  quiz 'Unit quiz' / '10 questions from this unit'.
- Home: pass its progress instances; when switching back to tab 0, re-run its `_load*` calls.

- [ ] **Step 1: Rewrite the widget test** `finishing a lesson marks it done and saves it` with `loadContent`
  returning a small real N5 slice and in-memory secure storage: header '0 of N lessons done'; start the first kanji
  lesson, finish it → header '1 of N', saved `{'kanji-n5-l1'}`; open the vocab node → `VocabLessonScreen` shown.
  Add `a skill lesson finished in the path is stored where the menu reads it`: pass a `VocabProgress(kind: 'vocab', userId: 'u1')`,
  complete via the path, then `VocabProgress(kind: 'vocab', userId: 'u1').load()` contains the id.
- [ ] **Step 2: Run** — FAIL. **Step 3: Implement.** **Step 4: Run** `flutter test` (all) — PASS.

### Task 5: Verify

- [ ] `dart format -l 120 lib test`, `flutter analyze lib test` → 'No issues found!'
- [ ] `flutter test` → 'All tests passed!'
- [ ] `flutter build apk --debug`, install on emulator, open Learn: N5 Unit 1 shows mixed nodes; finish a vocab
  lesson there → the Vocabulary row on Home shows the new count; finish the unit → quiz opens; pass → chest opens.
