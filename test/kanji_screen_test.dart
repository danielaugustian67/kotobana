import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kotobana/core/svg/svg_path.dart';
import 'package:kotobana/features/kanji/kanji_practice_screen.dart';
import 'package:kotobana/features/kanji/kanji_screen.dart';
import 'package:kotobana/features/kanji/kanji_writing.dart';
import 'package:kotobana/features/kanji/stroke_scorer.dart';
import 'package:kotobana/features/learn/kanji_path.dart';
import 'package:kotobana/features/profile/daily_stats.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  final all = parseKanjiStrokes(File('assets/data/kanji_strokes.json').readAsStringSync());
  final strokes = {
    for (final k in ['日', '本', '人']) k: all[k]!,
  };
  final kanji = [
    const KanjiEntry('日', 5, [('日本', 'にほん')], ['ニチ', 'ジツ'], ['ひ', '-び', '-か']),
    const KanjiEntry('本', 5, [('本', 'ほん')]),
    const KanjiEntry('人', 4, [('人', 'ひと')]),
  ];

  Future<void> tapAndSettle(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  /// Writes the first [count] strokes of [k] on the writing area, following the KanjiVG paths.
  Future<void> write(WidgetTester tester, String k, [int? count]) async {
    final area = tester.getRect(find.bySemanticsLabel(RegExp('^Writing area for $k')));
    final scale = area.width / box;
    for (final d in strokes[k]!.take(count ?? 99)) {
      final pts = resamplePath(parseSvgPath(d), 24);
      final g = await tester.startGesture(area.topLeft + pts.first * scale);
      for (final p in pts.skip(1)) {
        await g.moveTo(area.topLeft + p * scale);
      }
      await g.up();
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  testWidgets('a kanji opens to read and write; writing it well marks it written', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final written = WrittenKanji();
    final stats = DailyStats();
    await tester.pumpWidget(
      MaterialApp(
        home: KanjiScreen(
          written: written,
          stats: stats,
          loadKanji: () async => kanji,
          loadStrokes: () async => strokes,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('0 / 3 kanji written'), findsOneWidget);
    expect(find.text('N5'), findsOneWidget);
    expect(find.text('N4'), findsOneWidget);

    await tapAndSettle(tester, find.bySemanticsLabel(RegExp('^日')));
    expect(find.text('N5 · 1 / 2'), findsOneWidget);
    expect(find.text('4 strokes'), findsOneWidget);
    expect(find.bySemanticsLabel('On reading: ニチ, ジツ'), findsOneWidget);
    expect(find.bySemanticsLabel('Kun reading: ひ, -び, -か'), findsOneWidget);
    expect(find.text('nichi'), findsOneWidget);
    expect(find.text('hi'), findsOneWidget);
    expect(find.text('-bi'), findsOneWidget);
    expect(find.text('にほん  nihon', findRichText: true), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Hear 日本, にほん')), findsOneWidget);

    await write(tester, '日', 3); // a stroke short: no auto check, Check names the count
    await tapAndSettle(tester, find.text('Check'));
    expect(find.text('This kanji has 4 strokes; you drew 3.'), findsOneWidget);
    await tapAndSettle(tester, find.text('Try again'));

    await write(tester, '日');
    expect(find.text('Well written!'), findsOneWidget);
    expect(await written.load(), {'日'});
    // Each kanji written well is a right answer for XP and the streak, again or not.
    await tapAndSettle(tester, find.text('Clear'));
    await write(tester, '日');
    final day = (await stats.load()).values.single;
    expect((day.answered, day.correct, day.xp), (2, 2, 2));

    await tapAndSettle(tester, find.byTooltip('Next kanji'));
    expect(find.text('N5 · 2 / 2'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('1 / 3 kanji written'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^日, written')), findsOneWidget);
  });

  testWidgets('practice shows a given meaning and says each kanji\'s first word when it shows', (tester) async {
    final spoken = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: KanjiPracticeScreen(
          kanji: kanji.take(2).toList(),
          start: 0,
          strokes: strokes,
          written: const {},
          onWritten: (_) {},
          meanings: const {'日': 'sun; day'},
          speak: (r) async => spoken.add(r),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('sun; day'), findsOneWidget);
    expect(spoken, ['にほん']);
    await tapAndSettle(tester, find.byTooltip('Next kanji'));
    expect(spoken, ['にほん', 'ほん']);
  });
}
