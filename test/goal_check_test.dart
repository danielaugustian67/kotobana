import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/learn/goal_check.dart';
import 'package:kotobana/features/review/forgotten_words.dart';
import 'package:kotobana/features/vocab/vocab_data.dart';

void main() {
  testWidgets('kana options carry romaji; the reading shows and is heard only once answered', (tester) async {
    final spoken = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: GoalCheckScreen(
          color: Colors.pink,
          speak: (kana, {slow = false}) async => spoken.add(kana),
          questions: const [
            CheckQuestion('How is this read?', '日本', ['ごご', 'にほん', 'しち', 'なまえ'], 1, reading: 'にほん'),
            CheckQuestion('What does this kanji mean?', '日', ['sun; day', 'person', 'name', 'study'], 0),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('nihon'), findsOneWidget, reason: 'romaji under the kana option');
    expect(find.text('gogo'), findsOneWidget);
    expect(find.text('にほん'), findsOneWidget, reason: 'only the option: no furigana before answering');
    expect(spoken, isEmpty);

    await tester.tap(find.text('ごご'));
    await tester.pumpAndSettle();
    expect(find.text('にほん'), findsNWidgets(2), reason: 'the reading is revealed under the prompt');
    expect(find.text('nihon'), findsNWidgets(2));
    expect(spoken, ['にほん']);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('sun; day'), findsOneWidget);
    await tester.tap(find.text('person'));
    await tester.pumpAndSettle();
    expect(spoken, ['にほん'], reason: 'no reading to reveal for a meaning question');
  });

  testWidgets('hiragana shows from the start unless it is the answer; kanji options carry theirs', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GoalCheckScreen(
          color: Colors.pink,
          speak: (kana, {slow = false}) async {},
          questions: const [
            CheckQuestion('What does this word mean?', '学生', ['student', 'teacher'], 0, reading: 'がくせい'),
            CheckQuestion('Which kanji means this?', 'sun; day', ['日', '本'], 0, readings: {'日': 'にち・ひ', '本': 'ほん・もと'}),
            CheckQuestion('What does this word mean?', 'ペン', ['pen', 'book'], 0, reading: 'ペン'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('がくせい'), findsOneWidget);
    expect(find.text('gakusei'), findsOneWidget);
    await tester.tap(find.text('student'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('にち・ひ (nichi・hi)'), findsOneWidget);
    expect(find.text('ほん・もと (hon・moto)'), findsOneWidget);
    await tester.tap(find.text('日'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('ペン'), findsOneWidget, reason: 'a kana word is its own reading');
  });

  testWidgets('a question\'s hint stays folded until Hint is tapped, and folds again on the next one', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: GoalCheckScreen(
          color: Colors.pink,
          speak: (kana, {slow = false}) async {},
          questions: const [
            CheckQuestion('How is this read?', '日本', ['ごご', 'にほん', 'しち', 'なまえ'], 1, hint: 'Put the sounds together.'),
            CheckQuestion(
              'What does this kanji mean?',
              '日',
              ['sun; day', 'person', 'name', 'study'],
              0,
              hint: 'Seen in 日本.',
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Put the sounds together.'), findsNothing);
    await tester.tap(find.text('Hint'));
    await tester.pumpAndSettle();
    expect(find.text('Put the sounds together.'), findsOneWidget);
    await tester.tap(find.text('ごご'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Seen in 日本.'), findsNothing);
    expect(find.text('Hint'), findsOneWidget);
  });

  const meet = VocabWord('会う', 'あう', 5, 'to meet');
  const blue = VocabWord('青', 'あお', 5, 'blue');
  const meetQ = CheckQuestion('What does this word mean?', '会う', ['to meet', 'blue', 'red', 'autumn'], 0, word: meet);
  const blueQ = CheckQuestion('What does this word mean?', '青', ['to meet', 'blue', 'red', 'autumn'], 1, word: blue);
  const kanjiQ = CheckQuestion('How is this read?', '日本', ['ごご', 'にほん', 'しち', 'なまえ'], 1);

  Future<void> check(
    WidgetTester tester,
    List<CheckQuestion> questions,
    ForgottenWords forgotten, {
    bool review = false,
  }) => tester.pumpWidget(
    MaterialApp(
      home: GoalCheckScreen(
        color: Colors.pink,
        speak: (kana, {slow = false}) async {},
        questions: questions,
        forgotten: forgotten,
        review: review,
        passTitle: review ? 'Practice done' : 'Goal reached',
      ),
    ),
  );

  Future<void> answer(WidgetTester tester, String option, String next) async {
    await tester.tap(find.text(option));
    await tester.pumpAndSettle();
    await tester.tap(find.text(next));
    await tester.pumpAndSettle();
  }

  testWidgets('a wrong answer to a word question marks that word; a kanji question marks nothing', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final forgotten = ForgottenWords();
    await check(tester, [meetQ, kanjiQ], forgotten);
    await tester.pumpAndSettle();
    await answer(tester, 'blue', 'Next');
    await answer(tester, 'ごご', 'See result');
    expect((await forgotten.load()).keys, [wordKey(meet)]);
    expect(find.text('会う'), findsOneWidget, reason: 'the result lists the quiz words');
    expect(find.byIcon(CupertinoIcons.bookmark_fill), findsOneWidget);
  });

  testWidgets('review mode counts a right answer and always shows passTitle', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final forgotten = ForgottenWords();
    await forgotten.mark(meet);
    await check(tester, [meetQ, blueQ], forgotten, review: true);
    await tester.pumpAndSettle();
    await answer(tester, 'to meet', 'Next');
    await answer(tester, 'red', 'See result'); // 1/2: below the pass mark
    expect(find.text('Practice done'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    final cards = await forgotten.load();
    expect(cards[wordKey(meet)]!.reps, 1);
    expect(cards[wordKey(blue)]!.onList, isTrue, reason: 'missed in review: on the list');
  });

  testWidgets('closing a review midway keeps the answers given', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final forgotten = ForgottenWords();
    await check(tester, [meetQ, blueQ], forgotten, review: true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('red'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Close check'));
    await tester.pumpAndSettle();
    expect((await forgotten.load())[wordKey(meet)]?.onList, isTrue);
  });
}
