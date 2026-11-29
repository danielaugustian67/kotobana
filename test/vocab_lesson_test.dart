import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/review/forgotten_words.dart';
import 'package:kotobana/features/vocab/vocab_data.dart';
import 'package:kotobana/features/vocab/vocab_lesson_screen.dart';

final level = [for (var i = 0; i < 10; i++) VocabWord('語$i', 'ご$i', 5, 'word $i')];
final lesson = VocabLesson('vocab-n5-l1', 5, 1, level.take(3).toList());

/// Opens the lesson from a button and keeps what it pops.
Future<List<Object?>> open(
  WidgetTester tester, {
  required Future<void> Function(String) speak,
  ForgottenWords? forgotten,
}) async {
  tester.view.physicalSize = const Size(1080, 2400); // a phone: the quiz is taller than the default test screen
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final popped = <Object?>[];
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => popped.add(
            await Navigator.of(context).push<double>(
              MaterialPageRoute(
                builder: (_) => VocabLessonScreen(
                  lesson: lesson,
                  levelWords: level,
                  speak: speak,
                  random: math.Random(1),
                  forgotten: forgotten,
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
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('cards, then a quiz, then the score is popped', (tester) async {
    final spoken = <String>[];
    final popped = await open(tester, speak: (r) async => spoken.add(r));

    expect(find.text('語0'), findsOneWidget);
    expect(find.text('ご0'), findsOneWidget);
    expect(find.text('go0'), findsOneWidget, reason: 'romaji under the hiragana');
    expect(find.text('word 0'), findsOneWidget);
    expect(spoken, ['ご0'], reason: 'each card says its word when it shows');
    await tapAndSettle(tester, find.byTooltip('Play audio'));
    expect(spoken, ['ご0', 'ご0']);
    await tapAndSettle(tester, find.text('Next'));
    expect(spoken.last, 'ご1');
    await tapAndSettle(tester, find.text('Next'));
    await tapAndSettle(tester, find.text('Start quiz'));

    final quiz = buildQuiz(lesson, level, math.Random(1));
    for (final (i, q) in quiz.indexed) {
      final pick = i == 0 ? q.answer : (q.answer + 1) % 4;
      await tapAndSettle(tester, find.text(q.options[pick]));
      expect(find.byKey(const ValueKey('answer-correct')), findsOneWidget);
      expect(find.byKey(const ValueKey('answer-wrong')), i == 0 ? findsNothing : findsOneWidget);
      if (q.kind == QuizKind.audio) expect(spoken.last, q.word.reading);
      await tapAndSettle(tester, find.text(i == quiz.length - 1 ? 'See result' : 'Next'));
    }

    expect(find.text('Lesson complete'), findsOneWidget);
    expect(find.text('1/3'), findsOneWidget);
    await tapAndSettle(tester, find.text('Done'));
    expect(popped, [1 / 3]);
  });

  testWidgets('Previous goes back a card or question; an answered question stays locked', (tester) async {
    final popped = await open(tester, speak: (_) async {});
    expect(find.byTooltip('Previous'), findsNothing, reason: 'nothing before the first card');
    await tapAndSettle(tester, find.text('Next'));
    await tapAndSettle(tester, find.byTooltip('Previous'));
    expect(find.text('語0'), findsOneWidget);
    for (final label in ['Next', 'Next', 'Start quiz']) {
      await tapAndSettle(tester, find.text(label));
    }

    final quiz = buildQuiz(lesson, level, math.Random(1));
    final q0 = quiz.first;
    await tapAndSettle(tester, find.text(q0.options[(q0.answer + 1) % 4])); // wrong
    await tapAndSettle(tester, find.text('Next'));
    expect(find.text('Next'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed, isNull, reason: 'q1 not answered yet');
    await tapAndSettle(tester, find.byTooltip('Previous'));
    expect(find.byKey(const ValueKey('answer-wrong')), findsOneWidget, reason: 'the pick is still shown');
    await tapAndSettle(tester, find.text(q0.options[q0.answer])); // locked: no second try
    expect(find.byKey(const ValueKey('answer-wrong')), findsOneWidget);

    await tapAndSettle(tester, find.text('Next'));
    for (final (i, q) in quiz.indexed.skip(1)) {
      await tapAndSettle(tester, find.text(q.options[q.answer]));
      await tapAndSettle(tester, find.text(i == quiz.length - 1 ? 'See result' : 'Next'));
    }
    expect(find.text('2/3'), findsOneWidget);
    expect(find.byTooltip('Previous'), findsNothing, reason: 'the result is final');
    await tapAndSettle(tester, find.text('Done'));
    expect(popped, [2 / 3]);
  });

  Future<void> finishQuiz(WidgetTester tester) async {
    for (var i = 0; i < 2; i++) {
      await tapAndSettle(tester, find.text('Next'));
    }
    await tapAndSettle(tester, find.text('Start quiz'));
    final quiz = buildQuiz(lesson, level, math.Random(1));
    for (final (i, q) in quiz.indexed) {
      await tapAndSettle(tester, find.text(q.options[q.answer]));
      await tapAndSettle(tester, find.text(i == quiz.length - 1 ? 'See result' : 'Next'));
    }
    expect(find.text('Lesson complete'), findsOneWidget);
  }

  testWidgets("the word card's bookmark marks the word as forgotten", (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final forgotten = ForgottenWords();
    await open(tester, speak: (_) async {}, forgotten: forgotten);
    await tapAndSettle(tester, find.byTooltip('Mark as forgotten'));
    expect((await forgotten.load())[wordKey(level[0])]?.onList, isTrue);
    expect(find.byTooltip('Forgotten · tap to unmark'), findsOneWidget);
    await tapAndSettle(tester, find.byTooltip('Forgotten · tap to unmark'));
    expect((await forgotten.load())[wordKey(level[0])]?.onList, isFalse);
  });

  testWidgets('without a forgotten list the lesson shows no bookmark', (tester) async {
    await open(tester, speak: (_) async {});
    expect(find.byTooltip('Mark as forgotten'), findsNothing);
  });

  testWidgets('a wrong pick marks the word and the result lists it marked', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final forgotten = ForgottenWords();
    await open(tester, speak: (_) async {}, forgotten: forgotten);
    for (var i = 0; i < 2; i++) {
      await tapAndSettle(tester, find.text('Next'));
    }
    await tapAndSettle(tester, find.text('Start quiz'));
    final quiz = buildQuiz(lesson, level, math.Random(1));
    for (final (i, q) in quiz.indexed) {
      final pick = i == 0 ? (q.answer + 1) % q.options.length : q.answer; // only the first one wrong
      await tapAndSettle(tester, find.text(q.options[pick]).first);
      await tapAndSettle(tester, find.text(i == quiz.length - 1 ? 'See result' : 'Next'));
    }
    expect(find.text('Lesson complete'), findsOneWidget);
    final cards = await forgotten.load();
    expect(cards.keys, [wordKey(quiz[0].word)]);
    for (final w in lesson.words) {
      expect(find.text(w.word), findsOneWidget, reason: 'every lesson word is listed');
    }
    expect(find.byIcon(CupertinoIcons.bookmark_fill), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.bookmark), findsNWidgets(2));
  });

  testWidgets('leaving from the result page with X still saves the score', (tester) async {
    final popped = await open(tester, speak: (_) async {});
    await finishQuiz(tester);
    await tapAndSettle(tester, find.byTooltip('Close lesson'));
    expect(popped, [1.0]);
  });

  testWidgets('system back on the result page still saves the score', (tester) async {
    final popped = await open(tester, speak: (_) async {});
    await finishQuiz(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(popped, [1.0]);
  });

  testWidgets('three question kinds; every Japanese word shown carries its hiragana and romaji', (tester) async {
    await open(tester, speak: (_) async {});
    for (var i = 0; i < 2; i++) {
      await tapAndSettle(tester, find.text('Next'));
    }
    await tapAndSettle(tester, find.text('Start quiz'));
    final quiz = buildQuiz(lesson, level, math.Random(1));
    expect(quiz.map((q) => q.kind), [QuizKind.meaning, QuizKind.audio, QuizKind.word]);
    String readingOf(String word) => word.replaceFirst('語', 'ご');
    String romajiOf(String word) => word.replaceFirst('語', 'go');
    void expectRead(String word, String why) {
      expect(find.text(readingOf(word)), findsOneWidget, reason: '$word hiragana, $why');
      expect(find.text(romajiOf(word)), findsOneWidget, reason: '$word romaji, $why');
    }

    for (final (i, q) in quiz.indexed) {
      switch (q.kind) {
        case QuizKind.meaning:
          expect(find.text('Pick the meaning'), findsOneWidget);
          expectRead(q.word.word, 'the word asked about');
        case QuizKind.audio:
          expect(find.text('Listen and pick the meaning'), findsOneWidget);
          expect(find.text(q.word.word), findsNothing, reason: 'nothing to match the sound against');
          expect(find.text(readingOf(q.word.word)), findsNothing);
        case QuizKind.word:
          expect(find.text('Pick the word'), findsOneWidget);
          expect(find.text(q.word.meaning), findsOneWidget);
          for (final o in q.options) {
            expectRead(o, 'an option');
          }
      }
      await tapAndSettle(tester, find.text(q.options[q.answer]));
      if (q.kind == QuizKind.audio) {
        expect(find.text(q.word.word), findsOneWidget, reason: 'the word heard is revealed once answered');
        expectRead(q.word.word, 'revealed');
      }
      await tapAndSettle(tester, find.text(i == quiz.length - 1 ? 'See result' : 'Next'));
    }
  });

  testWidgets('closing pops null', (tester) async {
    final popped = await open(tester, speak: (_) async {});
    await tapAndSettle(tester, find.byTooltip('Close lesson'));
    expect(popped, [null]);
  });

  testWidgets('audio that fails shows the reading and the lesson still finishes', (tester) async {
    final popped = await open(tester, speak: (_) => Future.error(Exception('no Japanese voice')));
    await tapAndSettle(tester, find.byTooltip('Play audio'));
    for (var i = 0; i < 2; i++) {
      await tapAndSettle(tester, find.text('Next'));
    }
    await tapAndSettle(tester, find.text('Start quiz'));
    final quiz = buildQuiz(lesson, level, math.Random(1));
    for (final (i, q) in quiz.indexed) {
      if (q.kind == QuizKind.audio) expect(find.text(q.word.reading), findsOneWidget, reason: 'no voice: read it');
      await tapAndSettle(tester, find.text(q.options[q.answer]));
      await tapAndSettle(tester, find.text(i == quiz.length - 1 ? 'See result' : 'Next'));
    }
    await tapAndSettle(tester, find.text('Done'));
    expect(popped, [1.0]);
  });
}
