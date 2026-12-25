import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/learn/goal_check.dart';
import 'package:kotobana/features/notes/notes.dart';

void main() {
  late Notes notes;
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  tearDown(() => Notes.current = null);

  Future<void> openPractice(WidgetTester tester) async {
    notes = Notes.current = Notes(); // here, not in setUp: its futures must run on the test's clock
    await tester.pumpWidget(
      const MaterialApp(
        home: GoalCheckScreen(
          color: Colors.pink,
          questions: [
            CheckQuestion('Meaning', '猫', ['cat', 'dog'], 0),
          ],
        ),
      ),
    );
  }

  testWidgets('write, edit and delete a note without leaving the practice', (tester) async {
    await openPractice(tester);
    await tester.tap(find.text('cat')); // answered; must still be there afterwards
    await tester.pump();

    await tester.tap(find.byTooltip('Notes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No notes yet'), findsOneWidget);
    await tester.tap(find.text('New note'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'neko = cat\nlooks like 苗');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('neko = cat'), findsOneWidget);
    expect(find.text('looks like 苗'), findsOneWidget);

    await tester.tap(find.text('neko = cat'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'edited');
    await tester.tapAt(const Offset(400, 5)); // closed by tapping outside: kept all the same
    await tester.pumpAndSettle();
    expect(find.text('edited'), findsOneWidget);
    expect((await notes.load()).single.text, 'edited');

    await tester.tap(find.byTooltip('Delete note'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('edited'), findsOneWidget);
    await tester.tap(find.byTooltip('Delete note'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.textContaining('No notes yet'), findsOneWidget);

    await tester.tapAt(const Offset(400, 5));
    await tester.pumpAndSettle();
    expect(find.text('猫'), findsOneWidget);
    expect(find.text('No notes yet'), findsNothing);
  });

  testWidgets('a note being written is saved when the app goes to the background', (tester) async {
    await openPractice(tester);
    await tester.tap(find.byTooltip('Notes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New note'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'half a thought');
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    expect((await notes.load()).single.text, 'half a thought');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('a full note says so and keeps what was written', (tester) async {
    await openPractice(tester);
    await tester.tap(find.byTooltip('Notes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New note'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'fits');
    await tester.enterText(find.byType(TextField), 'あ' * 3000);
    await tester.pumpAndSettle();
    expect(find.textContaining('This note is full'), findsOneWidget);
    expect(find.text('fits'), findsOneWidget);
  });
}
