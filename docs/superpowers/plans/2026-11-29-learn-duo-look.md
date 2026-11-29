# Learn Path Duolingo Look Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Restyle the Learn tab's node path to the Duolingo look in the spec. UI only.

**Architecture:** Only `lib/features/learn/learn_screen.dart` and its test change. One reusable `_Bump` widget (a 3D
press-to-sink surface) draws both the nodes and the card's button.

**Spec:** docs/superpowers/specs/2026-11-29-learn-duo-look-design.md

## Global Constraints

- No change to data, progress, step logic, `runStep`, `nextStep`, GoalScreen or the node semantics label
  (`'<title>, <done> of <steps>[, reached]'`).
- UI copy: `'LEVEL N<level>'` over the level title; `'START'` / `'REVIEW'`; `'See all steps'`;
  `'Next: <step> · <done>/<steps>'`.
- No new dependencies. Format, analyze, full suite, and an emulator check with screenshots.

## Review Focus

1. The bobbing START bubble must stop on its own. If it doesn't, `pumpAndSettle` times out. Covered by every widget
   test in the file.
2. A long title in the card at 320 dp: there must be no overflow. Covered by the existing narrow-screen test.
3. A screen reader must find no unlabelled tap target, even with a card open. Extend the existing semantics test to
   open a card first.

---

### Task 1: Duolingo-style path

**Files:** Modify `lib/features/learn/learn_screen.dart`, `test/learn_screen_test.dart`.

- [ ] **Step 1: Update and add tests (RED).**
  - Change the card copy in the tests to `'START'` / `'REVIEW'`.
  - Header test: also expect `find.text('LEVEL N5')`.
  - New test `the current node carries a START bubble and titles stay off the path`: with nothing done, expect one
    `'START'` text before any tap, and `find.text('Your family')` finds nothing until its node is tapped.
  - Semantics test: run it with goal 2's card open too.
- [ ] **Step 2: Run** `flutter test test/learn_screen_test.dart`. Expected: the copy, banner and bubble tests fail.
- [ ] **Step 3: Implement** per the spec.
  - Snake alignments: `[0, -0.35, -0.6, -0.35, 0, 0.35, 0.6, 0.35]`.
  - Fixed row and banner heights are kept, so the initial scroll offset still works.
  - The bubble uses `AnimationController.repeat(reverse: true, count: 4)`, and no animation when
    `MediaQuery.disableAnimationsOf`.
- [ ] **Step 4:** Format, analyze, full suite, then an emulator check with screenshots.
