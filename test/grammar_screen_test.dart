import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kotobana/features/grammar/grammar_data.dart';
import 'package:kotobana/features/grammar/grammar_screen.dart';
import 'package:kotobana/features/vocab/vocab_progress.dart';

GrammarPoint point(int level, int i) =>
    GrammarPoint('p$level-$i', level, '〜{前|まえ}$i', 'meaning $level-$i', 'form', 'note', [
      GrammarExample('{本|ほん}を / {読|よ}む$i', 'hon o / yomu', 'Sentence one $level-$i.'),
      GrammarExample('{水|みず}を / {飲|の}む$i', 'mizu o / nomu', 'Sentence two $level-$i.'),
    ], const GrammarBlank('___', ['a', 'b', 'c', 'd'], 0));

final points = [for (var i = 0; i < 6; i++) point(5, i), point(4, 0)];

Future<void> tapAndSettle(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  Future<VocabProgress> pumpPage(WidgetTester tester, {Future<List<GrammarPoint>> Function()? load}) async {
    final progress = VocabProgress(kind: 'grammar');
    await tester.pumpWidget(
      MaterialApp(
        home: GrammarScreen(progress: progress, loadPoints: load ?? () async => points),
      ),
    );
    await tester.pumpAndSettle();
    return progress;
  }

  testWidgets('lists lessons by level, all open, first to continue', (tester) async {
    await pumpPage(tester);
    expect(find.text('0 / 7 patterns learned'), findsOneWidget);
    expect(find.text('N5'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp(r'^N5 Lesson 1, 〜前（まえ）0 · 〜前（まえ）1 · 〜前（まえ）2 · 〜前（まえ）3, 4 patterns, continue')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp(r'^N5 Lesson 2, .*, 2 patterns, new')), findsOneWidget);
    await tester.scrollUntilVisible(find.text('N4'), 200);
    expect(find.bySemanticsLabel(RegExp(r'^N4 Lesson 1, .*, 1 pattern, new')), findsOneWidget);
  });

  testWidgets('finishing a lesson saves it and moves continue on', (tester) async {
    final progress = await pumpPage(tester);
    await tapAndSettle(tester, find.bySemanticsLabel(RegExp(r'^N5 Lesson 2, ')));
    expect(find.text('meaning 5-4'), findsOneWidget, reason: 'lesson 2 opens although lesson 1 is not done');
    await tapAndSettle(tester, find.text('Next'));
    await tapAndSettle(tester, find.text('Start quiz'));
    for (var q = 0; q < 6; q++) {
      if (find.text('Check').evaluate().isNotEmpty) {
        for (var i = 0; find.byKey(ValueKey('chunk-$i')).evaluate().isNotEmpty; i++) {
          await tapAndSettle(tester, find.byKey(ValueKey('chunk-$i')));
        }
        await tapAndSettle(tester, find.text('Check'));
      } else {
        await tapAndSettle(tester, find.byKey(const ValueKey('option-0')));
      }
      await tapAndSettle(tester, find.text(q == 5 ? 'See result' : 'Next'));
    }
    await tapAndSettle(tester, find.text('Done'));

    final score = (await progress.load())['grammar-n5-l2']!.score!;
    expect(find.text('2 / 7 patterns learned'), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('^N5 Lesson 2, .*, 2 patterns, done, ${(score * 2).round()}/2')),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel(RegExp(r'^N5 Lesson 1, .*, continue')), findsOneWidget);
  });

  testWidgets('a level file that fails to load shows the error', (tester) async {
    await pumpPage(tester, load: () async => throw const FormatException('bad json'));
    expect(find.text("Couldn't load grammar."), findsOneWidget);
  });
}
