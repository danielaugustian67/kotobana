import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kotobana/features/review/forgotten_words.dart';
import 'package:kotobana/features/vocab/vocab_data.dart';
import 'package:kotobana/features/vocab/vocab_progress.dart';
import 'package:kotobana/features/vocab/vocabulary_screen.dart';

final words = [
  for (var i = 0; i < 20; i++) VocabWord('五$i', 'ご$i', 5, 'n5 word $i'),
  for (var i = 0; i < 3; i++) VocabWord('四$i', 'よ$i', 4, 'n4 word $i'),
];

Future<void> tapAndSettle(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<VocabProgress> pumpPage(WidgetTester tester) async {
    final progress = VocabProgress();
    await tester.pumpWidget(
      MaterialApp(
        home: VocabularyScreen(progress: progress, loadWords: () async => words),
      ),
    );
    await tester.pumpAndSettle();
    return progress;
  }

  testWidgets('lists every lesson by level, all open, first one to continue', (tester) async {
    await pumpPage(tester);
    expect(find.text('0 / 23 words learned'), findsOneWidget);
    expect(find.text('N5'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'^N5 Lesson 1, 五0（ご0） 五1（ご1） 五2（ご2） 五3（ご3）, 10 words, continue')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp(r'^N5 Lesson 2, .*, 10 words, new')), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('JMdict'), 200);
    expect(find.text('N4'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(r'^N4 Lesson 1, 四0（よ0） 四1（よ1） 四2（よ2）, 3 words, new')), findsOneWidget);
    expect(find.text('Vocabulary data: JMdict © EDRDG, CC BY-SA 4.0'), findsOneWidget);
  });

  testWidgets('any lesson opens; finishing one saves its score and moves continue on', (tester) async {
    final progress = await pumpPage(tester);

    await tapAndSettle(tester, find.bySemanticsLabel(RegExp(r'^N5 Lesson 2, ')));
    expect(find.text('五10'), findsOneWidget, reason: 'lesson 2 opens although lesson 1 is not done');
    await tapAndSettle(tester, find.byTooltip('Close lesson'));

    await tapAndSettle(tester, find.bySemanticsLabel(RegExp(r'^N5 Lesson 1, ')));
    for (var i = 0; i < 9; i++) {
      await tapAndSettle(tester, find.text('Next'));
    }
    await tapAndSettle(tester, find.text('Start quiz'));
    for (var i = 0; i < 10; i++) {
      await tapAndSettle(tester, find.byKey(const ValueKey('option-0')));
      await tapAndSettle(tester, find.text(i == 9 ? 'See result' : 'Next'));
    }
    await tapAndSettle(tester, find.text('Done'));

    final score = (await progress.load())['vocab-n5-l1']!.score!;
    expect(find.text('10 / 23 words learned'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^N5 Lesson 1, .*, 10 words, done, ${(score * 10).round()}/10')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp(r'^N5 Lesson 2, .*, continue')), findsOneWidget);
  });

  testWidgets("a vocabulary lesson's cards can be marked forgotten", (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: VocabularyScreen(progress: VocabProgress(), loadWords: () async => words, forgotten: ForgottenWords()),
      ),
    );
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.bySemanticsLabel(RegExp(r'^N5 Lesson 1, ')));
    expect(find.byTooltip('Mark as forgotten'), findsOneWidget);
  });
}
