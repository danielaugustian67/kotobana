# Vocabulary Lessons Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Home "Vocabulary" row opens a list of every JLPT vocabulary lesson (N5 → N1, all open); a lesson shows word cards with audio, then a 4-choice quiz; progress and best score are saved on the device and synced to the backend when signed in.

**Architecture:** A Python build script turns `dataset/JLPT_vocab_ALL.csv` + JMdict into `assets/data/vocab.json`. Pure Dart in `lib/features/vocab/` builds lessons and quizzes, stores progress (secure storage JSON) and syncs it through `AuthApi` to `/sync/user_lesson_progress`. Two screens: the lesson list and the lesson (cards → quiz → done).

**Tech Stack:** Flutter, `flutter_secure_storage` (existing), `http` (existing), new `uuid` and `flutter_tts`; Python 3 stdlib for the build script.

**Spec:** `docs/superpowers/specs/2026-11-21-vocabulary-lessons-design.md`

## Global Constraints

- UI copy in English. Meanings: English glosses from JMdict, first sense, at most 3, joined with `; `.
- 10 words a lesson, one level per lesson, levels in order 5, 4, 3, 2, 1. Lesson id `vocab-n<level>-l<n>` (n is 1-based within the level).
- Every lesson is open; the first lesson that is not done is marked *continue*.
- Quiz: one question per word, shuffled; alternating kinds `meaning` (word → pick meaning) and `audio` (hear → pick word); a word with an empty meaning always gets `audio`. 3 distractors from other words of the same level, never equal to the answer text. No pass mark; finishing the quiz makes the lesson done. Score = correct / questions (0–1).
- Merge rule (same as the backend): higher status rank (`done` 2 > `in_progress` 1 > `not_started` 0), then higher score (null = -1), then later `client_updated_at` wins. A retake never lowers the best score.
- Sync row id = UUIDv5 of `lesson:<lessonId>` in namespace `6f1c2b8e-4a7d-5c3e-9b21-0d4e8f7a6c51`.
- Sync only when a session token exists; guest and offline use local progress only. A failed push stays pending and is retried on the next open of the Vocabulary page.
- Credit line on the Vocabulary page: `Vocabulary data: JMdict © EDRDG, CC BY-SA 4.0`.
- Audio: `flutter_tts`, language `ja-JP`, speaks the reading (kana). Audio failure never breaks a lesson; the audio question then shows the reading as text.

## Review Focus

- Pull returns rows from another device with a lower score than local: local best score must stay (merge rule), and must not be re-pushed as lower.
- Push fails (offline, 5xx): result stays pending in storage across app restarts and is sent on the next open.
- Corrupt or missing local progress JSON: page still opens with empty progress.
- A lesson with fewer than 10 words (last lesson of a level): list, quiz and score display all use the real count.
- TTS throws (no plugin in tests, no Japanese voice): lesson and quiz still complete.

---

### Task 1: Vocabulary data, lessons and quiz builder

**Files:**
- Create: `tool/build_vocab_asset.py`, `assets/data/vocab.json` (generated), `lib/features/vocab/vocab_data.dart`
- Modify: `pubspec.yaml` (make sure `assets/data/` is listed)
- Test: `test/vocab_data_test.dart`

**Interfaces:**
- Produces:
  - `class VocabWord { final String word, reading, meaning; final int level; static List<VocabWord> parse(String json); static Future<List<VocabWord>> load(); }` (`meaning` is `''` when unknown)
  - `class VocabLesson { final String id; final int level, number; final List<VocabWord> words; }`
  - `List<VocabLesson> buildVocabLessons(List<VocabWord> all)`
  - `enum QuizKind { meaning, audio }`
  - `class QuizQuestion { final VocabWord word; final QuizKind kind; final List<String> options; final int answer; }` (options are meanings for `meaning`, words for `audio`)
  - `List<QuizQuestion> buildQuiz(VocabLesson lesson, List<VocabWord> levelWords, math.Random random)`

- [ ] **Step 1: Write `tool/build_vocab_asset.py`.** Download `http://ftp.edrdg.org/pub/Nihongo/JMdict_e.gz` into `dataset/` if missing (git-ignored zone, like the kanjivg zip), stream-parse with `iterparse`, index entries by `(keb, reb)` and by `reb` for kana-only entries, prefer entries with `ke_pri`/`re_pri`. Match each CSV row: word with kanji → `(Kanji, Reading)`; kana word (`Kanji == Reading`) → reb. Output rows `[word, reading, level, meaning]`, levels 5→1, dataset order within a level. Print total and unmatched count. Assert row count == CSV row count.
- [ ] **Step 2: Run it.** `python -I tool/build_vocab_asset.py` → Expected: `8505 words, <n> without meaning -> .../assets/data/vocab.json`, unmatched well under 10%; spot-check `会う` → contains `to meet`.
- [ ] **Step 3: Write failing tests** in `test/vocab_data_test.dart`:
  - `parse` reads `[["会う","あう",5,"to meet"]]` into one word.
  - `buildVocabLessons` on 23 N5 words + 3 N4 words → ids `vocab-n5-l1..l3`, `vocab-n4-l1`; sizes `[10, 10, 3, 3]`; no lesson mixes levels; every word exactly once.
  - `buildQuiz` with `Random(1)`: one question per lesson word; each question has 4 distinct options; `options[answer]` is the word's meaning (meaning kind) or word (audio kind); kinds alternate; a word with `meaning == ''` gets `QuizKind.audio`; no distractor equals the answer.
- [ ] **Step 4: Run** `flutter test test/vocab_data_test.dart` → Expected: FAIL (file `vocab_data.dart` missing).
- [ ] **Step 5: Implement `vocab_data.dart`** to the interfaces above.
- [ ] **Step 6: Run** `flutter test test/vocab_data_test.dart` → Expected: PASS. Also a one-off test case loading the real asset: N5 has 700 words, 70 lessons.

### Task 2: Progress store and sync

**Files:**
- Create: `lib/features/vocab/vocab_progress.dart`
- Modify: `lib/core/api/auth_api.dart` (authed request), `pubspec.yaml` (`uuid`)
- Test: `test/vocab_progress_test.dart`

**Interfaces:**
- Consumes: nothing from Task 1 except lesson ids (strings).
- Produces:
  - In `AuthApi`: `Future<Object?> request(String method, String path, {Object? json})`: uses the saved token, throws `AuthException('unauthorized')` when there is none; `_send` returns the decoded JSON as `Object?` (pull answers are arrays).
  - `class LessonResult { final String status; final double? score; final DateTime? completedAt; final DateTime updatedAt; bool beats(LessonResult other); }`
  - `class VocabProgress { VocabProgress({FlutterSecureStorage? storage, AuthApi? api}); Future<Map<String, LessonResult>> load(); Future<Map<String, LessonResult>> complete(String lessonId, double score); Future<Map<String, LessonResult>> sync(); }`
  - `String lessonRowId(String lessonId)` (UUIDv5, see Global Constraints)

- [ ] **Step 1: Write failing tests** with `FlutterSecureStorage.setMockInitialValues({})` and `MockClient`:
  - `complete` stores done + score; a second `complete` with a lower score keeps the higher one; a higher score replaces it.
  - `lessonRowId('vocab-n5-l1')` equals the value from the old app's `naturalId('lesson:vocab-n5-l1')` (compute once with the `uuid` package, hard-code it in the test).
  - `sync` with a token: pushes pending rows to `POST /sync/user_lesson_progress` as `{"rows":[{id, lesson_id, status, score, completed_at, client_updated_at}]}` and clears pending; pulls `GET /sync/user_lesson_progress` with `since` = newest pulled `updated_at` minus 5 minutes, follows `offset` while a page has 1000 rows, merges with `beats`.
  - Pulled row with lower score than local does not overwrite local.
  - Push answering 500 or throwing: row stays pending after a new `VocabProgress` is created on the same storage.
  - No token: `sync` makes no request and returns local progress.
  - Storage holding invalid JSON: `load` returns `{}`.
- [ ] **Step 2: Run** `flutter test test/vocab_progress_test.dart` → Expected: FAIL (missing file).
- [ ] **Step 3: Implement** `AuthApi.request` and `vocab_progress.dart`. Storage key `vocab_progress` holds `{"lessons": {id: {...}}, "pending": [ids], "since": iso|null}`.
- [ ] **Step 4: Run** `flutter test test/vocab_progress_test.dart test/auth_api_test.dart` → Expected: PASS.

### Task 3: Lesson screen (cards, audio, quiz, done)

**Files:**
- Create: `lib/features/vocab/vocab_lesson_screen.dart`
- Modify: `pubspec.yaml` (`flutter_tts`)
- Test: `test/vocab_lesson_test.dart`

**Interfaces:**
- Consumes: `VocabLesson`, `QuizQuestion`, `buildQuiz` (Task 1).
- Produces: `VocabLessonScreen({required VocabLesson lesson, required List<VocabWord> levelWords, Future<void> Function(String reading)? speak, math.Random? random})`; pops `double` score when finished, `null` when closed. Default `speak` uses `FlutterTts` (`ja-JP`), errors swallowed.

- [ ] **Step 1: Write failing widget test:** lesson of 3 words, injected `speak` recording calls, `Random(1)`. Cards show word, reading, meaning; tapping the speaker calls `speak(reading)`. After the last card, quiz questions appear; answer the first right and the rest wrong → correct option highlighted after a wrong answer; done page shows `1/3`; `Done` pops `1/3` as score. Closing with the X pops `null`. A `speak` that throws does not stop the flow.
- [ ] **Step 2: Run** `flutter test test/vocab_lesson_test.dart` → Expected: FAIL.
- [ ] **Step 3: Implement** following `KanjiLessonScreen` (progress bar over cards + questions, `Pressable` filled button, `levelColor`, `AppColors`). Audio question autoplays on show and has a replay button; if `speak` threw for this lesson, it also shows the reading.
- [ ] **Step 4: Run** `flutter test test/vocab_lesson_test.dart` → Expected: PASS.

### Task 4: Vocabulary page and Home wiring

**Files:**
- Create: `lib/features/vocab/vocabulary_screen.dart`
- Modify: `lib/features/home/home_screen.dart` (Vocabulary row opens the page, real N5 progress, `api` param), `lib/main.dart` (pass `api` to `HomeScreen`)
- Test: `test/vocabulary_screen_test.dart`, `test/widget_test.dart`

**Interfaces:**
- Consumes: Tasks 1–3.
- Produces: `VocabularyScreen({VocabProgress? progress, Future<List<VocabWord>> Function() loadWords = VocabWord.load})`; `HomeScreen({..., AuthApi? api})`.

- [ ] **Step 1: Write failing widget tests:**
  - Page with 23 injected words: header `0 / 23 words learned`, level headers, `Lesson 1` shows its first words and `continue`; every lesson tappable (open); credit line present after scrolling.
  - Finish lesson 1 through the screen (answers via the quiz) → row shows score `x/10` and `done`, header `10 / 23 words learned`, lesson 2 becomes `continue`.
  - Home: tapping `Vocabulary` opens the Vocabulary page (no "Coming soon"); the row shows the real N5 count (`0` done with empty progress) instead of `120`.
- [ ] **Step 2: Run** `flutter test test/vocabulary_screen_test.dart test/widget_test.dart` → Expected: FAIL.
- [ ] **Step 3: Implement** the page (lazy `ListView.builder`, sakura style from `home_screen.dart`), calling `progress.sync()` on open (falls back to `load()` on error) and `progress.complete` + `sync` after a lesson. Home loads N5 progress on start and after returning from the page; pass `widget.api` into `VocabProgress`.
- [ ] **Step 4: Run** `flutter analyze` and `flutter test` → Expected: `No issues found!`, all tests pass.
