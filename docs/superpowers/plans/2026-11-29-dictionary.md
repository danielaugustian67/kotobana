# Dictionary in the Review tab — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An offline JMdict (English) dictionary inside the Review tab: search, word detail with conjugation, history,
Word of the Day, Collection (☆, synced), browse by level and by Learning Path topic, and 🔖 into Forgotten words.

**Architecture:** The old app's pipeline builds `dictionary.db`; it ships gzipped in assets and unpacks once on first
use. The old app's DB layer, romaji converter, search service and conjugator are ported into `lib/features/dictionary/`
without Riverpod/drift/l10n. New stores (`Collection`, `SearchHistory`) follow `ForgottenWords`' pattern.

**Tech Stack:** Flutter 3.47 / Dart, `sqlite3` (FTS5), `path_provider`, `path`, Python 3 pipeline.

**Spec:** `docs/superpowers/specs/2026-11-29-dictionary-design.md`

## Global Constraints

- English meanings only; no Korean, no Indonesian, no content.db, no conjugation drills.
- Search is offline and works from the first launch; only the dictionary waits for the unpack, never app start.
- 🔖 = Forgotten words (quizzed, leaves the list); ☆ = Collection (kept, never quizzed, never auto-removed).
- Collection syncs through the existing `/sync/user_bookmarks`; no server change.
- History: device only, newest first, max 50, "Clear"; saved when a result is opened.
- Word of the Day: same word for everyone on the same local date (old `wordOfTheDay(date)` with `yyyy-MM-dd`).
- Topics = Learning Path goals (title = goal title, words = the goal's words).
- `dart format -l 120 lib test`, `flutter analyze lib test` clean. Android is the check; iOS must still build.
- Project is not a git repo: no commit steps; the ledger is the record.

## Review Focus

1. Opening Review/search while the database is still unpacking (first launch): other sections render; search shows
   "Preparing dictionary…" and works once ready. → Task 8 test.
2. App killed mid-unpack: the half-written file is never opened; next launch unpacks again (checksum check). → Task 2 test.
3. Detail page for a kana-only, non-JLPT, non-conjugating word: those sections are hidden, nothing throws. → Task 5 test.
4. Search input that is FTS syntax (`"`, `*`, `-`, `OR`, only spaces): no exception, empty or sensible results. → Task 2 test.
5. A Learning Path topic word JMdict cannot find: shown as a plain row (no detail link), not a crash. → Task 8 test.

---

### Task 1: Build the dictionary data

**Files:**
- Create: `tool/dictionary/` (copy of `Previous-app/data_pipeline` scripts needed for the JP–EN dictionary only), `tool/dictionary/README.md`
- Create: `assets/db/dictionary.db.gz`, `assets/db/manifest.json`
- Modify: `pubspec.yaml` (assets: `- assets/db/`)

**Interfaces:**
- Produces: `tool/dictionary/output/dictionary.db` (used by Dart tests), `assets/db/dictionary.db.gz` + `assets/db/manifest.json` in the old format `{"dictionary.db": {"asset", "sha256", "size", "version"}}`.

- [ ] **Step 1:** Copy `build_all.py` + scripts; trim the step list to: download (JMdict_e + JLPT lists only), parse_jmdict, merge_jlpt, compute_derived, build_indexes, finalize, test_db, export_assets (dictionary.db only). Remove the Indonesian merge and its PySastrawi use; redirects, content.db, korean.db, fonts are dropped.
- [ ] **Step 2:** Run `python -I tool/dictionary/build_all.py`. Expected: `test_db` passes its checks and benchmark (< 100 ms queries); `assets/db/dictionary.db.gz` exists (~40–50 MB) and the manifest's sha256 matches the unpacked file.
- [ ] **Step 3:** README: how to rebuild, sources and licences (JMdict/EDRDG CC BY-SA, JLPT lists' licence), copied from the old README's data section.

### Task 2: Dictionary database and search

**Files:**
- Create: `lib/features/dictionary/db_installer.dart`, `dictionary_db.dart`, `romaji_to_kana.dart`, `normalize.dart`, `search_service.dart`, `open_dictionary.dart` (ported from `Previous-app/lib/core/database/` and `core/text/`, `features/search/search_service.dart`; Korean parts removed)
- Modify: `pubspec.yaml` (`sqlite3: ^3.7.0`, `path_provider: ^2.1.6`, `path`)
- Test: `test/dictionary/search_service_test.dart`, `test/dictionary/romaji_to_kana_test.dart`, `test/dictionary/db_installer_test.dart`

**Interfaces:**
- Produces:
  - `class DictionaryDb` — `factory DictionaryDb.open(String path)`, `WordEntry? entry(int id)`, `Map<int, WordBrief> briefs(Iterable<int> ids)`, `List<WordBrief> levelWords(int level, {int limit = 50, int offset = 0})`, `int levelCount(int level)`, `WordBrief? wordOfTheDay(String date)`, `int? idOf(String word, String reading)` (new: first entry whose forms include both), `void close()`. `WordEntry`, `WordSense`, `WordBrief` as in the old file.
  - `class SearchService(CommonDatabase db)` — `List<SearchHit> search(String query, {int limit = 50})` (old hiragana mode only).
  - `Future<DictionaryDb> openDictionary()` — one cached future: `DbInstaller(getApplicationSupportDirectory()).ensureInstalled('dictionary.db')` then `DictionaryDb.open`; unpack runs on an isolate.
  - `String romajiToKana(String input)` as in the old file.

- [ ] **Step 1:** Port the old tests, skipping when `tool/dictionary/output/dictionary.db` is missing: `'taberu','たべる','食べる','eat','タベル','ﾀﾍﾞﾙ','TABERU'` → 食べる in top 3; `木`, `目` rank 1; romaji_to_kana shared cases. Add: `for (final q in ['"', '*', '-', 'OR', '   ', 'a"b*'])` → `search(q)` does not throw. Add `idOf('食べる','たべる')` is not null; `wordOfTheDay('2026-11-29')` equals `wordOfTheDay('2026-11-29')` and is not null.
- [ ] **Step 2:** Installer test with a tiny fake asset bundle: a target file with the wrong sha256 (half-written) is replaced; a correct one is kept without re-extracting. Run; expect FAIL (files missing).
- [ ] **Step 3:** Port the code. Run the three test files; expect PASS. Format + analyze.

### Task 3: Conjugation

**Files:**
- Create: `lib/features/dictionary/conjugation.dart` (port), `lib/features/dictionary/conjugation_table.dart` (port without Riverpod/l10n/drill links; English labels from the old `app_en.arb`)
- Test: `test/dictionary/conjugation_test.dart` (port of the old test)

**Interfaces:**
- Produces: `Conjugator.fromPos(Iterable<String> codes, {required String written, required String kana})`, `ConjugationTable({required Conjugator conjugator})` widget.

- [ ] **Step 1:** Port the old conjugation test; add a widget test: `ConjugationTable` for 食べる shows `食べます` and `食べない`. Run; FAIL.
- [ ] **Step 2:** Port; PASS; format + analyze.

### Task 4: Collection store (☆)

**Files:**
- Create: `lib/features/dictionary/collection.dart`
- Test: `test/dictionary/collection_test.dart`

**Interfaces:**
- Produces: `class SavedWord {int wordId; String headword, kana, gloss; DateTime created, updated; DateTime? removed; bool get saved; Map toJson(); factory fromJson}`; `class Collection({FlutterSecureStorage? storage, AuthApi? api, String? userId, DateTime Function()? clock})` — `Future<Map<int, SavedWord>> load()`, `Future<void> save(WordBrief w)`, `Future<void> remove(int wordId)`, `Future<Map<int, SavedWord>> sync()`. Storage key `'collection'` / `'collection:$userId'`.
- Row shape: `id = Uuid().v5(appNamespace, 'bookmark:$wordId')`, `word_id`, `label_snapshot` = `'$headword|$kana|$gloss'` clipped to 1024 bytes, `created_at`, `client_updated_at`, `deleted_at`.

- [ ] **Step 1:** Tests (fake server serving bytes with no charset, as in `forgotten_words_test.dart`): save then load; remove keeps a tombstone and `saved` is false; push sends the row shape above; pull merges by later `client_updated_at` and applies remote deletes; corrupt store loads empty. FAIL.
- [ ] **Step 2:** Implement with `ForgottenWords`' structure (per-instance queue, pending set, push then paged pull with `since` − 5 min). PASS.

### Task 5: Word detail screen

**Files:**
- Create: `lib/features/dictionary/word_detail_screen.dart`
- Test: `test/dictionary/word_detail_test.dart`

**Interfaces:**
- Consumes: Tasks 2–4, `ForgetToggle`/`ForgottenWords`, `speakJapanese` from `vocab_lesson_screen.dart`.
- Produces: `WordDetailScreen({required DictionaryDb db, required int wordId, required ForgottenWords forgotten, required Collection collection, Map<String, int> kanjiLevels = const {}})`.

- [ ] **Step 1:** Tests on the real db: 食べる shows `たべる`, `N5`, `Common`, sense `1`, a conjugation row `食べます`, a `食` kanji row with its level from `kanjiLevels`; an `Other forms` section when the entry has more spellings; a 🔊 button calling the speak hook; tapping ☆ saves to the collection (tooltip `'Save to Collection'` → `'Saved · tap to remove'`); 🔖 marks `'食べる|たべる'` with the first sense. Kana-only non-JLPT non-conjugating word (pick one from the db in the test, e.g. `idOf('ああ','ああ')`): no JLPT badge, no conjugation section, no kanji section, no exception. Long-press on the headword copies it (Clipboard mock). FAIL.
- [ ] **Step 2:** Implement; layout after the old `word_detail_screen.dart`, Kotobana colours/fonts. PASS.

### Task 6: Search page and history

**Files:**
- Create: `lib/features/dictionary/search_history.dart`, `lib/features/dictionary/search_screen.dart`
- Test: `test/dictionary/search_screen_test.dart`

**Interfaces:**
- Produces: `class SearchHistory({FlutterSecureStorage? storage})` — `Future<List<int>> load()`, `Future<void> add(int wordId)` (moves to front, keeps 50), `Future<void> clear()`. `SearchScreen({required DictionaryDb db, required SearchHistory history, required ForgottenWords forgotten, required Collection collection, Map<String, int> kanjiLevels = const {}})`.

- [ ] **Step 1:** Tests: empty box shows history rows (newest first) and `Clear`; typing `taberu` lists 食べる; opening it pushes `WordDetailScreen` and adds it to history; 51 adds keep 50; re-adding moves to front. FAIL.
- [ ] **Step 2:** Implement (search on each change, debounced 150 ms, runs synchronously on the db). PASS.

### Task 7: Forgotten practice for words outside `vocab.json`

**Files:**
- Modify: `lib/features/review/review_data.dart` (`forgottenWords`, `wordPractice`), `lib/features/review/review_screen.dart` (Practice enabled rule)
- Test: `test/review_data_test.dart`, `test/review_screen_test.dart`

- [ ] **Step 1:** Change tests: `forgottenWords` returns a `VocabWord(word, reading, 0, card.meaning)` for an on-list card the data does not have; `wordPractice` on a level-0 word takes distractors from all levels; the "missing from the data" screen test now expects Practice enabled. FAIL.
- [ ] **Step 2:** Implement; ledger the ruling replacing review-tab Task 5's rule. PASS.

### Task 8: Review tab sections and wiring

**Files:**
- Modify: `lib/features/review/review_screen.dart`, `lib/features/home/home_screen.dart`
- Create: `lib/features/dictionary/collection_screen.dart`, `lib/features/dictionary/browse_screens.dart` (level list, topic list, topic words)
- Test: `test/review_screen_test.dart`, `test/dictionary/browse_test.dart`

**Interfaces:**
- `ReviewScreen` gains `required Collection collection`, `SearchHistory? history`, `Future<DictionaryDb> Function() loadDictionary = openDictionary`. Home owns `late final _collection = Collection(api:, userId:)` and passes it.

- [ ] **Step 1:** Tests: search box, `Word of the Day`, `Collection`, `Browse by level`, `Browse by topic` render; with `loadDictionary` never completing, the Forgotten card and Free practice still render and the search box shows `Preparing dictionary…`; Collection count follows `collection.load()`; `N5` opens a list whose rows open detail; a topic opens the goal's words, and a word `idOf` cannot find shows as a plain row without a chevron. Review open also runs `collection.sync()`. FAIL.
- [ ] **Step 2:** Implement; Home wiring; PASS; full suite (`grammar_content_test` N2 failure is pre-existing, from other work).
- [ ] **Step 3:** Emulator: build, install, cold start; screenshot Review (sections), search `taberu`, detail of 食べる, ☆ then Collection, 🔖 then Forgotten count. Note APK size before/after.
