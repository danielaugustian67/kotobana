import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kotobana/features/grammar/grammar_data.dart';
import 'package:kotobana/features/listening/listening_data.dart';
import 'package:kotobana/features/speaking/speaking_data.dart';
import 'package:kotobana/features/speaking/speaking_lesson_screen.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;

  const student = GrammarExample('{私|わたし}は / {学生|がくせい}です。', 'watashi wa / gakusei desu', 'I am a student.');
  const book = GrammarExample('これは / {本|ほん}です。', 'kore wa / hon desu', 'This is a book.');
  const lesson = ListeningLesson('speaking-n5-l1', 5, 1, [student, book]);

  test('recognizer text is compared without punctuation, katakana as hiragana', () {
    expect(normalizeSpoken('ワタシ は、学生です。'), 'わたしは学生です');
    expect(heardChars('わたしは', 'わしは'), [true, false, true, true]);
    expect(heardChars('abc', ''), [false, false, false]);
  });

  test('a sentence heard in kanji or in kana both count, a wrong one does not', () {
    expect(matchSpoken(student.ja, '私は学生です').score, 1);
    expect(matchSpoken(student.ja, 'わたしはがくせいです').score, 1);
    expect(matchSpoken(student.ja, 'わたしはがくせいです').target, 'わたしはがくせいです');
    expect(matchSpoken(student.ja, 'あなたは先生です').passed, isFalse);
    expect(matchSpoken(student.ja, '').score, 0);
    expect(buildListeningLessons([], kind: 'speaking'), isEmpty);
  });

  Future<void> tapAndSettle(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<List<double?>> open(
    WidgetTester tester,
    Future<String> Function() listen, {
    Future<void> Function()? stop,
    void Function(int tried, int said)? onProgress,
  }) async {
    final popped = <double?>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => popped.add(
              await Navigator.of(context).push<double>(
                MaterialPageRoute(
                  builder: (_) => SpeakingLessonScreen(
                    lesson: lesson,
                    speak: (_, {slow = false}) async {},
                    listen: listen,
                    stop: stop ?? () async {},
                    onProgress: onProgress,
                  ),
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tapAndSettle(tester, find.text('open'));
    return popped;
  }

  testWidgets('a wrong try asks to try again, the best try counts, a skipped sentence does not', (tester) async {
    final answers = ['あなたは先生です', '私は学生です'];
    final popped = await open(tester, () async => answers.removeAt(0));
    expect(find.text('Say it in Japanese', findRichText: true), findsNothing);
    expect(find.text('I am a student.'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);

    await tapAndSettle(tester, find.bySemanticsLabel('Speak'));
    expect(find.byKey(const ValueKey('spoken-retry')), findsOneWidget);
    expect(find.text('Heard: あなたは先生です'), findsOneWidget);

    await tapAndSettle(tester, find.bySemanticsLabel('Speak'));
    expect(find.byKey(const ValueKey('spoken-pass')), findsOneWidget);
    expect(find.text('100% · Well said!'), findsOneWidget);

    await tapAndSettle(tester, find.text('Next'));
    expect(find.text('This is a book.'), findsOneWidget);
    await tapAndSettle(tester, find.text('Skip'));
    expect(find.text('1/2'), findsOneWidget);
    await tapAndSettle(tester, find.text('Done'));
    expect(popped, [0.5]);
  });

  testWidgets('without speech recognition the user checks themselves', (tester) async {
    final popped = await open(tester, () => Future.error(StateError('no recognizer')));
    await tapAndSettle(tester, find.bySemanticsLabel('Speak'));
    expect(find.textContaining('not available on this device'), findsOneWidget);
    await tapAndSettle(tester, find.text('I said it'));
    await tapAndSettle(tester, find.text('Not yet, skip'));
    await tapAndSettle(tester, find.text('Done'));
    expect(popped, [0.5]);
  });

  testWidgets('tapping the mic while listening ends it with what was heard', (tester) async {
    final hearing = Completer<String>();
    await open(tester, () => hearing.future, stop: () async => hearing.complete('私は学生です'));
    await tester.tap(find.bySemanticsLabel('Speak'));
    await tester.pump();
    expect(find.text('Listening… tap the mic when you are done'), findsOneWidget);
    await tapAndSettle(tester, find.bySemanticsLabel('Listening'));
    expect(find.byKey(const ValueKey('spoken-pass')), findsOneWidget);
  });

  testWidgets('skipping every sentence asks to try again and does not count the lesson', (tester) async {
    final popped = await open(tester, () async => '');
    await tapAndSettle(tester, find.text('Skip'));
    await tapAndSettle(tester, find.text('Skip'));
    expect(find.text('Try again'), findsOneWidget);
    expect(find.text('Say at least half the sentences to finish the lesson.'), findsOneWidget);
    await tapAndSettle(tester, find.text('Done'));
    expect(popped, [null]);
  });

  testWidgets('Previous goes back a sentence; a sentence said counts once', (tester) async {
    final popped = await open(tester, () async => '私は学生です');
    expect(find.byTooltip('Previous'), findsNothing, reason: 'nothing before the first sentence');
    await tapAndSettle(tester, find.bySemanticsLabel('Speak'));
    await tapAndSettle(tester, find.text('Next'));
    await tapAndSettle(tester, find.byTooltip('Previous'));
    expect(find.text('I am a student.'), findsOneWidget);
    await tapAndSettle(tester, find.text('Skip'));
    await tapAndSettle(tester, find.text('Skip'));
    expect(find.text('1/2'), findsOneWidget);
    expect(find.byTooltip('Previous'), findsNothing, reason: 'the result is final');
    await tapAndSettle(tester, find.text('Done'));
    expect(popped, [0.5]);
  });

  testWidgets('Skip speaking finishes the step with what was said so far', (tester) async {
    final popped = await open(tester, () async => '');
    await tapAndSettle(tester, find.text('Skip speaking'));
    expect(popped, [0.0]);
  });

  testWidgets('progress counts sentences spoken, not skipped ones, and each once', (tester) async {
    final seen = <(int, int)>[];
    final answers = ['あなたは先生です', '私は学生です'];
    await open(tester, () async => answers.removeAt(0), onProgress: (tried, said) => seen.add((tried, said)));
    await tapAndSettle(tester, find.bySemanticsLabel('Speak'));
    await tapAndSettle(tester, find.bySemanticsLabel('Speak'));
    await tapAndSettle(tester, find.text('Next'));
    await tapAndSettle(tester, find.text('Skip'));
    expect(seen, [(1, 0), (1, 1)]);
  });

  testWidgets('closing before the result pops null', (tester) async {
    final popped = await open(tester, () async => '');
    await tapAndSettle(tester, find.byTooltip('Close lesson'));
    expect(popped, [null]);
  });
}
