# Learn Node Path Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Learn tab shows each goal as a round node on a zig-zag path; tapping a node opens a card whose Start
goes straight into the goal's next lesson.

**Architecture:** Lesson launching moves out of `GoalScreen` into one shared function, so the path and the goal
screen run the same code. The Learn tab's card list becomes a lazy list of level headers and node rows; node state
comes from the steps already built once in `_load`.

**Tech Stack:** Flutter/Dart, flutter_test. No new dependencies.

**Spec:** docs/superpowers/specs/2026-11-28-learn-node-path-design.md

## Global Constraints

- No goal locking: every node can be tapped.
- No change to goal data, goal or step ids, saved progress (`VocabProgress(kind: 'path')`) or the lesson screens.
- Colours: nodes in `levelColor(level)`; path line and fresh-node outline `AppColors.lavender`. UI text stays English.
- Node label (semantics): `'<title>, <done> of <steps>'`, plus `', reached'` when every step is done.
- Card copy: title; `'Next: <step title> · <done>/<steps>'`; button `'Start'` (`'Review'` on a reached goal);
  link `'See all steps'`.
- Not a git repository: no commit steps; each task ends with its test run. Before calling a task done:
  `dart format -l 120 lib test`, `flutter analyze lib test` (no issues), full `timeout 500 flutter test > "$TEMP/ft.log"`
  then read the tail.
- Ledger and notes: `.superpowers/sdd/2026-11-28-learn-node-path/`.

## Review Focus

1. **A long title on a narrow phone (320 dp).** The title beside a node wraps to 2 lines and ellipsizes, with no
   overflow. Test in Task 2 (`a long title fits beside its node on a narrow screen`).
2. **Leaving a lesson without finishing it.** The path's progress and node stay as they were, the card closes, no
   error. Test in Task 2 (`leaving a lesson unfinished changes nothing`).
3. **Every goal reached.** No node is "current"; the path opens at the top and nothing breaks. Test in Task 2
   (`with every goal reached no node is current`).
4. **The goal screen after the refactor.** Tapping its first step still opens that lesson. Test in Task 1
   (`the goal screen opens a step through the shared runner`).
5. **The screen closed while a lesson is open** (tab switch, logout). The runner checks `context.mounted` after every
   await and returns null; no `setState` after dispose. Covered by code review in Task 1 (no reliable widget test).

---

### Task 1: One shared way to run a step

**Files:**
- Create: `lib/features/learn/step_runner.dart`
- Modify: `lib/features/learn/goal_screen.dart` (`_kanjiLesson` and `_start` move out; `_StepRow.onTap` calls the
  runner)
- Modify: `lib/features/learn/path_goals.dart` (add `nextStep`)
- Test: `test/path_goals_test.dart`, create `test/goal_screen_test.dart`

**Interfaces:**
- Produces: `GoalStep? nextStep(List<GoalStep> steps, Set<String> done)` in `path_goals.dart`: the first step that is
  not done (`stepOpen` holds for it by definition of order); null when every step is done.
- Produces: in `step_runner.dart`

```dart
/// Opens [step]'s lesson (or the goal check), and on a pass saves it. Returns the new done set, or null when the
/// learner left without passing or [context] is gone.
Future<Set<String>?> runStep(
  BuildContext context, {
  required PathGoal goal,
  required List<GoalStep> steps,
  required GoalStep step,
  required LevelData data,
  required VocabProgress progress,
  WrittenKanji? written,
  Future<KanjiStrokes> Function() loadStrokes = loadKanjiStrokes,
});
```

- [ ] **Step 1: Write the failing tests.**
  - `test/path_goals_test.dart`, `nextStep gives the first step not done`: with N5 goal 1's steps,
    `nextStep(steps, {})` is `steps[0]`; with `{steps[0].id, steps[1].id}` it is `steps[2]`; with every id it is null.
  - `test/goal_screen_test.dart` (mocks as in `learn_screen_test.dart`), `the goal screen opens a step through the
    shared runner`: pump `GoalScreen` for N5 goal 1 with `VocabProgress(kind: 'path')`, tap the `Words` row, expect
    `find.byType(VocabLessonScreen)` `findsOneWidget`.
- [ ] **Step 2: Run them.** `flutter test test/path_goals_test.dart test/goal_screen_test.dart`. Expected: the
  `nextStep` test fails to compile (not defined); the goal screen test passes already (it guards the refactor).
- [ ] **Step 3: Implement.** Add `nextStep`. Move `_kanjiLesson` and `_start`'s body into `runStep` unchanged in
  behaviour (same screens, same pass mark, same `progress.complete`), replacing `mounted` with `context.mounted` and
  `widget.*` with the parameters. `GoalScreen` keeps its `written` and `loadStrokes` and passes them through; its
  tap becomes `if (await runStep(...) case final d? when mounted) setState(() => _done = d);`.
- [ ] **Step 4: Run everything.** Format, analyze, full test run. Expected: all pass.

### Task 2: The node path

**Files:**
- Modify: `lib/features/learn/learn_screen.dart` (replace `_GoalCard` and the `ListView` children with the path)
- Test: `test/learn_screen_test.dart`

**Interfaces:**
- Consumes: `nextStep`, `runStep` (Task 1); `stepOpen`, `doneIn`, `GoalScreen` as today.

- [ ] **Step 1: Write the failing tests** in `test/learn_screen_test.dart`, pumping `LearnScreen(progress: p,
  loadData: ...)` with the real N5 data and its first 3 goals unless stated. Seed progress with
  `await p.complete(id, 1)` before pumping. Wrap the existing pump in a helper so all tests share it.
  - `the path shows a node per goal with its state`: goal 1 fully done, goal 2's vocab done. Expect semantics labels
    `'Introduce yourself, 6 of 6, reached'`, `'Your family, 1 of 6'`, `'What is this?, 0 of 6'`; goal 2 shows the
    star icon (current) and goal 1 a check icon; no star on goals 1 and 3.
  - `Start opens the goal's next lesson`: nothing done; tap the `Your family` node; expect `'Next: Words · 0/6'` and
    `'Start'`; tap Start; expect `VocabLessonScreen`.
  - `See all steps opens the goal screen`: tap a node, tap `'See all steps'`, expect `GoalScreen`.
  - `a reached goal offers Review`: goal 1 fully done; tap its node; expect `'Review'`, no `'Start'`; tap it, expect
    `GoalScreen`.
  - `leaving a lesson unfinished changes nothing`: tap goal 1, Start, then `Navigator.pop` the lesson
    (`tester.pageBack()`); expect the card gone and the label still `'Introduce yourself, 0 of 6'`.
  - `with every goal reached no node is current`: all 3 goals fully done; expect no star icon and no exception.
  - `a long title fits beside its node on a narrow screen`: `tester.view.physicalSize = Size(320, 700)`,
    `devicePixelRatio = 1`; a goal titled `'A very long goal title that keeps going and going'`; expect
    `tester.takeException()` null.
  - The existing header test stays as it is.
- [ ] **Step 2: Run them.** `flutter test test/learn_screen_test.dart`. Expected: the new tests fail (no node labels,
  no card); the header test passes.
- [ ] **Step 3: Build the path.**
  - `ListView.builder` over a flat list of items: a header per level (the existing `_LevelHeader`) and a node row per
    goal. Every node row has the same fixed height, and so does every header, so the scroll offset of the current node
    is computed and set with `ScrollController(initialScrollOffset: ...)` after `_load` (centre it in the viewport;
    0 when no node is current). Exact heights are the builder's call.
  - A row places its node at horizontal alignment `[0, -0.55, 0, 0.55][i % 4]`, `i` the goal's index within its
    level, with the title beside it on the side with more room (max 2 lines, ellipsis). A `CustomPaint` behind draws
    the dotted segment from the previous node's centre to this one's (none for a level's first goal).
  - Node state: reached = every step done; current = the first goal in the whole path that is not reached; started =
    some step done; fresh = none. Reached: filled circle, check icon. Current: larger white circle with a star in the
    level colour and a ring (`done / steps`). Started: white circle with the ring. Fresh: white circle, lavender
    outline, the goal's 1-based number within its level.
  - `_openGoal` (a goal id or null) holds the one open card, shown under its node in that row. Tapping a node toggles
    it; tapping elsewhere on the path closes it. Start: on a reached goal, `Review` opens `GoalScreen` (today's
    `_open`); otherwise `runStep` with `nextStep(...)`, then close the card and set `_done` from the result if not
    null. See all steps: close the card, `_open(goal)`.
- [ ] **Step 4: Run everything.** Format, analyze, full test run. Expected: all pass.
- [ ] **Step 5: See it on the emulator.** `flutter build apk --debug`,
  `adb install -r build/app/outputs/flutter-apk/app-debug.apk`, `adb shell am force-stop com.kotobana.kotobana`,
  `adb shell monkey -p com.kotobana.kotobana -c android.intent.category.LAUNCHER 1`, wait ~14 s, open Learn.
  Check: the path opens scrolled to the current node; the zig-zag and dotted line read clearly at N5 and N4; a node's
  card opens and Start enters the lesson; scrolling to N4 is smooth. Report with screenshots.
