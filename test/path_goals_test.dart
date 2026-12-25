import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/grammar/grammar_data.dart';
import 'package:kotobana/features/kanji/kanji_writing.dart';
import 'package:kotobana/features/learn/kanji_path.dart';
import 'package:kotobana/features/learn/path_goals.dart';
import 'package:kotobana/features/vocab/vocab_data.dart';

void main() {
  String read(String name) => File('assets/data/$name').readAsStringSync();
  final words = VocabWord.parse(read('vocab.json'));
  final kanji = KanjiEntry.parse(read('kanji.json'));
  final points = GrammarPoint.parse(read('grammar_n5.json'), 5);
  final goals = PathGoal.parse(read('path_n5.json'), 5);
  final n5Words = [
    for (final w in words)
      if (w.level == 5) w,
  ];
  final n5Kanji = [
    for (final k in kanji)
      if (k.level == 5) k,
  ];
  // Every level that has a goal file; its patterns come from its own grammar file.
  final levels = [
    for (final l in [5, 4, 3, 2, 1])
      if (File('assets/data/path_n$l.json').existsSync()) l,
  ];
  List<PathGoal> goalsOf(int l) => PathGoal.parse(read('path_n$l.json'), l);
  List<GrammarPoint> pointsOf(int l) =>
      File('assets/data/grammar_n$l.json').existsSync() ? GrammarPoint.parse(read('grammar_n$l.json'), l) : [];
  // shortcut: goal counts are pinned per batch while a level is written; drop a level's entry once it is done.
  const goalCounts = <int, int>{4: 46, 3: 94, 2: 85, 1: 104};

  test('goal 1 is unchanged', () {
    final g = goals.first;
    expect(g.id, 'goal-n5-intro');
    expect(g.words, ['私|わたし', '名前', '国', '人', '学生', '先生', '大学', '医者', '仕事', 'あなた']);
    expect([for (final k in g.kanji) k.kanji], ['日', '本', '人', '名', '学', '生']);
    expect(g.grammar, ['desu', 'dewa-arimasen', 'ka', 'no']);
    expect(g.sentences, hasLength(10));
    expect(goalSteps(g, words: words, kanji: kanji, points: points).first.id, 'goal-n5-intro-vocab');
  });

  test('nextStep gives the first step not done', () {
    final steps = goalSteps(goals.first, words: words, kanji: kanji, points: points);
    expect(nextStep(steps, {}), steps[0]);
    expect(nextStep(steps, {steps[0].id, steps[1].id}), steps[2]);
    expect(nextStep(steps, {for (final s in steps) s.id}), isNull);
  });

  test('a word|reading token takes the row of the goal\'s level', () {
    final g = PathGoal.parse(
      '[{"id":"t","title":"T","canDo":"x","words":["いつも|いつも"],"kanji":[],"grammar":[],"sentences":[]}]',
      3,
    ).single;
    final lesson = goalSteps(g, words: words, kanji: kanji, points: points).first.lesson as VocabLesson;
    expect(lesson.words.single.level, 3);
  });

  for (final l in levels) {
    test('the bundled N$l goals follow the content rules', () {
      final goals = goalsOf(l);
      expect(goalProblems(goals, words: words, kanji: kanji, points: pointsOf(l)), isEmpty);
      if (goalCounts[l] case final n?) expect(goals, hasLength(n));
    });
  }

  for (final l in levels) {
    test('the N$l path teaches every N$l word, pattern and kanji once', () {
      final goals = goalsOf(l);
      final used = {for (final g in goals) ...g.words};
      // A pair listed at a lower level too is taught there only.
      final lower = {
        for (final w in words)
          if (w.level > l) '${w.word}|${w.reading}',
      };
      final units = {
        for (final w in words)
          if (w.level == l && w.meaning.isNotEmpty) '${w.word}|${w.reading}',
      }.difference(lower);
      final dropped = l != 5
          ? const <String>{}
          : {
              'キロ|キログラム',
              'キログラム|キロ',
              'キロ|キロメートル',
              'キロメートル|キロ',
              'じゃ|じゃあ',
              'じゃあ|じゃ', //
              'そうして|そして', 'そして|そうして',
            };
      // A goal word without |reading stands for every reading of that word.
      final covered = {
        for (final u in units)
          if (used.contains(u) || used.contains(u.split('|').first)) u,
      };
      expect(units.difference(covered).difference(dropped), isEmpty);
      expect({for (final g in goals) ...g.grammar}, {for (final p in pointsOf(l)) p.id});
      expect(
        {
          for (final g in goals)
            for (final k in g.kanji) k.kanji,
        },
        {
          for (final k in kanji)
            if (k.level == l) k.kanji,
        },
      );
    });
  }

  test('goalProblems catches a bare kanji, a reused word, a word without meaning, a wrong example reading and missing sentences', () {
    final bad = PathGoal.parse('''[
      {"id":"a","title":"A","canDo":"x","words":["名前"],"kanji":[{"kanji":"日","meaning":"day","words":[["一日","いちにち"],["日本","にほん"]]}],"grammar":["desu"],"sentences":[{"ja":"名前です。","romaji":"namae desu","en":"x"}]},
      {"id":"b","title":"B","canDo":"x","words":["名前","ほう"],"kanji":[{"kanji":"本","meaning":"book","words":[["本","ほんX"],["日本","にほん"]]}],"grammar":["ka"],"sentences":[]}
    ]''', 5);
    final problems = goalProblems(bad, words: words, kanji: kanji, points: points).join('\n');
    expect(problems, contains('kanji without furigana'));
    expect(problems, contains('b: 名前 is already in a'));
    expect(problems, contains('ほんX'));
    expect(problems, contains('10 sentences'));
    expect(problems, contains('b: ほう has no meaning')); // its first entry is the ほう|より row
  });

  test('every goal finds its words, kanji and patterns in the data', () {
    for (final l in levels) {
      for (final g in goalsOf(l)) {
        final steps = goalSteps(g, words: words, kanji: kanji, points: pointsOf(l));
        expect(steps.last.kind, StepKind.check);
        expect({for (final s in steps) s.id}, hasLength(steps.length));
      }
    }
    final intro = goalSteps(goals.first, words: words, kanji: kanji, points: points);
    expect((intro.first.lesson as VocabLesson).words.first.reading, 'わたし'); // not the formal わたくし entry
  });

  test('goal kanji keep their readings, show the theme words, and can be written', () {
    final strokes = parseKanjiStrokes(read('kanji_strokes.json'));
    for (final g in [for (final l in levels) ...goalsOf(l)].where((g) => g.kanji.isNotEmpty)) {
      final lesson = goalSteps(g, words: words, kanji: kanji, points: pointsOf(g.level))[1].lesson as List<KanjiEntry>;
      for (final (i, e) in lesson.indexed) {
        expect(e.examples, g.kanji[i].words);
        expect(e.on.isNotEmpty || e.kun.isNotEmpty, isTrue, reason: e.kanji);
        expect(strokes[e.kanji], isNotEmpty, reason: e.kanji);
      }
    }
    final hi = (goalSteps(goals.first, words: words, kanji: kanji, points: points)[1].lesson as List<KanjiEntry>).first;
    expect(hi.on, ['ニチ', 'ジツ']);
  });

  test('a goal without kanji has no Kanji step and its check still asks 10 questions', () {
    final sentences = jsonEncode([
      for (final s in goals.first.sentences) {'ja': s.ja, 'romaji': s.romaji, 'en': s.en},
    ]);
    final g = PathGoal.parse(
      '[{"id":"z","title":"Z","canDo":"x","words":["名前","国","人","学生"],"kanji":[],"grammar":["desu","ka"],'
      '"sentences":$sentences}]',
      5,
    ).single;
    final steps = goalSteps(g, words: words, kanji: kanji, points: points);
    expect(steps.map((s) => s.kind), isNot(contains(StepKind.kanji)));
    expect(steps, hasLength(5));
    expect(stepOpen(steps, 4, {for (final s in steps.take(4)) s.id}), isTrue);
    final check = buildGoalCheck(
      steps,
      levelWords: n5Words,
      levelKanji: n5Kanji,
      levelPoints: points,
      random: math.Random(1),
    );
    expect(check, hasLength(10)); // 4 heard + 4 words (2 more in place of kanji) + 2 patterns
  });

  test('goal check prompts never show raw furigana markup', () {
    final nanimo = goals.firstWhere((g) => g.grammar.contains('nanimo'));
    final steps = goalSteps(nanimo, words: words, kanji: kanji, points: points);
    for (var seed = 0; seed < 5; seed++) {
      final check = buildGoalCheck(
        steps,
        levelWords: n5Words,
        levelKanji: n5Kanji,
        levelPoints: points,
        random: math.Random(seed),
      );
      for (final q in check) {
        expect(q.prompt, isNot(contains('{')), reason: q.ask);
      }
    }
  });

  test('the kanji quiz asks each kanji\'s meaning, the kanji for its meaning and its first word\'s reading', () {
    final g = goals.first;
    final quiz = buildKanjiQuiz(
      g,
      levelKanji: n5Kanji,
      levelGoalKanji: [for (final g in goals) ...g.kanji],
      random: math.Random(2),
    );
    expect(quiz, hasLength(g.kanji.length * 3));
    final sunDay = quiz.firstWhere((q) => q.prompt == 'sun; day');
    expect(sunDay.options[sunDay.answer], '日');
    final goalKanji = [for (final g in goals) ...g.kanji];
    expect(sunDay.options.where((o) => goalKanji.any((k) => k.kanji == o && k.meaning == 'sun; day')), hasLength(1));
    for (final q in quiz) {
      expect(q.options.toSet(), hasLength(4));
    }
    final hi = quiz.firstWhere((q) => q.prompt == '日');
    expect(hi.options[hi.answer], 'sun; day');
    final nihon = quiz.firstWhere((q) => q.prompt == '日本');
    expect(nihon.options[nihon.answer], 'にほん');
    expect(nihon.reading, 'にほん', reason: 'revealed once answered');
    expect(hi.reading, 'にち・ひ', reason: 'a kanji is never shown without hiragana');
    expect(hi.readingIsHelp, isTrue);
    expect(nihon.readingIsHelp, isFalse);
    expect(sunDay.readings['日'], 'にち・ひ');
  });

  test('kanji quiz meaning options come from every goal, so one kanji still gets 4', () {
    final one = PathGoal.parse(
      '[{"id":"o","title":"O","canDo":"x","words":[],"grammar":[],"sentences":[],'
      '"kanji":[{"kanji":"日","meaning":"sun; day","words":[["日本","にほん"],["日本人","にほんじん"]]}]}]',
      5,
    ).single;
    final quiz = buildKanjiQuiz(
      one,
      levelKanji: n5Kanji,
      levelGoalKanji: [for (final g in goals) ...g.kanji],
      random: math.Random(1),
    );
    for (final q in quiz) {
      expect(q.options.toSet(), hasLength(4), reason: q.prompt);
    }
  });

  test('lessons open in order and the check opens last', () {
    final steps = goalSteps(goals.first, words: words, kanji: kanji, points: points);
    expect([for (var i = 0; i < steps.length; i++) stepOpen(steps, i, {})], [true, false, false, false, false, false]);
    final allButCheck = {for (final s in steps.take(5)) s.id};
    expect(stepOpen(steps, 5, allButCheck), isTrue);
    expect(stepOpen(steps, 5, allButCheck..remove(steps[2].id)), isFalse);
  });

  test('the goal check asks 10 questions, 4 of them heard, each with its answer among 4 options', () {
    final steps = goalSteps(goals.first, words: words, kanji: kanji, points: points);
    final check = buildGoalCheck(
      steps,
      levelWords: n5Words,
      levelKanji: n5Kanji,
      levelPoints: points,
      random: math.Random(1),
    );
    expect(check, hasLength(10));
    expect(check.where((q) => q.speak != null), hasLength(4));
    for (final q in check) {
      expect(q.options, hasLength(4));
      expect(q.options.toSet(), hasLength(4));
      expect(q.answer, inInclusiveRange(0, 3));
    }
  });
}
