import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/grammar/grammar_data.dart';
import 'package:kotobana/features/grammar/grammar_lesson_screen.dart';

const teMoIi = GrammarPoint(
  'te-mo-ii',
  5,
  '〜てもいいです',
  "may I…? / it's okay to…",
  'Verb て-form + もいいです',
  'Asks or gives permission. Add か to ask.',
  [
    GrammarExample('{写真|しゃしん}を / {撮|と}っても / いいですか。', 'shashin o / tottemo / ii desu ka', 'May I take a photo?'),
    GrammarExample('ここで / {座|すわ}っても / いいです。', 'koko de / suwattemo / ii desu', 'You may sit here.'),
  ],
  GrammarBlank('ここで たばこを ___ もいいですか。', ['{吸|す}って', '{吸|す}う', '{吸|す}った', '{吸|す}わ'], 0),
);
const desu = GrammarPoint(
  'desu',
  5,
  'AはBです',
  'A is B',
  'Noun は Noun です',
  'は marks the topic.',
  [
    GrammarExample('{私|わたし}は / {学生|がくせい}です。', 'watashi wa / gakusei desu', 'I am a student.', [
      ('{私|わたし}', 'watashi', 'I'),
      ('は', 'wa', '(topic)'),
      ('{学生|がくせい}', 'gakusei', 'student'),
      ('です', 'desu', 'is'),
    ]),
    GrammarExample('これは / {本|ほん}です。', 'kore wa / hon desu', 'This is a book.'),
  ],
  GrammarBlank('{私|わたし} ___ {学生|がくせい}です。', ['は', 'を', 'に', 'で'], 0),
  'A wa B desu',
);
final lesson = GrammarLesson('grammar-n5-l1', 5, 1, const [teMoIi, desu]);

Future<List<Object?>> open(WidgetTester tester, {Future<void> Function(String)? speak, GrammarLesson? of}) async {
  final popped = <Object?>[];
  final l = of ?? lesson;
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => popped.add(
            await Navigator.of(context).push<double>(
              MaterialPageRoute(
                builder: (_) => GrammarLessonScreen(
                  lesson: l,
                  levelPoints: l.points,
                  speak: speak ?? (_) async {},
                  random: math.Random(1),
                ),
              ),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return popped;
}

Future<void> tapAndSettle(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Walks the cards, then answers every question right.
Future<void> finishQuiz(WidgetTester tester, {GrammarLesson? of}) async {
  final l = of ?? lesson;
  for (var i = 0; i < l.points.length - 1; i++) {
    await tapAndSettle(tester, find.text('Next'));
  }
  await tapAndSettle(tester, find.text('Start quiz'));
  final quiz = buildGrammarQuiz(l, l.points, math.Random(1));
  for (final (i, q) in quiz.indexed) {
    if (q.kind == GrammarQuizKind.order) {
      final used = <int>{};
      for (final c in chunkTextsOf(q.example!.ja)) {
        final at = [for (var j = 0; j < q.options.length; j++) j]
            .firstWhere((j) => !used.contains(j) && q.options[j] == c);
        used.add(at);
        await tapAndSettle(tester, find.byKey(ValueKey('chunk-$at')));
      }
      await tapAndSettle(tester, find.text('Check'));
    } else {
      await tapAndSettle(tester, find.byKey(ValueKey('option-${q.answer}')));
    }
    expect(find.byKey(const ValueKey('answer-correct')), findsOneWidget, reason: 'question $i ${q.kind}');
    await tapAndSettle(tester, find.text(i == quiz.length - 1 ? 'See result' : 'Next'));
  }
  expect(find.text('Lesson complete'), findsOneWidget);
}

void main() {
  testWidgets('cards show pattern, form and furigana examples with romaji and audio', (tester) async {
    final spoken = <String>[];
    await open(tester, speak: (t) async => spoken.add(t));
    expect(find.text('〜てもいいです'), findsOneWidget);
    expect(find.text('Form: Verb て-form + もいいです'), findsOneWidget);
    expect(find.text('写真'), findsOneWidget);
    expect(find.text('しゃしん'), findsOneWidget);
    expect(find.text('shashin o tottemo ii desu ka'), findsOneWidget);
    expect(find.text('May I take a photo?'), findsOneWidget);
    await tapAndSettle(tester, find.byTooltip('Play audio').first);
    expect(spoken, ['しゃしんをとってもいいですか。']);
  });

  testWidgets('an example with words shows each word, its romaji and meaning instead of the romaji line', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 4800); // tall: the examples stay built
    addTearDown(tester.view.reset);
    await open(tester, of: GrammarLesson('grammar-n5-l1', 5, 1, const [desu]));
    expect(find.text('A wa B desu'), findsOneWidget);
    expect(find.bySemanticsLabel('は, wa: (topic)'), findsOneWidget);
    expect(find.bySemanticsLabel('学生（がくせい）, gakusei: student'), findsOneWidget);
    expect(find.text('(topic)'), findsOneWidget);
    expect(find.text('watashi wa gakusei desu'), findsNothing);
    expect(find.text('kore wa hon desu'), findsOneWidget, reason: 'no words: romaji line as before');
  });

  testWidgets('quiz: blank, order and meaning, then the score is popped', (tester) async {
    final popped = await open(tester);
    await finishQuiz(tester);
    expect(find.text('6/6'), findsOneWidget);
    await tapAndSettle(tester, find.text('Done'));
    expect(popped, [1.0]);
  });

  testWidgets('a placed chunk goes back when tapped, and a wrong order is marked wrong', (tester) async {
    await open(tester);
    await tapAndSettle(tester, find.text('Next'));
    await tapAndSettle(tester, find.text('Start quiz'));
    final quiz = buildGrammarQuiz(lesson, lesson.points, math.Random(1));
    for (final q in quiz) {
      if (q.kind == GrammarQuizKind.order) {
        await tapAndSettle(tester, find.byKey(const ValueKey('chunk-0')));
        expect(find.byKey(const ValueKey('chunk-0')), findsNothing);
        expect(find.byKey(const ValueKey('placed-0')), findsOneWidget);
        await tapAndSettle(tester, find.byKey(const ValueKey('placed-0')));
        expect(find.byKey(const ValueKey('chunk-0')), findsOneWidget);
        expect(find.byKey(const ValueKey('placed-0')), findsNothing);

        final right = chunkTextsOf(q.example!.ja);
        final wrong = [for (var j = q.options.length - 1; j >= 0; j--) j];
        if (orderIsRight(q, [for (final j in wrong) q.options[j]])) {
          wrong.insert(0, wrong.removeLast()); // reversed happened to be right; rotate instead
        }
        expect(right, isNotEmpty);
        for (final j in wrong) {
          await tapAndSettle(tester, find.byKey(ValueKey('chunk-$j')));
        }
        await tapAndSettle(tester, find.text('Check'));
        expect(find.byKey(const ValueKey('answer-wrong')), findsOneWidget);
        return;
      }
      await tapAndSettle(tester, find.byKey(ValueKey('option-${q.answer}')));
      await tapAndSettle(tester, find.text('Next'));
    }
  });

  testWidgets('the order question can be typed instead of built from chunks', (tester) async {
    await open(tester);
    await tapAndSettle(tester, find.text('Next'));
    await tapAndSettle(tester, find.text('Start quiz'));
    final quiz = buildGrammarQuiz(lesson, lesson.points, math.Random(1));
    for (final q in quiz) {
      if (q.kind == GrammarQuizKind.order) {
        await tapAndSettle(tester, find.text('Type it instead'));
        expect(find.byKey(const ValueKey('chunk-0')), findsNothing);
        expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Check')).onPressed, isNull);
        await tester.enterText(find.byType(TextField), q.example!.romaji.replaceAll('/', ''));
        await tester.pump();
        await tapAndSettle(tester, find.text('Check'));
        expect(find.byKey(const ValueKey('answer-correct')), findsOneWidget);
        return;
      }
      await tapAndSettle(tester, find.byKey(ValueKey('option-${q.answer}')));
      await tapAndSettle(tester, find.text('Next'));
    }
    fail('no order question');
  });

  testWidgets('X on the result page and system back still pop the score', (tester) async {
    var popped = await open(tester);
    await finishQuiz(tester);
    await tapAndSettle(tester, find.byTooltip('Close lesson'));
    expect(popped, [1.0]);

    popped = await open(tester);
    await finishQuiz(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(popped, [1.0]);
  });

  testWidgets('closing before the result pops null', (tester) async {
    final popped = await open(tester);
    await tapAndSettle(tester, find.byTooltip('Close lesson'));
    expect(popped, [null]);
  });

  testWidgets('audio that fails never blocks the lesson', (tester) async {
    final popped = await open(tester, speak: (_) => Future.error(Exception('no Japanese voice')));
    await tapAndSettle(tester, find.byTooltip('Play audio').first);
    await finishQuiz(tester);
    await tapAndSettle(tester, find.text('Done'));
    expect(popped, [1.0]);
  });

  testWidgets('long sentences wrap on a 320 px screen without overflow', (tester) async {
    tester.view.physicalSize = const Size(320 * 3, 640 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final long = [for (var i = 0; i < 12; i++) '{日本語|にほんご}の'].join(' / ');
    final romaji = [for (var i = 0; i < 12; i++) 'nihongo no'].join(' / ');
    final p = GrammarPoint('long', 5, '〜の', 'of', 'Noun の Noun', 'Links nouns.', [
      GrammarExample(long, romaji, 'A very long sentence.'),
      GrammarExample(long, romaji, 'Another very long sentence.'),
    ], const GrammarBlank('___', ['の', 'は', 'を', 'に'], 0));
    final l = GrammarLesson('grammar-n5-l1', 5, 1, [p]);
    await open(tester, of: l);
    expect(tester.takeException(), isNull);
    await tapAndSettle(tester, find.text('Start quiz'));
    expect(tester.takeException(), isNull);
  });
}
