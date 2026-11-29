# Review tab and forgotten words (design)

## Intent

The Review tab (bottom nav, today a "Coming soon" placeholder) becomes a place for **free practice at any time**.
There is no daily quota and no "due today" pressure. The user practises what they have already learned and works
down a personal list of **forgotten words** until they know them again. The user's words: the forgotten list "is
saved in Review", and they want to be able to "pick the words in the learning path".

Success means the list fills with the words the user actually struggles with, it empties as they practise, and
nothing in it is lost on a new phone.

## Goals

- **Forgotten words list.** Words get in two ways:
  - **by hand** (the user's request): a 🔖 toggle on each word card in a vocabulary lesson, which includes the
    Learning Path's *Words* step, and on that lesson's result page;
  - **automatically** (my proposal, which the user accepted): every word answered wrong in a vocabulary quiz, in the
    goal check, or in a Review quiz.
- **A word leaves the list** after 2 right answers in Review on 2 different local days, or when the user removes it.
- **The Review tab:**
  - the forgotten words card at the top, with its count, **Practice** and **See list** (the list shows each word
    with a remove button);
  - below it, free practice for Vocabulary, Kanji and Grammar, each showing how many items have been learned.
- **Each practice is a short quiz** of 10 questions, or fewer if fewer items exist. A quiz draws only on material
  already finished, whether in the Learning Path or in the skill menus on Home.
- **The quiz result page** lists the quiz's words with the 🔖 toggle. Words answered wrong are already marked.
- **The list syncs per account** like lesson progress. Guests keep it on the device.

## Non-goals

- No scheduling (SRS due dates or daily review). The user chose "free practice at any time".
- Kanji and grammar are not tracked as "forgotten" in v1. Only words go on the list, though the storage allows kanji
  and grammar later.
- No streaks or XP.
- Listening, Speaking and Reading are not Review categories.

## Anti-goals

- The list must never fill up with noise the user can't clear. Every entry can be removed by hand.
- Review must not lock anything or nag.
- A word the user forgets again after mastering it must be able to come back onto the list, including across devices.

## Approaches

- **A. Reuse the server's existing `user_srs_cards` table and its sync endpoint (`/sync/user_srs_cards`). Picked by
  the user.**
  - The server needs no change.
  - The list syncs across phones.
  - The same table can hold kanji and grammar later.
  - Cost: a new client store with sync, following `VocabProgress`.
- **B. Device-only storage.** Fastest to build, but the list is lost on a new phone and would have to move to A
  later. Rejected.
- **Dropped:**
  - Piggybacking on `user_lesson_progress`. Its "most advanced status wins" merge would stop a mastered word from
    ever coming back.
  - Porting the old app's SRS engine. Too heavy for free practice.
  - `user_bookmarks`. It keys on an integer `word_id`, and words in this app have no integer id.

## Design decisions

### Storage: `ForgottenWords` store

- **One card per word.**
  - `card_type: 'word'`.
  - `item_id: '<word>|<reading>'`. A word appearing under two levels in vocab.json is the same word; I checked:
    duplicates share their meaning.
  - `label_snapshot`: the meaning.
  - `direction`: the default.
- **Row id** is a uuid v5 of `'card:word:<item_id>'` in the app namespace, like `lessonRowId`. Two devices
  therefore write the same row.
- **States:**
  - On the list: `state: 'relearning'`, `deleted_at: null`.
  - Off the list (mastered or removed): `deleted_at` is set.
- **Counters:**
  - `reps`: the total number of right answers in Review. It never resets.
  - `lapses`: the number of times the word went (back) onto the list.
  - `interval_days`: the current streak of right answers on distinct days (0, 1 or 2).
  - `due_at`: the time of the last streak-counted right answer, used for the "different day" check. It is not a
    schedule.
- **Merge.** The server keeps the row with the higher `(reps, client_updated_at)`. Re-forgetting keeps `reps` and
  bumps `client_updated_at`, so it wins over the older "removed" row.
- **Events:**
  - **Wrong answer anywhere, or a 🔖 mark:** the word goes onto or stays on the list, the streak goes to 0, and
    `lapses` goes up by 1 if it was off the list.
  - **Right answer in Review:**
    - `reps` goes up by 1.
    - The streak goes up by 1 only if the last counted right answer was on an earlier local day.
    - When the streak reaches 2, `deleted_at` is set.
  - **Unmark or remove:** `deleted_at` is set.
- **Sync** works like `VocabProgress`:
  - the store is local first, with a per-account key;
  - pending rows are pushed;
  - newer rows are pulled;
  - offline, everything keeps working locally.

### Where words get marked

- **`VocabLessonScreen`** (also used by the Learning Path's *Words* step):
  - a 🔖 toggle on each word card;
  - wrong quiz picks are recorded;
  - the result page lists the lesson's words with toggles.
- **`GoalCheckScreen`:** a wrong answer to a question about a word records that word. Kanji and grammar questions are
  not recorded.
- **Review quizzes:** wrong answers are recorded and right answers are counted as above. The result page lists the
  words with toggles.

### The Review tab

- **Forgotten words card:** the count, **Practice** (disabled when the list is empty), and **See list**.
- **Three category tiles:** Vocabulary, Kanji and Grammar, each with a learned count.
  - A tile with nothing learned is greyed out and reads "Nothing learned yet".
- **What counts as learned:**
  - **words:** those in finished vocabulary lessons, plus those in finished Learning Path *Words* steps;
  - **kanji:** those in finished Learning Path kanji steps, plus those written in the Kanji menu (`WrittenKanji`);
  - **grammar patterns:** those in finished grammar lessons, plus those in finished Learning Path grammar steps.
- **Quizzes** reuse the existing question builders and screens:
  - words use the vocab question kinds;
  - kanji use `buildKanjiQuiz`-style meaning or reading picks;
  - grammar uses the grammar question kinds.
  - Distractors come from the item's level.
- **UI copy is English**, matching the rest of the app: "Forgotten words", "Practice", "See list", "Nothing learned
  yet".

## Builder's calls (mine, stated so they can be checked)

- The exit rule (2 right answers on different days).
- Quiz length 10. Forgotten words are drawn at random from the list.
- Auto-marking from wrong answers.
- The English copy.
- Only words are tracked as forgotten.

## Left to the builder

- Exact layouts within the sketch:
  ```
  Review
  ┌──────────────────────────────┐
  │ 🔖 Forgotten words      12   │
  │ [ Practice ]      See list > │
  └──────────────────────────────┘
  Free practice
  [ 語 Vocabulary 30 ] [ 字 Kanji 7 ] [ 文 Grammar 4 ]
  ```
- Whether the Review quiz is a new screen or a quiz-only mode of the existing ones.
- How "learned" sets are computed and shared with Home's counters.
