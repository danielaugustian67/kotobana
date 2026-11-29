import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kotobana/features/grammar/grammar_data.dart';
import 'package:kotobana/features/listening/listening_data.dart';
import 'package:kotobana/features/listening/listening_lesson_screen.dart';
import 'package:kotobana/features/listening/listening_screen.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  final points = GrammarPoint.parse(File('assets/data/grammar_n5.json').readAsStringSync(), 5);
  final lessons = buildListeningLessons(points);
  final n5 = [for (final l in lessons) ...l.sentences];

  test('every N5 example sentence is in exactly one lesson of 10', () {
    expect(n5, hasLength(points.fold<int>(0, (n, p) => n + p.examples.length)));
    expect(lessons.first.id, 'listening-n5-l1');
    expect(lessons.reversed.skip(1).every((l) => l.sentences.length == sentencesPerLesson), isTrue);
  });

  test('each question offers 4 different meanings with the right one', () {
    for (final l in lessons) {
      for (final q in buildListeningQuiz(l, n5, math.Random(l.number))) {
        expect(q.options.toSet(), hasLength(4));
        expect(q.options[q.answer], q.sentence.en);
      }
    }
  });

  Future<void> tapAndSettle(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets('a lesson plays each sentence, slow on request, and shows it once answered', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400); // a phone: the quiz is taller than the default test screen
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final spoken = <(String, bool)>[];
    final lesson = lessons.first;
    double? popped;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => popped = await Navigator.of(context).push<double>(
              MaterialPageRoute(
                builder: (_) => ListeningLessonScreen(
                  lesson: lesson,
                  levelSentences: n5,
                  random: math.Random(1),
                  speak: (kana, {slow = false}) async => spoken.add((kana, slow)),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tapAndSettle(tester, find.text('open'));
    final first = lesson.sentences.first;
    expect(spoken, [(kanaOf(first.ja), false)], reason: 'plays on its own');
    expect(find.text(chunkTextsOf(first.romaji).join(' ')), findsNothing, reason: 'hidden until answered');

    await tapAndSettle(tester, find.bySemanticsLabel('Play slowly'));
    expect(spoken.last, (kanaOf(first.ja), true));

    for (var i = 0; i < lesson.sentences.length; i++) {
      final s = lesson.sentences[i];
      await tapAndSettle(tester, find.text(s.en));
      expect(find.byKey(const ValueKey('answer-correct')), findsOneWidget);
      expect(find.text(chunkTextsOf(s.romaji).join(' ')), findsOneWidget);
      await tapAndSettle(tester, find.text(i == lesson.sentences.length - 1 ? 'See result' : 'Next'));
    }
    expect(spoken.where((s) => !s.$2), hasLength(lesson.sentences.length));
    expect(find.text('10/10'), findsOneWidget);
    await tapAndSettle(tester, find.text('Done'));
    expect(popped, 1.0);
  });

  testWidgets('no Japanese voice: the sentence is shown so the lesson still works', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ListeningLessonScreen(
          lesson: lessons.first,
          levelSentences: n5,
          speak: (_, {slow = false}) => Future.error(StateError('no ja-JP voice')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No Japanese voice on this device, so the sentence is shown.'), findsOneWidget);
    expect(find.text(chunkTextsOf(lessons.first.sentences.first.romaji).join(' ')), findsOneWidget);
  });

  testWidgets('the list shows every lesson and marks the first to continue', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ListeningScreen(loadPoints: () async => points)));
    await tester.pumpAndSettle();
    expect(find.text('0 / ${n5.length} sentences understood'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^N5 Lesson 1, 10 sentences, continue')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^N5 Lesson 2, 10 sentences, new')), findsOneWidget);
  });
}
