import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/grammar/grammar_data.dart';
import 'package:kotobana/features/learn/kanji_path.dart';
import 'package:kotobana/features/learn/path_goals.dart';
import 'package:kotobana/features/listening/listening_data.dart';
import 'package:kotobana/features/reading/reading_data.dart';
import 'package:kotobana/features/vocab/romaji.dart';
import 'package:kotobana/features/vocab/vocab_data.dart';

void main() {
  String read(String name) => File('assets/data/$name').readAsStringSync();
  final allWords = VocabWord.parse(read('vocab.json'));
  List<VocabWord> wordsOf(int l) => [
    for (final w in allWords)
      if (w.level == l) w,
  ];
  final kanji = KanjiEntry.parse(read('kanji.json'));
  bool has(String name) => File('assets/data/$name').existsSync();
  List<GrammarPoint> pointsOf(int l) => has('grammar_n$l.json') ? GrammarPoint.parse(read('grammar_n$l.json'), l) : [];
  final words = wordsOf(5);

  /// The hint is there and does not say [answer]: not its text, nor (for kana) its romaji as a word.
  void expectSafe(String hint, String answer, String what) {
    expect(hint.trim(), isNotEmpty, reason: what);
    final shown = plainOf(answer);
    // English answers count as whole words: "you" is not given away by "yourself".
    final gives = RegExp(r'[a-zA-Z]').hasMatch(shown)
        ? RegExp(r'\b' + RegExp.escape(shown) + r'\b', caseSensitive: false).hasMatch(hint)
        : hint.contains(shown);
    expect(gives, isFalse, reason: '$what: "$hint" gives "$shown"');
    final romaji = toRomaji(kanaOf(answer));
    if (romaji != shown && romaji.length >= 3) {
      expect(
        RegExp('\\b${RegExp.escape(romaji)}\\b').hasMatch(hint),
        isFalse,
        reason: '$what: "$hint" gives "$romaji"',
      );
    }
  }

  /// Whether [text] has kanji without a reading in （ ） after it.
  bool bareKanji(String text) =>
      RegExp(r'[一-鿿㐀-䶿々]').hasMatch(text.replaceAll(RegExp(r'(?<=in: |, )[^（,]+（[^）]*）|[一-鿿㐀-䶿々]+（[^）]*）'), ''));

  test('vocab hints point the way for every word and question kind', () {
    for (final w in allWords.where((w) => w.meaning.isNotEmpty)) {
      for (final kind in QuizKind.values) {
        final answer = kind == QuizKind.word ? w.word : w.meaning;
        expectSafe(vocabHint(QuizQuestion(w, kind, [answer], 0)), answer, '${w.word} $kind');
        if (kind == QuizKind.word) expectSafe(vocabHint(QuizQuestion(w, kind, [answer], 0)), w.reading, w.word);
      }
    }
    final gakusei = words.firstWhere((w) => w.word == '学生');
    expect(vocabHint(QuizQuestion(gakusei, QuizKind.word, const [], 0)), contains('ga'));
    expect(vocabHint(QuizQuestion(gakusei, QuizKind.audio, const [], 0)), contains('gakusei'));
  });

  test('grammar hints teach the pattern, never the missing word or the meaning asked', () {
    final quiz = [
      for (final l in [5, 4, 3, 2, 1])
        if (pointsOf(l) case final ps when ps.isNotEmpty)
          ...buildGrammarQuiz(GrammarLesson('all', l, 1, ps), ps, math.Random(3)),
    ];
    for (final q in quiz) {
      final hint = grammarHint(q);
      final what = '${q.point.id} ${q.kind}';
      switch (q.kind) {
        case GrammarQuizKind.order:
          expectSafe(hint, q.example!.ja, what);
          expect(hint, isNot(contains(chunkTextsOf(q.example!.romaji).join(' '))), reason: what);
        case _:
          expectSafe(hint, q.options[q.answer], what);
      }
    }
    final desu = quiz.firstWhere((q) => q.point.id == 'desu' && q.kind == GrammarQuizKind.blank);
    expect(grammarHint(desu), contains('topic'));
  });

  test('listening and reading hints help without the translation', () {
    for (final s in [
      for (final l in [5, 4, 3, 2, 1]) ...pointsOf(l).expand((p) => p.examples),
    ]) {
      final hint = listeningHint(ListeningQuestion(s, [s.en], 0));
      expectSafe(hint, s.en, s.ja);
    }
    for (final level in [5, 4, 3, 2, 1]) {
      for (final p in ReadingPassage.parse(read('reading_n$level.json'), level)) {
        for (final q in p.questions) {
          expectSafe(readingHint(p, q), q.options[q.answer], '${p.id}: ${q.q}');
        }
      }
    }
  });

  test('kanji quiz and goal check hints never give the answer', () {
    for (final l in [5, 4, 3, 2, 1].where((l) => has('path_n$l.json'))) {
      final words = wordsOf(l);
      final points = pointsOf(l);
      final levelKanji = [
        for (final k in kanji)
          if (k.level == l) k,
      ];
      final goals = PathGoal.parse(read('path_n$l.json'), l);
      final goalKanji = [for (final g in goals) ...g.kanji];
      for (final g in goals) {
        final steps = goalSteps(g, words: words, kanji: kanji, points: points);
        final questions = [
          ...buildKanjiQuiz(g, levelKanji: levelKanji, levelGoalKanji: goalKanji, random: math.Random(1)),
          for (var seed = 0; seed < 10; seed++)
            ...buildGoalCheck(
              steps,
              levelWords: words,
              levelKanji: levelKanji,
              levelPoints: points,
              random: math.Random(seed),
            ),
        ];
        for (final q in questions) {
          expectSafe(q.hint ?? '', q.options[q.answer], '${q.ask} ${q.prompt}');
          if (q.ask != 'How is this read?') {
            final bare = [
              if (bareKanji(q.prompt) && !(q.reading != null && q.readingIsHelp)) q.prompt,
              for (final o in q.options)
                if (bareKanji(o) && q.readings[o] == null) o,
              if (bareKanji(q.hint ?? '')) q.hint,
            ];
            expect(bare, isEmpty, reason: 'kanji with no hiragana: ${g.id} ${q.ask}');
          }
        }
        if (g.id == 'goal-n5-intro') {
          final nihon = questions.firstWhere((q) => q.prompt == '日本');
          expect(nihon.hint, allOf(contains('nichi'), contains('hon')), reason: 'built from each kanji\'s readings');
        }
      }
    }
  });
}
