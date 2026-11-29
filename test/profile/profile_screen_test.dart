import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kotobana/features/profile/daily_stats.dart';
import 'package:kotobana/features/profile/profile_screen.dart';
import 'package:kotobana/features/profile/reminders.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final today = DateTime(2026, 11, 29, 10);

  Future<({DailyStats stats, List<int> logouts})> pump(WidgetTester tester, {int days = 0, int reviews = 0}) async {
    FlutterSecureStorage.setMockInitialValues({});
    var now = today;
    final stats = DailyStats(clock: () => now);
    for (var i = days - 1; i >= 0; i--) {
      now = today.subtract(Duration(days: i));
      await stats.lesson();
    }
    now = today;
    if (reviews > 0) await stats.review(answered: reviews, correct: reviews - 1);
    final logouts = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProfileScreen(name: 'Aiko', stats: stats, clock: () => today, onLogout: () => logouts.add(1)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return (stats: stats, logouts: logouts);
  }

  testWidgets('a new learner: level 1, no streak, empty stamp book', (tester) async {
    await pump(tester);
    expect(find.text('Aiko'), findsOneWidget);
    expect(find.text('Level 1'), findsOneWidget);
    expect(find.text('0 XP · 100 to level 2'), findsOneWidget);
    expect(find.text('Start your streak today'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('studied')), findsNothing);
  });

  testWidgets('three days of lessons: streak, level, stamps and totals', (tester) async {
    await pump(tester, days: 3, reviews: 4);
    expect(find.text('3'), findsWidgets);
    expect(find.text('day streak'), findsOneWidget);
    // 3 lessons (30 XP) + 3 right answers.
    expect(find.text('33 XP · 67 to level 2'), findsOneWidget);
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('studied')), findsNWidgets(3));
    await tester.scrollUntilVisible(find.text('Accuracy'), 200);
    expect(find.text('75%'), findsOneWidget);
  });

  testWidgets('the stamp book pages back a month', (tester) async {
    await pump(tester, days: 1);
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(find.text('October 2026'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('studied')), findsNothing);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_left_rounded)).onPressed, isNotNull);
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    expect(find.text('November 2026'), findsOneWidget);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_right_rounded)).onPressed, isNull);
  });

  testWidgets('the reminder switch saves 19:00; off removes it', (tester) async {
    await pump(tester);
    await tester.scrollUntilVisible(find.byType(Switch), 200);
    await tester.ensureVisible(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(await Reminders().time(), ReminderTime.suggested);
    expect(find.text('19:00'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(await Reminders().time(), isNull);
  });

  testWidgets('XP today against the daily goal; choosing another goal saves it', (tester) async {
    await pump(tester, days: 1);
    await tester.scrollUntilVisible(find.text('Daily goal'), 200);
    expect(find.text('Today · 10 / 20 XP'), findsOneWidget);
    await tester.tap(find.text('Serious\n40 XP'));
    await tester.pumpAndSettle();
    expect(find.text('Today · 10 / 40 XP'), findsOneWidget);
    expect(await DailyGoal.load(), DailyGoal.serious);
  });

  testWidgets('Log out calls back', (tester) async {
    final r = await pump(tester);
    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log out'));
    expect(r.logouts, [1]);
  });

  testWidgets('a level reached is celebrated with its seal', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showLevelUp(context, const XpGain(xp: 10, total: 105, today: 10)),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text('Level 2!'), findsOneWidget);
    expect(find.text('+10 XP · 195 XP to level 3'), findsOneWidget);
    await tester.tap(find.text('Nice!'));
    await tester.pumpAndSettle();
    expect(find.text('Level 2!'), findsNothing);
  });

  test('levels: XP to next level', () => expect(xpForLevel(levelOf(33) + 1) - 33, 67));
}
