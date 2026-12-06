import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kotobana/features/notes/floating_note.dart';
import 'package:kotobana/features/notes/notes.dart';
import 'package:kotobana/features/notes/notes_screen.dart';

const lesson = NoteTopic('grammar-n5-1', 'Grammar N5 · Lesson 1');

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  late Notes notes;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    FloatingNotes.enabled.value = true;
  });
  tearDown(() {
    FloatingNotes.notes.value = null;
    FloatingNotes.enabled.value = false;
  });

  /// Signs in inside the test body: a store made in setUp would queue its writes outside the test's fake async.
  void signIn() => FloatingNotes.notes.value = notes = Notes(userId: 'u1');

  Future<void> pump(WidgetTester tester, Widget home) async {
    await tester.pumpWidget(
      MaterialApp(navigatorKey: FloatingNotes.navigatorKey, builder: FloatingNoteLayer.wrap, home: home),
    );
    await tester.pumpAndSettle();
  }

  Widget lessonScreen() => const NoteTopicScope(
    topic: lesson,
    child: Scaffold(body: Center(child: Text('lesson'))),
  );

  testWidgets('the note opened in a lesson is saved under that lesson', (tester) async {
    signIn();
    await pump(tester, lessonScreen());
    await tester.tap(find.byTooltip('Open notes'));
    await tester.pumpAndSettle();
    expect(find.text('Grammar N5 · Lesson 1'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'て-form + いる = ongoing');
    await tester.tap(find.byTooltip('Close notes'));
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsNothing);
    expect(await notes.body(lesson.id), 'て-form + いる = ongoing');
  });

  testWidgets('outside a lesson it is the general note, and it reopens with its text', (tester) async {
    signIn();
    await notes.edit(NoteTopic.general, 'remember to review');
    await pump(tester, const Scaffold(body: Text('home')));
    await tester.tap(find.byTooltip('Open notes'));
    await tester.pumpAndSettle();
    expect(find.text('General notes'), findsOneWidget);
    expect(find.text('remember to review'), findsOneWidget);
  });

  testWidgets('a lesson opened under the open panel switches the note, saving the old one', (tester) async {
    signIn();
    await pump(tester, const Scaffold(body: Text('home')));
    await tester.tap(find.byTooltip('Open notes'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'general idea');

    FloatingNotes.navigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => lessonScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Grammar N5 · Lesson 1'), findsOneWidget);
    expect(await notes.body(NoteTopic.general.id), 'general idea');
  });

  testWidgets('no button when turned off, signed out, or on the Notes screen', (tester) async {
    signIn();
    await pump(tester, lessonScreen());
    expect(find.byTooltip('Open notes'), findsOneWidget);

    FloatingNotes.enabled.value = false;
    await tester.pump();
    expect(find.byTooltip('Open notes'), findsNothing);

    FloatingNotes.enabled.value = true;
    FloatingNotes.notes.value = null;
    await tester.pump();
    expect(find.byTooltip('Open notes'), findsNothing);

    FloatingNotes.notes.value = notes;
    FloatingNotes.navigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => NotesScreen(notes: notes)));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Open notes'), findsNothing);
  });

  testWidgets('the Notes screen lists lesson notes and deletes one', (tester) async {
    signIn();
    await notes.edit(lesson, 'particles');
    await pump(tester, NotesScreen(notes: notes, clock: () => DateTime(2026, 12, 6, 12)));
    expect(find.text('General notes'), findsOneWidget);
    expect(find.text('Grammar N5 · Lesson 1'), findsOneWidget);
    expect(find.text('particles'), findsOneWidget);

    await tester.tap(find.byTooltip('Delete note'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('particles'), findsNothing);
    expect(await notes.body(lesson.id), '');
  });

  test('note dates read as a time today and a day otherwise', () {
    final now = DateTime(2026, 12, 6, 15);
    expect(noteDate(DateTime(2026, 12, 6, 9, 5), now), '09:05');
    expect(noteDate(DateTime(2026, 12, 3), now), '3 Dec');
    expect(noteDate(DateTime(2025, 1, 9), now), '9 Jan 2025');
  });
}
