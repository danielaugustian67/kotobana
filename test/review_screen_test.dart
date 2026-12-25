import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kotobana/core/api/auth_api.dart';
import 'package:kotobana/features/dictionary/collection.dart';
import 'package:kotobana/features/dictionary/dictionary_db.dart';
import 'package:kotobana/features/dictionary/word_detail_screen.dart';
import 'package:kotobana/features/grammar/grammar_data.dart';
import 'package:kotobana/features/learn/goal_check.dart';
import 'package:kotobana/features/learn/goal_screen.dart' show LevelData;
import 'package:kotobana/features/learn/kanji_path.dart';
import 'package:kotobana/features/learn/path_goals.dart';
import 'package:kotobana/features/listening/listening_lesson_screen.dart';
import 'package:kotobana/features/profile/daily_stats.dart';
import 'package:kotobana/features/review/forgotten_words.dart';
import 'package:kotobana/features/review/review_screen.dart';
import 'package:kotobana/features/speaking/speaking_lesson_screen.dart';
import 'package:kotobana/features/vocab/vocab_data.dart';
import 'package:kotobana/features/vocab/vocab_progress.dart';

/// A Collection whose storage fails on every read.
class _BrokenCollection extends Collection {
  @override
  Future<Map<int, SavedWord>> load() => Future.error(StateError('storage'));

  @override
  Future<Map<int, SavedWord>> sync() => load();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  String read(String name) => File('assets/data/$name').readAsStringSync();
  final LevelData data = (
    words: VocabWord.parse(read('vocab.json')),
    kanji: KanjiEntry.parse(read('kanji.json')),
    points: GrammarPoint.parse(read('grammar_n5.json'), 5),
    goals: PathGoal.parse(read('path_n5.json'), 5),
  );
  final n5 = data.words.where((w) => w.level == 5 && w.meaning.isNotEmpty).toList();
  final now = DateTime(2026, 11, 29);

  /// Stored forgotten cards, as ForgottenWords writes them.
  String cards(List<(String key, String meaning)> list) => jsonEncode({
    'cards': [
      for (final (key, meaning) in list) ForgottenCard(key: key, meaning: meaning, created: now, updated: now).toJson(),
    ],
    'pending': [],
  });

  Future<ForgottenWords> pump(
    WidgetTester tester, {
    Map<String, String> stored = const {},
    Future<DictionaryDb> Function()? loadDictionary,
    Collection? collection,
    DailyStats? stats,
  }) async {
    FlutterSecureStorage.setMockInitialValues(stored);
    final forgotten = ForgottenWords();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReviewScreen(
            forgotten: forgotten,
            pathProgress: VocabProgress(kind: 'path'),
            vocabProgress: VocabProgress(),
            grammarProgress: VocabProgress(kind: 'grammar'),
            loadData: () async => data,
            collection: collection ?? Collection(),
            stats: stats,
            loadDictionary: loadDictionary ?? () => Completer<DictionaryDb>().future,
            random: math.Random(1),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return forgotten;
  }

  testWidgets('with nothing learned, every tile reads Nothing learned yet and Practice is disabled', (tester) async {
    await pump(tester);
    expect(find.text('Review'), findsOneWidget);
    expect(find.text('Forgotten words'), findsOneWidget);
    expect(find.text('Free practice'), findsOneWidget);
    expect(find.text('Nothing learned yet'), findsNWidgets(5));
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Practice')).onPressed, isNull);
  });

  testWidgets('forgotten words show their count and Practice runs a review quiz of them', (tester) async {
    await pump(
      tester,
      stored: {
        'forgotten_words': cards([(wordKey(n5[0]), n5[0].meaning), (wordKey(n5[1]), n5[1].meaning)]),
      },
    );
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.text('Practice'));
    await tester.pumpAndSettle();
    final check = tester.widget<GoalCheckScreen>(find.byType(GoalCheckScreen));
    expect(check.review, isTrue);
    expect(check.questions.map((q) => q.word).toSet(), {n5[0], n5[1]});
  });

  testWidgets('a practice left early counts the answers given for XP; one left unanswered does not', (tester) async {
    final stats = DailyStats();
    await pump(
      tester,
      stats: stats,
      stored: {
        'forgotten_words': cards([(wordKey(n5[0]), n5[0].meaning), (wordKey(n5[1]), n5[1].meaning)]),
      },
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    await tester.tap(find.text('Practice'));
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    expect(await stats.load(), isEmpty);
    await tester.tap(find.text('Practice'));
    await tester.pumpAndSettle();
    final q = tester.widget<GoalCheckScreen>(find.byType(GoalCheckScreen)).questions.first;
    await tester.ensureVisible(find.text(q.options[q.answer]));
    await tester.tap(find.text(q.options[q.answer]));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close check'));
    await tester.pumpAndSettle();
    final day = (await stats.load()).values.single;
    expect((day.answered, day.correct, day.xp), (1, 1, 1));
  });

  testWidgets('Practice asks how many questions and remembers the pick', (tester) async {
    List<CheckQuestion> asked() => tester.widget<GoalCheckScreen>(find.byType(GoalCheckScreen)).questions;
    bool selected(String label) => tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, label)).selected;
    await pump(
      tester,
      stored: {
        'forgotten_words': cards([for (final w in n5.take(25)) (wordKey(w), w.meaning)]),
      },
    );
    await tester.tap(find.text('Practice'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, '50'), findsNothing, reason: 'only 25 words');
    expect(selected('10'), isTrue);
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(asked().length, 25);
    await tester.tap(find.byTooltip('Close check'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Practice'));
    await tester.pumpAndSettle();
    expect(selected('All'), isTrue);
    await tester.tap(find.widgetWithText(ChoiceChip, '20'));
    await tester.pumpAndSettle();
    expect(asked().length, 20);
    await tester.tap(find.byTooltip('Close check'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Practice'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byType(GoalCheckScreen), findsNothing, reason: 'dismissing the question starts nothing');
  });

  testWidgets('See list removes a word', (tester) async {
    final forgotten = await pump(
      tester,
      stored: {
        'forgotten_words': cards([(wordKey(n5[0]), n5[0].meaning), (wordKey(n5[1]), n5[1].meaning)]),
      },
    );
    await tester.tap(find.text('See list'));
    await tester.pumpAndSettle();
    expect(find.text(n5[0].word), findsOneWidget);
    await tester.tap(find.text('Remove').first);
    await tester.pumpAndSettle();
    expect(find.text('Remove'), findsOneWidget);
    expect((await forgotten.load()).values.where((c) => c.onList).length, 1);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('a forgotten word missing from the data (marked in the dictionary) lists, practises and can be removed', (
    tester,
  ) async {
    await pump(
      tester,
      stored: {
        'forgotten_words': cards([('消えた|きえた', 'gone word')]),
      },
    );
    expect(find.text('1'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Practice')).onPressed,
      isNotNull,
      reason: 'quizzed on its saved meaning',
    );
    await tester.tap(find.text('See list'));
    await tester.pumpAndSettle();
    expect(find.text('消えた'), findsOneWidget);
    expect(find.textContaining('gone word'), findsOneWidget);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Remove'), findsNothing);
  });

  testWidgets('the Vocabulary tile practises learned words', (tester) async {
    final goal = data.goals.first;
    final words =
        (goalSteps(goal, words: data.words, kanji: data.kanji, points: data.points).first.lesson! as VocabLesson).words;
    await pump(
      tester,
      stored: {
        'path_progress': jsonEncode({
          'lessons': {
            '${goal.id}-vocab': {
              'status': 'done',
              'score': 1,
              'completed_at': '2026-11-29T00:00:00Z',
              'client_updated_at': '2026-11-29T00:00:00Z',
            },
          },
        }),
      },
    );
    expect(find.text('${words.length} words'), findsOneWidget);
    expect(find.text('Nothing learned yet'), findsNWidgets(4));
    await tester.tap(find.text('Vocabulary'));
    await tester.pumpAndSettle();
    final check = tester.widget<GoalCheckScreen>(find.byType(GoalCheckScreen));
    expect(check.questions.map((q) => q.word).toSet().difference(words.toSet()), isEmpty);
    expect(check.passTitle, 'Practice done');
  });

  testWidgets('the Listening and Speaking tiles practise sentences of finished listening steps', (tester) async {
    final goal = data.goals.first;
    await pump(
      tester,
      stored: {
        'path_progress': jsonEncode({
          'lessons': {
            '${goal.id}-listening': {
              'status': 'done',
              'score': 1,
              'completed_at': '2026-11-29T00:00:00Z',
              'client_updated_at': '2026-11-29T00:00:00Z',
            },
          },
        }),
      },
    );
    expect(find.text('${goal.sentences.length} sentences'), findsNWidgets(2));
    await tester.ensureVisible(find.text('Listening'));
    await tester.tap(find.text('Listening'));
    await tester.pumpAndSettle();
    final heard = tester.widget<ListeningLessonScreen>(find.byType(ListeningLessonScreen)).lesson.sentences;
    expect(heard.toSet().difference(goal.sentences.toSet()), isEmpty);
    await tester.tap(find.byTooltip('Close lesson'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Speaking'));
    await tester.tap(find.text('Speaking'));
    await tester.pumpAndSettle();
    expect(find.byType(SpeakingLessonScreen), findsOneWidget);
  });

  testWidgets('while the dictionary is being prepared, the rest of Review works', (tester) async {
    await pump(tester);
    expect(find.text('Preparing dictionary…'), findsOneWidget);
    expect(find.text('Forgotten words'), findsOneWidget);
    expect(find.text('Free practice'), findsOneWidget);
    expect(find.text('Word of the Day'), findsNothing);
  });

  testWidgets('opening Review syncs the Collection', (tester) async {
    final paths = <String>[];
    final api = AuthApi(
      baseUrl: 'http://api',
      client: MockClient((req) async {
        paths.add(req.url.path);
        return http.Response('[]', 200);
      }),
    );
    await pump(
      tester,
      stored: {'auth_token': 'T'},
      collection: Collection(api: api),
    );
    expect(paths, contains('/rest/v1/user_bookmarks'));
  });

  group('with the dictionary', () {
    const dbPath = 'tool/dictionary/output/dictionary.db';
    final skip = !File(dbPath).existsSync(); // dictionary.db not built
    late DictionaryDb db;
    setUpAll(() {
      if (!skip) db = DictionaryDb.open(dbPath);
    });
    tearDownAll(() {
      if (!skip) db.close();
    });

    String saved(List<int> ids) => jsonEncode({
      'words': [
        for (final id in ids)
          SavedWord(wordId: id, headword: 'w$id', kana: 'k', gloss: 'g', created: now, updated: now).toJson(),
      ],
      'pending': [],
    });

    testWidgets('shows search, Word of the Day, Collection count and both browse sections', (tester) async {
      await pump(
        tester,
        loadDictionary: () async => db,
        stored: {
          'collection': saved([db.idOf('食べる', 'たべる')!, db.idOf('飲む', 'のむ')!]),
        },
      );
      expect(find.text('Search words…'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Word of the Day'), 200);
      expect(find.text('Word of the Day'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Browse by topic'), 200);
      expect(find.text('Collection'), findsOneWidget);
      expect(find.text('2 words'), findsOneWidget);
      expect(find.text('Browse by level'), findsOneWidget);
    }, skip: skip);

    testWidgets('N5 opens its words; a row opens the detail page', (tester) async {
      await pump(tester, loadDictionary: () async => db);
      await tester.scrollUntilVisible(find.text('N5'), 200);
      await tester.tap(find.text('N5'));
      await tester.pumpAndSettle();
      expect(find.text('N5 words'), findsOneWidget);
      await tester.tap(find.byIcon(CupertinoIcons.chevron_right).first);
      await tester.pumpAndSettle();
      expect(find.byType(WordDetailScreen), findsOneWidget);
    }, skip: skip);

    testWidgets('a topic opens the words of that goal', (tester) async {
      await pump(tester, loadDictionary: () async => db);
      await tester.scrollUntilVisible(find.text('Browse by topic'), 200);
      await tester.ensureVisible(find.text('Browse by topic'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Browse by topic'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(data.goals.first.title));
      await tester.pumpAndSettle();
      final first = data.goals.first.words.first.split('|').first;
      expect(find.text(first), findsWidgets);
    }, skip: skip);

    testWidgets('Collection opens the saved words', (tester) async {
      final id = db.idOf('食べる', 'たべる')!;
      await pump(
        tester,
        loadDictionary: () async => db,
        stored: {
          'collection': saved([id]),
        },
      );
      await tester.scrollUntilVisible(find.text('Collection'), 200);
      await tester.ensureVisible(find.text('Collection')); // the Word of the Day above it varies in height
      await tester.pumpAndSettle();
      await tester.tap(find.text('Collection'));
      await tester.pumpAndSettle();
      expect(find.text('w$id'), findsOneWidget);
      await tester.tap(find.text('w$id'));
      await tester.pumpAndSettle();
      expect(find.byType(WordDetailScreen), findsOneWidget);
    }, skip: skip);
  });

  testWidgets('a failing Collection only leaves its count at 0; the rest of Review still loads', (tester) async {
    await pump(
      tester,
      collection: _BrokenCollection(),
      stored: {
        'forgotten_words': cards([(wordKey(n5[0]), n5[0].meaning)]),
      },
    );
    expect(find.text('Practice'), findsOneWidget);
    expect(find.text('Free practice'), findsOneWidget);
  });
}
