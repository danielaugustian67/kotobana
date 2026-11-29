# Learn tab as a node path — design (short)

**Why:** the Learn tab's list of goal cards looks plain. The user wants it to feel like a journey, with nodes as in
Duolingo-style apps (own look, not a copy of any app's art).

**Goal:** the Learn tab shows each goal as a round node on a winding zig-zag path, level by level. Tapping a node opens
a small card with Start, which goes straight into the goal's next lesson.

**Non-goals:** no goal locking (every node can be tapped, as today). No change to goal data, step ids, saved progress
or the lessons themselves. No XP, streaks or animations beyond a tap press.

**Anti-goals:** a Learn tab that stalls with ~400 goals; losing saved progress; a path where a node's title can't be
read.

## Approaches (picked: C)

- A. Node = goal, tap opens the goal screen. Smallest change, but the goal itself is still a list.
- B. Node = step (~2,400 nodes), tap opens the lesson. Closest to Duolingo; very long path, goal screen unused.
- **C. Node = goal with a progress ring; tap shows a card with Start (next step) and "See all steps".** Feels like a
  path, keeps the path at ~400 nodes, keeps `goalSteps`, `stepOpen` and the goal screen. Picked by the user.

Locking: the user picked **no locking**. Style: the user picked **zig-zag circles** (mockup A,
`.superpowers/brainstorm/1870-1795859431/content/node-style.html`).

## Design

- **Path:** per level, the existing `_LevelHeader` (N5 Everyday life …), then that level's goals as nodes. Nodes
  alternate across the width in a zig-zag (centre, left, centre, right …) joined by a dotted line in the lavender
  `AppColors.lavender`. The goal title sits beside each node, up to 2 lines.
- **Node states**, in the level's colour (`levelColor`):
  - reached (every step done): filled circle with a check;
  - current (the first goal of the whole path that isn't reached): bigger, white with a star, and a ring showing
    done/steps;
  - started but not current: white with the ring;
  - not started: white with a lavender outline and the goal's number in the level.
- **Tap a node:** a card under it with the title, "Next: <step title> · done/steps", a **Start** button and
  **See all steps**. Start opens the next open step (`stepOpen`), or the check when only it is left; on a reached
  goal it reads "Review" and opens the goal screen. See all steps opens today's `GoalScreen`. Tapping elsewhere closes
  the card. Only one card is open at a time.
- **After a lesson** the path reloads progress, as it does now after the goal screen.
- **On open** the path scrolls so the current node is in view.
- **Accessibility:** each node is a button with the label "<title>, <done> of <steps>[, reached]"; the card's buttons
  are real buttons.

## Builder's calls (mine, stated so they can be checked)

- Lesson launching moves out of `_GoalScreenState._start` into one shared function both screens call, so Start on the
  path and a step on the goal screen run the same code (kanji practice, quiz pass mark, progress save).
- The list is built lazily (`ListView.builder`) with fixed-height rows, so ~400 nodes stay smooth; the dotted line is
  drawn per row.
- Tests: a widget test that the path shows a node per goal with the right states and that Start opens the next
  lesson; the existing Learn tab header test keeps passing.
