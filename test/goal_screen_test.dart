import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kotobana/features/grammar/grammar_data.dart';
import 'package:kotobana/features/learn/goal_screen.dart';
import 'package:kotobana/features/learn/kanji_path.dart';
import 'package:kotobana/features/learn/path_goals.dart';
import 'package:kotobana/features/review/forgotten_words.dart';
import 'package:kotobana/features/vocab/vocab_data.dart';
import 'package:kotobana/features/vocab/vocab_lesson_screen.dart';
import 'package:kotobana/features/vocab/vocab_progress.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  String read(String name) => File('assets/data/$name').readAsStringSync();

  testWidgets('the goal screen opens a step through the shared runner', (tester) async {
    final words = VocabWord.parse(read('vocab.json'));
    final kanji = KanjiEntry.parse(read('kanji.json'));
    final points = GrammarPoint.parse(read('grammar_n5.json'), 5);
    final goals = PathGoal.parse(read('path_n5.json'), 5);
    await tester.pumpWidget(
      MaterialApp(
        home: GoalScreen(
          goal: goals.first,
          data: (words: words, kanji: kanji, points: points, goals: goals),
          progress: VocabProgress(kind: 'path'),
          done: const {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Words'));
    await tester.pumpAndSettle();
    expect(find.byType(VocabLessonScreen), findsOneWidget);
  });

  testWidgets("the Words step's cards can be marked forgotten", (tester) async {
    final words = VocabWord.parse(read('vocab.json'));
    final kanji = KanjiEntry.parse(read('kanji.json'));
    final points = GrammarPoint.parse(read('grammar_n5.json'), 5);
    final goals = PathGoal.parse(read('path_n5.json'), 5);
    await tester.pumpWidget(
      MaterialApp(
        home: GoalScreen(
          goal: goals.first,
          data: (words: words, kanji: kanji, points: points, goals: goals),
          progress: VocabProgress(kind: 'path'),
          done: const {},
          forgotten: ForgottenWords(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Words'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Mark as forgotten'), findsOneWidget);
  });
}
