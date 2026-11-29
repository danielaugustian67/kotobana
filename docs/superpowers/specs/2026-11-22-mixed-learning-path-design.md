# Mixed Learning Path — design

## Intent
The Learn tab is a kanji-only path today. The user wants one path that mixes every skill — kanji, vocabulary,
grammar, listening, speaking (and reading) — level by level N5 → N1, with a quiz per unit whose questions differ from
unit to unit. It should feel like one course instead of five separate menus.

## Goals
- Each unit holds about 7 existing lessons of mixed skills, then a unit quiz, then the treasure chest.
- Units go N5 → N1; a unit never mixes levels.
- The quiz asks only about what that unit taught, so no two units share questions; the order is random each try.
- Finishing a lesson in the path counts in its skill menu (and Home), and the other way round.

## Non-goals
- Grammar, listening and speaking content for N4–N1 (separate work, level by level, later).
- Theme-grouped units (vocab that uses the unit's kanji). Rejected as approach B.
- Changing the skill menus or their lesson screens.

## Anti-goals
- Losing kanji path progress learners already have.
- A unit so long it never feels finished.

## Approaches
- **A. Interleave the existing lessons (picked by the user).** Each skill's lessons of a level are spread evenly
  across that level's units, in order. Reuses every lesson screen and lesson id, so progress is shared with the
  skill menus. A unit's vocab is not themed to its kanji.
- **B. Themed units.** Regroup content so a unit's vocab and sentences use its kanji and patterns. More coherent, but
  needs new grouping, new ids and progress separate from the menus; about 2–3× the work. Not picked.

## Design
**Units.** Per level, take the level's lessons of each skill in this order: kanji (5 kanji), vocab (10 words),
grammar (4 patterns), listening (10 sentences), speaking (10 sentences), reading (1 passage). Unit count =
ceil(level lessons / 7). Skill lesson *j* of *n* goes to unit floor(j × units / n), so each skill is spread evenly
and stays in its own order. Inside a unit, lessons follow the skill order above, then the quiz, then the chest.
N5 ≈ 26 units. N4–N1 have no grammar/listening/speaking yet, so their units hold kanji, vocab and reading; when
`grammar_n4.json` etc. land, those lessons slot in automatically (units regroup, saved progress is by lesson id so
nothing is lost). Whole path ≈ 210 units, built lazily like today.

**Opening a lesson.** Each node opens the skill's existing lesson screen with the same arguments its menu uses
(level pools for distractors). The popped score is saved with that skill's `VocabProgress(kind: …)`. Kanji lessons
use `KanjiLessonScreen` and `KanjiProgress` as today.

**Ids and progress.** Skill lessons keep their ids (`vocab-n5-l3`, `grammar-n5-l2`, …). Kanji lessons become
`kanji-n5-l7` (the 7th kanji lesson of N5). Quiz and chest ids are `path-n5-u3-quiz` / `path-n5-u3-chest`, stored in
`KanjiProgress` with the kanji lessons. One-time migration on load: an old `n5-u2-l3` becomes
`kanji-n5-l((2-1)×4+3)`; old review and chest ids are dropped (they gate nothing).

**Unlocking.** As today: lessons unlock in path order, the first unfinished one is current. A lesson counts as done
when its result exists (any score), as in the menus. The quiz opens when the unit's lessons are done; the chest
opens when the quiz is passed.

**Unit quiz.** A new screen with 10 multiple-choice questions, each 4 options, built from the unit's content only:
- vocab: see the word → pick its meaning (distractors: same level's words)
- kanji: see an example word → pick its reading (distractors: other example readings of the level)
- grammar / listening: hear the sentence (TTS, replay button) → pick its English (distractors: same level's sentences)
Questions are split across the unit's skills as evenly as the unit allows, drawn at random each try. Pass at 70%;
below that the learner can retry and the quiz stays open. Speaking and reading are practised in their lessons, not
quizzed.

**Screen.** Same pixel-island path. Nodes show the skill's icon; the bubble names the skill and lesson
("Vocabulary · Lesson 9 · 10 words"). Header shows lessons done / total lessons.

## Constraints
- Flutter app, local progress in secure storage plus the existing sync for skill kinds.
- No new dependencies.

## Left to the builder
- Node icons and bubble wording per skill.
- Exact split of the 10 quiz questions when a unit has fewer than 10 items of a kind.
- Learn header layout.
