import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/grammar/grammar_data.dart';
import 'package:kotobana/features/learn/goal_screen.dart' show LevelData;
import 'package:kotobana/features/learn/kanji_path.dart';
import 'package:kotobana/features/learn/path_goals.dart';
import 'package:kotobana/features/review/forgotten_words.dart';
import 'package:kotobana/features/review/review_data.dart';
import 'package:kotobana/features/vocab/vocab_data.dart';

void main() {
  String read(String name) => File('assets/data/$name').readAsStringSync();
  final LevelData data = (
    words: VocabWord.parse(read('vocab.json')),
    kanji: KanjiEntry.parse(read('kanji.json')),
    points: GrammarPoint.parse(read('grammar_n5.json'), 5),
    goals: PathGoal.parse(read('path_n5.json'), 5),
  );
  final goal1 = goalSteps(data.goals.first, words: data.words, kanji: data.kanji, points: data.points);
  final goalWords = (goal1.first.lesson! as VocabLesson).words;
  final lesson1 = buildVocabLessons(data.words).first;

  test('learnedItems unions path steps and skill lessons', () {
    final learned = learnedItems(
      data,
      pathDone: {'goal-n5-intro-vocab', 'goal-n5-intro-grammar'},
      vocabDone: {lesson1.id},
      grammarDone: {},
      written: {'人'},
    );
    final keys = learned.words.map(wordKey).toList();
    expect(keys.toSet().length, keys.length, reason: 'no duplicates');
    expect(keys.toSet(), {...goalWords.map(wordKey), ...lesson1.words.map(wordKey)});
    expect(learned.points.map((p) => p.id), [
      for (final p in (goal1.firstWhere((s) => s.kind == StepKind.grammar).lesson! as GrammarLesson).points) p.id,
    ]);
    expect(learned.kanji.map((k) => k.kanji), ['人']);
  });

  test('nothing finished: nothing learned', () {
    final learned = learnedItems(data, pathDone: {}, vocabDone: {}, grammarDone: {}, written: {});
    expect([learned.words, learned.kanji, learned.points, learned.sentences], everyElement(isEmpty));
  });

  test('sentences come from finished listening or speaking steps, each once', () {
    final g = data.goals.first;
    final learned = learnedItems(
      data,
      pathDone: {'${g.id}-listening', '${g.id}-speaking'},
      vocabDone: {},
      grammarDone: {},
      written: {},
    );
    expect(learned.sentences.map((s) => s.ja), g.sentences.map((s) => s.ja));
    final lesson = sentencePractice(learned.sentences, math.Random(1));
    expect(lesson.sentences, hasLength(10));
    expect(lesson.sentences.toSet().difference(learned.sentences.toSet()), isEmpty);
  });

  test('practice gives at most 10 questions, fewer when fewer items', () {
    final r = math.Random(1);
    final three = data.words.where((w) => w.level == 5 && w.meaning.isNotEmpty).take(3).toList();
    final thirty = data.words.where((w) => w.level == 5 && w.meaning.isNotEmpty).take(30).toList();
    expect(wordPractice(three, data, r).length, 3);
    final qs = wordPractice(thirty, data, r);
    expect(qs.length, 10);
    for (final q in qs) {
      expect(q.options[q.answer], q.word!.meaning);
      expect(q.prompt, q.word!.word);
      expect(q.options.length, 4);
    }
    // The forgotten list is practised whole.
    expect(wordPractice(thirty, data, r, n: null).map((q) => q.word).toSet(), thirty.toSet());
    final kanji = data.kanji.where((k) => k.level == 5 && k.examples.isNotEmpty).take(12).toList();
    final kq = kanjiPractice(kanji, data, r);
    expect(kq.length, 10);
    for (final q in kq) {
      final k = kanji.firstWhere((k) => k.examples.first.$1 == q.prompt);
      expect(q.options[q.answer], k.examples.first.$2);
      expect(q.reading, k.examples.first.$2);
    }
    final points = data.points.take(2).toList();
    final gq = grammarPractice(points, data, r);
    expect(gq.length, 2);
    for (final q in gq) {
      expect(points.map((p) => p.meaning), contains(q.options[q.answer]));
    }
  });

  test('a word without a meaning never becomes a question', () {
    const blank = VocabWord('ん', 'ん', 5, '');
    final w = data.words.firstWhere((w) => w.level == 5 && w.meaning.isNotEmpty);
    expect(wordPractice([blank, w], data, math.Random(1)).map((q) => q.word), [w]);
  });

  test('forgottenWords skips removed cards; a word the data lacks comes as level 0 with its saved meaning', () {
    final now = DateTime(2026, 11, 29);
    final w = data.words.firstWhere((w) => w.level == 5);
    final gone = data.words.where((w) => w.level == 5).elementAt(1);
    final cards = {
      wordKey(w): ForgottenCard(key: wordKey(w), meaning: w.meaning, created: now, updated: now),
      wordKey(gone): ForgottenCard(key: wordKey(gone), meaning: '', created: now, updated: now, removed: now),
      'ない|ない': ForgottenCard(key: 'ない|ない', meaning: 'x', created: now, updated: now),
    };
    final got = forgottenWords(cards, data);
    expect(got.first, same(w));
    expect([for (final v in got.skip(1)) (v.word, v.reading, v.level, v.meaning)], [('ない', 'ない', 0, 'x')]);
  });

  test('a level-0 word takes its wrong choices from every level', () {
    const w = VocabWord('猫舌', 'ねこじた', 0, 'sensitive to hot food');
    final q = wordPractice([w], data, math.Random(2)).single;
    final all = {for (final x in data.words) x.meaning};
    expect(q.options, contains(w.meaning));
    expect(q.options.where((c) => c != w.meaning).every(all.contains), isTrue);
    expect(q.options.length, greaterThan(1));
  });
}
