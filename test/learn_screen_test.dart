import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SemanticsData, SemanticsNode;
import 'package:flutter/semantics.dart' show SemanticsAction;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kotobana/features/grammar/grammar_data.dart';
import 'package:kotobana/features/learn/goal_screen.dart';
import 'package:kotobana/features/learn/kanji_path.dart';
import 'package:kotobana/features/learn/learn_screen.dart';
import 'package:kotobana/features/learn/path_goals.dart';
import 'package:kotobana/features/vocab/vocab_data.dart';
import 'package:kotobana/features/vocab/vocab_lesson_screen.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  String read(String name) => File('assets/data/$name').readAsStringSync();
  final words = VocabWord.parse(read('vocab.json'));
  final kanji = KanjiEntry.parse(read('kanji.json'));
  final n5Points = GrammarPoint.parse(read('grammar_n5.json'), 5);
  final n5Goals = PathGoal.parse(read('path_n5.json'), 5);
  final three = n5Goals.take(3).toList();
  List<String> ids(PathGoal g) => [for (final s in goalSteps(g, words: words, kanji: kanji, points: n5Points)) s.id];

  // Seeded through the storage mock: VocabProgress.complete chains a static future that outlives a test's zone.
  void seed(Iterable<String> done) => FlutterSecureStorage.setMockInitialValues({
    'path_progress': jsonEncode({
      'lessons': {
        for (final id in done)
          id: {'status': 'done', 'score': 1, 'completed_at': null, 'client_updated_at': '2026-11-28T00:00:00Z'},
      },
    }),
  });

  Future<void> pumpPath(WidgetTester tester, {List<PathGoal>? goals, List<GrammarPoint>? points}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LearnScreen(
            loadData: () async => (words: words, kanji: kanji, points: points ?? n5Points, goals: goals ?? three),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the Learn tab shows a header per level that has goals', (tester) async {
    final points = [...n5Points, GrammarPoint.parse(read('grammar_n5.json'), 4).firstWhere((p) => p.id == 'desu')];
    final goals = [
      n5Goals.first,
      ...PathGoal.parse(
        '[{"id":"goal-n4-test","title":"Test four","canDo":"x","words":["あいさつ","間|あいだ"],"kanji":[],'
        '"grammar":["desu"],"sentences":[]}]',
        4,
      ),
    ];
    await pumpPath(tester, goals: goals, points: points);
    expect(find.text('Everyday life'), findsOneWidget);
    expect(find.text('Getting around'), findsOneWidget);
    expect(find.text('LEVEL N5'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Test four, ')), findsOneWidget);
    expect(find.text('Fluent'), findsNothing);
  });

  testWidgets('the path shows a node per goal with its state', (tester) async {
    seed([...ids(three[0]), ids(three[1]).first]);
    await pumpPath(tester);
    expect(find.bySemanticsLabel('Introduce yourself, 6 of 6, reached'), findsOneWidget);
    expect(find.bySemanticsLabel('Your family, 1 of 6'), findsOneWidget);
    expect(find.bySemanticsLabel('What is this?, 0 of 6'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.star_fill), findsOneWidget); // goal 2 is current
    expect(find.byIcon(CupertinoIcons.checkmark_alt), findsOneWidget); // goal 1 is reached
  });

  testWidgets("Start opens the goal's next lesson", (tester) async {
    await pumpPath(tester);
    await tester.tap(find.bySemanticsLabel('Your family, 0 of 6'));
    await tester.pumpAndSettle();
    expect(find.text('Next: Words · 0/6'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('START'));
    await tester.pumpAndSettle();
    expect(find.byType(VocabLessonScreen), findsOneWidget);
  });

  testWidgets('See all steps opens the goal screen', (tester) async {
    await pumpPath(tester);
    await tester.tap(find.bySemanticsLabel('Your family, 0 of 6'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('See all steps'));
    await tester.pumpAndSettle();
    expect(find.byType(GoalScreen), findsOneWidget);
  });

  testWidgets('a reached goal offers Review', (tester) async {
    seed(ids(three[0]));
    await pumpPath(tester);
    await tester.tap(find.bySemanticsLabel('Introduce yourself, 6 of 6, reached'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('START'), findsNothing);
    await tester.tap(find.bySemanticsLabel('REVIEW'));
    await tester.pumpAndSettle();
    expect(find.byType(GoalScreen), findsOneWidget);
  });

  testWidgets('leaving a lesson unfinished changes nothing', (tester) async {
    await pumpPath(tester);
    await tester.tap(find.bySemanticsLabel('Introduce yourself, 0 of 6'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('START'));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(VocabLessonScreen))).pop();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('START'), findsNothing); // the card closed
    expect(find.bySemanticsLabel('Introduce yourself, 0 of 6'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with every goal reached no node is current', (tester) async {
    seed([for (final g in three) ...ids(g)]);
    await pumpPath(tester);
    expect(find.byIcon(CupertinoIcons.star_fill), findsNothing);
    expect(find.byIcon(CupertinoIcons.checkmark_alt), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the current node carries a START bubble and titles stay off the path', (tester) async {
    await pumpPath(tester);
    expect(find.text('START'), findsOneWidget); // the bubble over goal 1
    expect(find.text('Your family'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Your family, 0 of 6'));
    await tester.pumpAndSettle();
    expect(find.text('Your family'), findsOneWidget); // in the card
  });

  testWidgets('a screen reader meets no unlabelled tap target on the path', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpPath(tester);
    await tester.tap(find.bySemanticsLabel('Your family, 0 of 6'));
    await tester.pumpAndSettle();
    final silent = <SemanticsData>[];
    bool walk(SemanticsNode n) {
      final d = n.getSemanticsData();
      if (d.hasAction(SemanticsAction.tap) && d.label.isEmpty) silent.add(d);
      n.visitChildren(walk);
      return true;
    }

    walk(tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!);
    expect(silent, isEmpty);
    handle.dispose();
  });

  testWidgets('a long title fits its card on a narrow screen', (tester) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final long = PathGoal.parse(
      '[{"id":"goal-n5-long","title":"A very long goal title that keeps going and going","canDo":"x",'
      '"words":["名前"],"kanji":[],"grammar":["desu"],"sentences":[]}]',
      5,
    );
    await pumpPath(tester, goals: [...three, ...long]);
    await tester.tap(find.bySemanticsLabel(RegExp('^A very long goal title')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
