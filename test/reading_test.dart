import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kotobana/features/grammar/grammar_data.dart' show kanaOf;
import 'package:kotobana/features/reading/reading_data.dart';
import 'package:kotobana/features/reading/reading_lesson_screen.dart';
import 'package:kotobana/features/reading/reading_screen.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  final passages = ReadingPassage.parse(File('assets/data/reading_n5.json').readAsStringSync(), 5);
  final lessons = buildReadingLessons(passages);

  test('every level N5-N1 has 20 passages that follow the content rules', () {
    final all = [
      for (var level = 5; level >= 1; level--)
        ...ReadingPassage.parse(File('assets/data/reading_n$level.json').readAsStringSync(), level),
    ];
    expect(readingProblems(all), isEmpty);
    for (var level = 5; level >= 1; level--) {
      expect(all.where((p) => p.level == level), hasLength(20), reason: 'N$level');
    }
  });

  Future<void> tapAndSettle(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  testWidgets('a passage reads aloud, hides furigana, lights the answer sentence and pops the score', (tester) async {
    // Tall enough that the passage stays built while answering the questions below it.
    tester.view.physicalSize = const Size(1080, 7200);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final lesson = lessons.first;
    final spoken = <String>[];
    double? popped;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => popped = await Navigator.of(context).push<double>(
              MaterialPageRoute(
                builder: (_) =>
                    ReadingLessonScreen(lesson: lesson, random: math.Random(1), speak: (k) async => spoken.add(k)),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tapAndSettle(tester, find.text('open'));

    await tapAndSettle(tester, find.byTooltip('Read aloud'));
    expect(spoken.single, startsWith('かいかん'));
    expect(spoken.single, isNot(contains(' ')));

    final first = lesson.passage.sentences.first;
    expect(find.text('げつようび'), findsOneWidget);
    expect(find.text(kanaOf(first.ja)), findsOneWidget, reason: 'the whole sentence in kana');
    expect(find.text(first.romaji), findsOneWidget);
    await tapAndSettle(tester, find.text('Kana · romaji'));
    expect(find.text('げつようび'), findsNothing);
    expect(find.text(kanaOf(first.ja)), findsNothing);
    expect(find.text(first.romaji), findsNothing);

    await tapAndSettle(tester, find.text('Show translation'));
    expect(find.text(lesson.passage.sentences.first.en), findsOneWidget);

    final questions = shuffleOptions(lesson.passage.questions, math.Random(1));
    expect(find.text('Answer every question'), findsOneWidget);
    for (final (qi, q) in questions.indexed) {
      await tapAndSettle(tester, find.byKey(ValueKey('q$qi-option-${q.answer}')));
      expect(find.byKey(ValueKey('sentence-${q.from}-lit')), findsOneWidget);
    }
    await tapAndSettle(tester, find.text('Finish · ${questions.length}/${questions.length}'));
    expect(popped, 1.0);
  });

  testWidgets('the list shows every passage and marks the first to continue', (tester) async {
    await tester.pumpWidget(MaterialApp(home: ReadingScreen(loadPassages: () async => passages)));
    await tester.pumpAndSettle();
    expect(find.text('0 / 20 texts read'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^N5 Lesson 1, Sign, 3 questions, continue')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^N5 Lesson 2, Sign, 3 questions, new')), findsOneWidget);
  });
}
