# Dictionary in the Review tab — design

Status: draft for approval · 2026-11-29

## Intent

Bring the old app's (Previous-app, "Nihondx") offline Japanese dictionary into Kotobana, inside the Review tab, so a
learner can look up any word, see everything about it, and send it straight into practice (🔖 Forgotten words) or
keep it (☆ Collection). Motivation features for Profile (streak, XP, hanko, stats, reminders) are a separate design,
done after this one.

## Goals

- Offline search, results in under 100 ms on a mid-range phone, from the first launch.
- Search by kanji, kana, romaji (typed romaji becomes kana; Hepburn and Kunrei), or English meaning.
- Word detail page: headword + reading, JLPT badge, "common" tag, part of speech per sense, every sense numbered,
  conjugation table for verbs and adjectives, other written forms, kanji in the word with their JLPT level, long-press
  to copy, 🔊 speak, 🔖 Forgotten, ☆ Collection.
- Search history, Word of the Day, browse by JLPT level, browse by topic.
- Collection (☆): words kept without quizzing, synced across devices.

## Non-goals

- Indonesian meanings: the curated translations folder (`content/translations/id`) the old pipeline needs is gone.
  English only. (User's call.)
- Korean dictionary, the old content.db (kana/courses), conjugation drills (only the table was asked for).
- SM-2 scheduling: Forgotten words keeps its own "right twice on two days" rule.

## Anti-goals

- A dictionary that needs the internet to search.
- Two lists that behave the same: 🔖 and ☆ must stay different (🔖 = quizzed and leaves the list; ☆ = kept, never
  quizzed, never removed by itself).
- Slowing app start: the database unpacks once, in the background, and only the dictionary waits for it.

## Approaches

1. **Database bundled in the APK** — chosen. The old pipeline builds `dictionary.db`; it ships as `.gz` in assets
   and unpacks once on first launch (the old app's `db_installer` does exactly this, with a checksum). Search runs on
   the `sqlite3` package as in the old app. Works offline from install; most old code ports as is. Cost: APK grows by
   ~44 MB (accepted with option A, full JMdict).
2. Database downloaded on first use from the Go server: small APK, but needs hosting, a download screen and an
   "offline on first open" case. Not chosen.
3. Search through the server: online only, which breaks the offline goal. Dropped.

## Decisions

### Data
- Rebuild `dictionary.db` with `Previous-app/data_pipeline`, Japanese–English steps only: download JMdict_e +
  JLPT lists, parse, merge JLPT, derived columns, indexes (B-tree + FTS5 trigram + FTS5 unicode61), finalize, test &
  benchmark. Skip: Indonesian merge, redirects (no previous release), content.db, korean.db, fonts.
- The pipeline's output and a short README on rebuilding it live in Kotobana (`tool/dictionary/`), not in
  Previous-app.
- Word ids are JMdict entry ids (integers), the same ids the server's `user_bookmarks.word_id` expects.

### Code to port (from Previous-app, adapted to Kotobana's style: no Riverpod, no drift)
- `core/database/db_installer.dart`, `dictionary_db.dart` (+ `sqlite_platform_io.dart`), `core/text/romaji_to_kana.dart`,
  `normalize.dart`, `features/search/search_service.dart` (ranking included), `features/conjugation/conjugation.dart` +
  `conjugation_table.dart`, word detail layout.
- Kanji levels on the detail page come from Kotobana's own `kanji.json`; a kanji not in it shows without a level.
- 🔊 uses the app's existing `flutter_tts` setup.

### Review tab layout (top to bottom)
```
Review
[🔍 Search words… (romaji / kana / kanji / English)]
Forgotten words card            (exists)
Free practice [語][字][文]       (exists)
Word of the Day   朝 あさ · morning
Collection ☆ 12 ›
Browse by level  N5 N4 N3 N2 N1
Browse by topic  Introduce yourself · Your family · …
```
- Tapping the search box opens a search page: history while the box is empty, results as the user types.
- History: on the device only, newest first, at most 50, with "Clear". A search is saved when the user opens a result.
- Word of the Day: same word for everyone on the same local date, picked deterministically from common JLPT words.
- Browse by level: that level's JLPT words from the dictionary, each opening its detail page.
- Browse by topic: the old app's topics were Korean only, so topics are the Learning Path goals (title = goal title,
  words = the goal's words). Only goals of levels the app has.

### Collection (☆)
- Synced through the server's existing `/sync/user_bookmarks` (fields: id = UUIDv5 of the word id, word_id,
  label_snapshot ≤ 1024 bytes, created_at, client_updated_at, deleted_at). Same offline-first pattern as
  ForgottenWords: local store, pending queue, push then paged pull, last write wins by client_updated_at.
- Collection page: words newest first, each opening its detail page; ☆ on the detail page toggles.

### Forgotten words (🔖) from the dictionary
- 🔖 on the detail page marks the word with its first sense as the meaning (key stays `word|reading`).
- Practice must quiz words that are not in `vocab.json`: a forgotten card the level data does not have becomes a
  question from the card's own word, reading and meaning; distractors come from all levels. (Replaces the Task 5
  rule that disabled Practice for such cards.)

## Constraints
- Flutter 3.47 / Dart, formatter width 120, `flutter analyze` clean, tests for new logic.
- No server change: `user_bookmarks` and `user_srs_cards` already exist.
- Android first (the emulator is the check); iOS must still build.

## Left to the builder
- Exact search ranking tweaks, page transitions, empty/loading states, history row look.
- How Word of the Day hashes the date, as long as it is stable per date and the same for everyone.
- Unpack progress UI, as long as only the dictionary waits.
