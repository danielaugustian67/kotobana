import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/vocab/vocab_data.dart';

List<VocabWord> words(int level, int n, {String prefix = 'w'}) => [
  for (var i = 0; i < n; i++) VocabWord('$prefix$level-$i', 'よみ$level-$i', level, 'meaning $level-$i'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('known wrong N5 glosses are fixed', () {
    final n5 = {
      for (final w in VocabWord.parse(File('assets/data/vocab.json').readAsStringSync()))
        if (w.level == 5) '${w.word}|${w.reading}': w.meaning,
    };
    expect(n5['見る|みる'], 'to see; to look; to watch');
    expect(n5['なる|なる'], 'to become');
    expect(n5['はく|はく'], 'to put on (shoes, trousers)');
    expect(n5['あまり|あまり'], 'not very (with a negative)');
    expect(n5['差す|さす'], 'to put up (an umbrella)');
    expect(n5['はし|はし'], 'chopsticks');
    expect(n5.keys.where((k) => k.startsWith('見る 観る')), isEmpty);
  });

  test('parse reads [word, reading, level, meaning] rows', () {
    final w = VocabWord.parse('[["会う","あう",5,"to meet"]]').single;
    expect((w.word, w.reading, w.level, w.meaning), ('会う', 'あう', 5, 'to meet'));
  });

  test('lessons hold 10 words of one level, N5 first, every word once', () {
    final all = [...words(4, 3), ...words(5, 23)];
    final lessons = buildVocabLessons(all);
    expect(lessons.map((l) => l.id), ['vocab-n5-l1', 'vocab-n5-l2', 'vocab-n5-l3', 'vocab-n4-l1']);
    expect(lessons.map((l) => l.words.length), [10, 10, 3, 3]);
    expect(lessons.map((l) => l.number), [1, 2, 3, 1]);
    for (final l in lessons) {
      expect(l.words.every((w) => w.level == l.level), isTrue);
    }
    expect({for (final l in lessons) ...l.words}, all.toSet());
  });

  test('quiz asks every word with a meaning once, cycling meaning, audio and word questions', () {
    final level = words(5, 30);
    final noMeaning = VocabWord('空', 'から', 5, '');
    final lesson = VocabLesson('vocab-n5-l1', 5, 1, [...level.take(9), noMeaning]);
    final quiz = buildQuiz(lesson, [...level, noMeaning], math.Random(1));

    expect(quiz.map((q) => q.word).toSet(), level.take(9).toSet(), reason: 'a word without a meaning is not quizzed');
    expect(quiz.map((q) => q.kind), [for (var i = 0; i < 9; i++) QuizKind.values[i % 3]]);
    for (final q in quiz) {
      expect(q.options.toSet().length, 4, reason: q.word.word);
      expect(q.options[q.answer], q.kind == QuizKind.word ? q.word.word : q.word.meaning, reason: '${q.kind}');
      expect(q.options, isNot(contains('')));
    }
  });

  test('the bundled asset has 694 N5 words in 70 lessons', () async {
    final lessons = buildVocabLessons(await VocabWord.load());
    expect(lessons.where((l) => l.level == 5).length, 70);
    expect(lessons.where((l) => l.level == 5).fold(0, (n, l) => n + l.words.length), 694);
    expect(lessons.first.words.first.meaning, contains('to meet'));
  });

  test('every word has a meaning, and none is a swapped pair or a part-of-speech note', () async {
    final words = await VocabWord.load();
    expect(words.where((w) => w.meaning.isEmpty).map((w) => '${w.word}/${w.reading}'), isEmpty);
    expect(words.where((w) => w.reading.startsWith('（')).map((w) => w.word), isEmpty);
    final n5 = {
      for (final w in words)
        if (w.level == 5) '${w.word}|${w.reading}',
    };
    expect(n5, containsAll(['いい|いい', 'よい|よい', 'じゃあ|じゃあ', 'より|より', 'ほう|ほう']));
    expect(n5, isNot(anyOf(contains('いい|よい'), contains('よい|いい'))));
  });

  test("kana words get their own meaning, not a homophone's", () async {
    final m = {
      for (final w in await VocabWord.load())
        if (w.level == 5) w.word: w.meaning,
    };
    expect(m['この'], contains('this'));
    expect(m['また'], contains('again'));
    expect(m['よく'], contains('well'));
    expect(m['ほんとう'], contains('truth'));
    expect(m['どの'], contains('which'));
  });

  test('word questions never offer a second word with the same meaning', () {
    final kanji = VocabWord('美味しい', 'おいしい', 5, 'delicious');
    final kana = VocabWord('おいしい', 'おいしい', 5, 'delicious');
    final pool = [kanji, kana, ...words(5, 3)];
    for (var seed = 0; seed < 20; seed++) {
      final q = buildQuiz(VocabLesson('vocab-n5-l1', 5, 1, [kanji, kana, ...words(5, 1)]), pool, math.Random(seed));
      for (final question in q.where((q) => q.kind == QuizKind.word && q.word.meaning == 'delicious')) {
        expect(question.options.where((o) => o == '美味しい' || o == 'おいしい').length, 1, reason: 'seed $seed');
      }
    }
  });

  test('audio questions never offer the meaning of a word that sounds the same', () {
    final rain = VocabWord('雨', 'あめ', 5, 'rain');
    final candy = VocabWord('飴', 'あめ', 5, 'candy');
    final pool = [rain, candy, ...words(5, 3)];
    for (var seed = 0; seed < 20; seed++) {
      final q = buildQuiz(VocabLesson('vocab-n5-l1', 5, 1, [rain, candy]), pool, math.Random(seed));
      for (final question in q.where((q) => q.kind == QuizKind.audio)) {
        expect(question.options.where((o) => o == 'rain' || o == 'candy').length, 1, reason: 'seed $seed');
      }
    }
  });
}
