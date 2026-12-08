import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kotobana/core/audio/background_music.dart';
import 'package:kotobana/features/grammar/grammar_data.dart';
import 'package:kotobana/features/home/home_screen.dart';
import 'package:kotobana/features/profile/daily_stats.dart';
import 'package:kotobana/features/learn/kanji_path.dart';
import 'package:kotobana/features/learn/path_goals.dart';
import 'package:kotobana/features/vocab/vocab_data.dart';
import 'package:kotobana/features/splash/splash_screen.dart';
import 'package:kotobana/features/vocab/vocab_lesson_screen.dart';

void main() {
  // No network in tests; fall back to the default font.
  GoogleFonts.config.allowRuntimeFetching = false;
  // The menus count every level's grammar file; the Home cards still show N5's fixed totals.
  final grammar = [
    for (final l in [5, 4, 3, 2, 1])
      if (File('assets/data/grammar_n$l.json') case final f when f.existsSync())
        ...jsonDecode(f.readAsStringSync()) as List,
  ];
  final patterns = grammar.length;
  // The real path data, parsed here: rootBundle's file reads never finish inside a widget test's fake time.
  String read(String name) => File('assets/data/$name').readAsStringSync();
  final pathData = (
    words: VocabWord.parse(read('vocab.json')),
    kanji: KanjiEntry.parse(read('kanji.json')),
    points: GrammarPoint.parse(read('grammar_n5.json'), 5),
    goals: PathGoal.parse(read('path_n5.json'), 5),
  );
  Widget home() => MaterialApp(
    home: HomeScreen(name: 'Guest', loadPathData: () async => pathData),
  );
  final sentences = grammar.fold<int>(0, (n, p) => n + (p['examples'] as List).length);

  testWidgets('Splash shows title and actions', (tester) async {
    var google = 0, email = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: SplashScreen(onGoogle: () => google++, onEmail: () => email++),
      ),
    );

    expect(find.text('Kotobana'), findsOneWidget);
    expect(find.text('Japanese Learning'), findsOneWidget);

    await tester.tap(find.text('Continue with Google'));
    await tester.tap(find.text('Continue with Email'));
    expect((google, email), (1, 1));
  });

  testWidgets("On the web, Google's own button takes the Google row, as wide as the row", (tester) async {
    double? width;
    await tester.pumpWidget(
      MaterialApp(
        home: SplashScreen(
          onEmail: () {},
          googleButton: (w) {
            width = w;
            return const Text('Google button');
          },
        ),
      ),
    );
    expect(find.text('Google button'), findsOneWidget);
    expect(find.text('Continue with Google'), findsNothing);
    expect(find.text('Continue with Email'), findsOneWidget);
    expect(width, 340); // the buttons' max width on the 800 px test screen
  });

  testWidgets('Home shows greeting, progress and lessons', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HomeScreen(name: 'Guest')));

    expect(find.text('Guest'), findsOneWidget);
    expect(find.text("This week’s lessons"), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('Review'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Listening'), 200);
    expect(find.text('Listening'), findsOneWidget);
    expect(tester.takeException(), isNull); // no layout overflow
  });

  testWidgets("Continue shows the learning path's next step and starts it", (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(home());
    await tester.pumpAndSettle();
    expect(find.text('Do you eat a lot?'), findsNothing);
    expect(find.text('N5 · Goal 1'), findsOneWidget);
    expect(find.text('Introduce yourself'), findsOneWidget);
    expect(find.text('Next: Words · 0/6'), findsOneWidget);
    await tester.tap(find.text('Introduce yourself'));
    await tester.pumpAndSettle();
    expect(find.byType(VocabLessonScreen), findsOneWidget);
  });

  testWidgets("This week's lessons counts path steps done since Monday", (tester) async {
    final now = DateTime.now();
    final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
    String at(DateTime d) => d.toUtc().toIso8601String();
    Map<String, Object?> step(DateTime d) => {
      'status': 'done',
      'score': 1,
      'completed_at': at(d),
      'client_updated_at': at(d),
    };
    FlutterSecureStorage.setMockInitialValues({
      'path_progress': jsonEncode({
        'lessons': {
          'goal-n5-intro-vocab': step(monday),
          'goal-n5-intro-kanji': step(now),
          'goal-n5-intro-grammar': step(monday.subtract(const Duration(minutes: 1))), // last week
        },
      }),
    });
    await tester.pumpWidget(home());
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Weekly lessons'), findsOneWidget);
    expect(tester.getSemantics(find.bySemanticsLabel('Weekly lessons')).value, '2 of 5');
    await tester.tap(find.text('Keep going!'));
    await tester.pumpAndSettle();
    expect(find.text('Learning Path'), findsOneWidget);
  });

  testWidgets('Continue moves on once a goal is reached', (tester) async {
    final done = {
      for (final step in ['vocab', 'kanji', 'grammar', 'listening', 'speaking', 'check'])
        'goal-n5-intro-$step': {
          'status': 'done',
          'score': 1,
          'completed_at': null,
          'client_updated_at': '2026-11-29T00:00:00Z',
        },
    };
    FlutterSecureStorage.setMockInitialValues({
      'path_progress': jsonEncode({'lessons': done}),
    });
    await tester.pumpWidget(home());
    await tester.pumpAndSettle();
    expect(find.text('N5 · Goal 2'), findsOneWidget);
    expect(find.text('Your family'), findsOneWidget);
  });

  testWidgets('See all next to Continue opens the Learn tab', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(home());
    await tester.pumpAndSettle();
    await tester.tap(find.text('See all'));
    await tester.pumpAndSettle();
    expect(find.text('Learning Path'), findsOneWidget);
    expect(find.text('Coming soon'), findsNothing);
  });

  testWidgets('Vocabulary opens its lesson list and shows real N5 progress', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: HomeScreen(name: 'Guest')));
    await tester.pumpAndSettle();

    final row = find.text('Vocabulary');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    expect(find.text('0/694'), findsOneWidget);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Coming soon'), findsNothing);
    expect(find.text('0 / 8466 words learned'), findsOneWidget);
  });

  testWidgets('Grammar opens its lesson list and shows real N5 progress', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: HomeScreen(name: 'Guest')));
    await tester.pumpAndSettle();

    final row = find.text('Grammar');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    expect(find.text('0/82'), findsOneWidget);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Coming soon'), findsNothing);
    expect(find.text('0 / $patterns patterns learned'), findsOneWidget);
  });

  testWidgets('Speaking opens its lesson list and shows real N5 progress', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: HomeScreen(name: 'Guest')));
    await tester.pumpAndSettle();

    final row = find.text('Speaking');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Coming soon'), findsNothing);
    expect(find.text('0 / $sentences sentences said'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^N5 Lesson 1, 10 sentences')), findsOneWidget);
  });

  testWidgets('Listening opens its lesson list and shows real N5 progress', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: HomeScreen(name: 'Guest')));
    await tester.pumpAndSettle();

    final row = find.text('Listening');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    expect(find.text('0/246'), findsNWidgets(2), reason: 'Listening and Speaking');
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Coming soon'), findsNothing);
    expect(find.text('0 / $sentences sentences understood'), findsOneWidget);
  });

  testWidgets('Reading opens its passage list and shows real N5 progress', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: HomeScreen(name: 'Guest')));
    await tester.pumpAndSettle();

    final row = find.text('Reading');
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    expect(find.text('0/20'), findsOneWidget);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Coming soon'), findsNothing);
    expect(find.text('0 / 100 texts read'), findsOneWidget, reason: 'all levels N5-N1');
  });

  testWidgets('Music button mutes and remembers it', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    // No audio plugin in tests: the player fails to start and the app carries on without music.
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(name: 'Guest', music: BackgroundMusic()),
      ),
    );

    await tester.tap(find.byTooltip('Mute music'));
    await tester.pump();
    expect(find.byTooltip('Play music'), findsOneWidget);
    expect(await const FlutterSecureStorage().read(key: 'music_muted'), 'true');
  });

  testWidgets('Hero image changes every minute', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HomeScreen(name: 'Guest')));

    expect(find.bySemanticsLabel(RegExp('^Girl in a kimono')), findsOneWidget);
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('^Girl in a kimono')), findsNothing);
    expect(find.bySemanticsLabel(RegExp('^Boy and a cat')), findsOneWidget);
  });

  testWidgets('the hero shows the streak and XP today; the bell opens the daily goal and reminder', (tester) async {
    await DailyStats().lesson();
    await tester.pumpWidget(const MaterialApp(home: HomeScreen(name: 'Guest')));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('1-day streak, 10 of 20 XP today'), findsOneWidget);

    await tester.tap(find.byTooltip('Daily goal and reminder'));
    await tester.pumpAndSettle();
    expect(find.text('Daily goal'), findsOneWidget);
    expect(find.text('Daily reminder'), findsOneWidget);
    await tester.tap(find.text('Relaxed\n10 XP'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 20)); // close the sheet
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('1-day streak, 10 of 10 XP today'), findsOneWidget);
  });

  testWidgets('Bottom tabs switch pages and Profile logs out', (tester) async {
    var loggedOut = false;
    // Earlier Home tests left a kanji.json load in rootBundle's cache that can't finish in this test.
    rootBundle.clear();
    await tester.pumpWidget(
      MaterialApp(
        // The Learn path's START tag bounces forever otherwise.
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(disableAnimations: true), child: child!),
        home: HomeScreen(name: 'Guest', onLogout: () => loggedOut = true),
      ),
    );

    FlutterSecureStorage.setMockInitialValues({});
    await tester.tap(find.text('Learn'));
    await tester.pump();
    // kanji.json decodes on a background isolate (Home's kanji count started it), which needs real time.
    for (var i = 0; i < 100 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Learning Path'), findsOneWidget);

    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    expect(find.text('Free practice'), findsOneWidget);
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('Level 1'), findsOneWidget);
    // To the end, so the button clears the floating tab bar.
    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Log out'));
    expect(loggedOut, isTrue);

    await tester.tap(find.text('Home'));
    await tester.pump();
    expect(find.text("This week’s lessons"), findsOneWidget);
  });
}
