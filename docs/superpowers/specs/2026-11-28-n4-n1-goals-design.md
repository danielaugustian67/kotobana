# N4–N1 Goals — design

## Intent
N5 now has 51 "can do" goals that together teach every N5 word, pattern and kanji (see
`2026-11-28-n5-goals-design.md`). The user wants the same for N4, N3, N2 and N1, all in one go, so that finishing the
Learning Path covers the whole JLPT range. They picked goals that grow with the level (approach B below).

## Goals
- Every level N4–N1 gets its own goals, built exactly like N5's: Words → Kanji → Patterns → Listen → Speak → Goal
  check, one theme and one "can do" line per goal, 10 sentences per goal.
- Each level's goals teach every word of that level in vocab.json, every pattern of that level's grammar file and every
  kanji of that level in kanji.json, each exactly once.
- Goals grow with the level: N4 ~14 words per goal, N3 and N2 ~20, N1 ~28.
- Each level ships on its own: the app loads whichever goal and grammar files exist, so a level is usable as soon as
  its files are in.

## Non-goals
- Placement for learners who already know a level, and the level exam (still open, later). Every level's goals stay
  open, as today; nothing is locked behind a lower level.
- The Home screen cards (their counts are a fixed N5 mock-up today).
- Reading passages (reading_n4–n1.json already exist and are not touched).
- Rewriting N5, except where a shared code path must now handle several levels.

## Anti-goals
- Losing N5 progress: N5 goal ids, contents and the Learn screen's N5 section stay as they are.
- Teaching a word at two levels. vocab.json lists ~70 word|reading pairs at two levels (e.g. いつも at N5 and N3):
  each is taught once, at its lowest level, and dropped from the higher one.
- Teaching junk. Rows with an empty meaning (16 at N3, 20 at N2, 10 at N1, such as the fragment いっていらっし) are
  not words and are not taught.
- A grammar point or sentence that is wrong Japanese. Every pattern gets a note on use, and every sentence is checked
  by the same rules as N5 (furigana, romaji chunks, unique English, 10 per goal).

## Approaches
- **A. Same size as N5 (~14 words per goal).** About 560 goals and 5,600 sentences; a very long Learn list. Not
  picked.
- **B. Goals grow with the level (picked).** N4 ~46 goals, N3 ~90, N2 ~90, N1 ~125: about 350 goals and 3,500
  sentences. Upper-level learners take in more words per sitting, and the list stays shorter.
- **C. Upper levels as word packs without sentences.** Fastest, but goals without an aim are what the user asked to
  avoid. Not picked.

## Design

### Size

| Level | Words to teach (approx.) | Patterns (approx.) | Kanji | Words per goal | Goals (approx.) | Kanji per goal |
|---|---|---|---|---|---|---|
| N4 | 640 | 100 | 166 | ~14 | ~46 | ~4 |
| N3 | 1,770 | 130 | 367 | ~20 | ~90 | ~4 |
| N2 | 1,790 | 150 | 367 | ~20 | ~90 | ~4 |
| N1 | 3,450 | 130 | 1,232 | ~28 | ~125 | ~10 |

Word counts are distinct word|reading pairs with a meaning, minus pairs already taught at a lower level. The exact
numbers come out of each level's coverage test.

### Order of work
One level at a time, easiest first: N4, then N3, N2, N1. For each level:
1. Write `assets/data/grammar_n<L>.json`: the level's patterns, in the same format as grammar_n5.json (id, pattern,
   romaji, meaning, form, note, 3 examples with word glosses, and a blank exercise). Original example sentences only.
   This also fills the Grammar, Listening and Speaking tabs for that level, which already read every grammar file.
2. Draft the level's goal list: theme, title, can-do line, words, patterns and kanji per goal, checked by a coverage
   script before any sentence is written.
3. Write the sentences in batches of about 10 goals, each batch passing the goal tests before the next.
4. The level's coverage test turns green, and the level is done.

### Goal content rules (all levels)
- 10 sentences per goal; each of the goal's patterns appears in at least 2; each sentence uses at least one of the
  goal's words.
- Sentences may use any word or pattern from this goal, an earlier goal of this level, or any lower level, plus names.
- Polite です/ます form through N4; N3 and up may also use plain form where it is natural, as long as the romaji follows
  the same style as N5 (particles wa/e/o, long vowels ou/ee).
- 2–4 chunks per sentence, every kanji with furigana, ja and romaji chunks matching one to one.
- Kanji: each has a meaning from kanjidic2 (first one or two senses, lowercase, `; `) and exactly 2 example words
  containing it, the first one quizzed. Example words default to the kanji's own examples in kanji.json, replaced by
  hand where those are rare or read irregularly.
- Ids are `goal-n<L>-<kebab-title>`; titles are unique within a level.

### Data
- `assets/data/path_n4.json` … `path_n1.json`, same format as path_n5.json.
- `assets/data/grammar_n4.json` … `grammar_n1.json`, same format as grammar_n5.json. Pattern ids are unique across all
  levels.

### Code changes
- `PathGoal.load()` loads every `path_n<L>.json` that exists, N5 → N1, skipping missing files, like
  `GrammarPoint.loadAll()`.
- The Learn screen shows a level header before each level's goals: N5 "Everyday life", N4 "Getting around",
  N3 "Living in Japan", N2 "Work and the news", N1 "Fluent" (titles are my call).
- `goalSteps` resolves a `word|reading` token only within the goal's level (today it matches any level), so an N4
  goal never picks up an N5 row.
- The coverage test runs for every level that has a goal file, and drops pairs already taught at a lower level.
- The hints test covers every level's goals.

### Tests
- Per level: `goalProblems` is empty, and the coverage test passes (every word, pattern and kanji exactly once).
- Grammar files pass the existing grammar data checks (`grammarProblems`) for every level.
- One test that an N4 `word|reading` token resolves to the N4 row, not an N5 one.

## Left to the builder
- Themes, titles, can-do lines and the order of goals within each level.
- The exact pattern list per level, as long as it matches common JLPT lists for that level.
- Which kanji go in which goal (by theme where possible).

## Calls I made (check these)
- Pattern counts per level (~100 / 130 / 150 / 130) follow common JLPT lists; the real list may differ by ±20%.
- A word listed at two levels is taught at the lower one only.
- Level header titles on the Learn screen.
- N3 and up may use plain form in sentences.
- Kanji example words default to kanji.json's own examples.
- Size of the work: roughly 510 grammar points (1,530 examples) and 3,500 goal sentences. This takes many working
  sessions; the ledger keeps the place between them, and each finished level is usable on its own.
