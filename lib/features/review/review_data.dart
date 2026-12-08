import 'dart:math' as math;

import '../grammar/furigana.dart';
import '../grammar/grammar_data.dart';
import '../learn/goal_check.dart';
import '../learn/goal_screen.dart' show LevelData;
import '../learn/kanji_path.dart';
import '../learn/path_goals.dart';
import '../listening/listening_data.dart';
import '../vocab/vocab_data.dart';
import 'forgotten_words.dart';

/// What the user has finished learning, each item once. [sentences]: of finished listening or speaking steps.
typedef Learned = ({
  List<VocabWord> words,
  List<KanjiEntry> kanji,
  List<GrammarPoint> points,
  List<GrammarExample> sentences,
});

/// Items of finished lessons: Learning Path steps ([pathDone]), the Vocabulary and Grammar menus' lessons
/// ([vocabDone], [grammarDone]) and kanji written in the Kanji menu ([written]).
Learned learnedItems(
  LevelData data, {
  required Set<String> pathDone,
  required Set<String> vocabDone,
  required Set<String> grammarDone,
  required Set<String> written,
}) {
  final words = <String, VocabWord>{};
  final kanji = <String, KanjiEntry>{};
  final points = <String, GrammarPoint>{};
  final sentences = <String, GrammarExample>{};
  for (final g in data.goals) {
    if (!pathDone.any((id) => id.startsWith('${g.id}-'))) continue;
    for (final s in goalSteps(g, words: data.words, kanji: data.kanji, points: data.points)) {
      if (!pathDone.contains(s.id)) continue;
      switch (s.lesson) {
        case final VocabLesson l:
          for (final w in l.words) {
            words.putIfAbsent(wordKey(w), () => w);
          }
        case final List<KanjiEntry> l: // the goal's own theme words, so these come before the menu's
          for (final k in l) {
            kanji.putIfAbsent(k.kanji, () => k);
          }
        case final GrammarLesson l:
          for (final p in l.points) {
            points.putIfAbsent('${p.level}:${p.id}', () => p);
          }
        case final ListeningLesson l:
          for (final s in l.sentences) {
            sentences.putIfAbsent(s.ja, () => s);
          }
      }
    }
  }
  for (final l in buildVocabLessons(data.words)) {
    if (!vocabDone.contains(l.id)) continue;
    for (final w in l.words) {
      words.putIfAbsent(wordKey(w), () => w);
    }
  }
  for (final l in buildGrammarLessons(data.points)) {
    if (!grammarDone.contains(l.id)) continue;
    for (final p in l.points) {
      points.putIfAbsent('${p.level}:${p.id}', () => p);
    }
  }
  for (final k in data.kanji) {
    if (written.contains(k.kanji)) kanji.putIfAbsent(k.kanji, () => k);
  }
  return (
    words: words.values.toList(),
    kanji: kanji.values.toList(),
    points: points.values.toList(),
    sentences: sentences.values.toList(),
  );
}

/// Up to [n] of [items] in random order; all of them when [n] is null.
List<T> _some<T>(Iterable<T> items, math.Random random, int? n) {
  final all = [...items]..shuffle(random);
  return n == null ? all : all.take(n).toList();
}

/// "What does this word mean?" for up to [n] of [words] (all with null); words with no meaning are left out.
List<CheckQuestion> wordPractice(List<VocabWord> words, LevelData data, math.Random random, {int? n = 10}) => [
  for (final w in _some(words.where((w) => w.meaning.isNotEmpty), random, n))
    choiceQuestion(
      random,
      'What does this word mean?',
      w.word,
      w.meaning,
      [
        for (final x in data.words)
          if (w.level == 0 || x.level == w.level) x.meaning, // level 0: from the dictionary, any level fits
      ],
      reading: w.reading,
      hint: meaningHint(w.meaning),
      word: w,
    ),
];

/// "How is this read?" on the first word of up to [n] of [kanji]; kanji with no word are left out.
List<CheckQuestion> kanjiPractice(List<KanjiEntry> kanji, LevelData data, math.Random random, {int n = 10}) => [
  for (final k in _some(kanji.where((k) => k.examples.isNotEmpty), random, n))
    choiceQuestion(
      random,
      'How is this read?',
      k.examples.first.$1,
      k.examples.first.$2,
      [
        for (final x in data.kanji)
          if (x.level == k.level) ...x.examples.map((e) => e.$2),
      ],
      reading: k.examples.first.$2,
      hint: firstSoundHint(k.examples.first.$2, word: k.examples.first.$1),
    ),
];

/// Up to [n] of [sentences] as one lesson, for the listening or speaking practice.
ListeningLesson sentencePractice(List<GrammarExample> sentences, math.Random random, {int n = 10}) =>
    ListeningLesson('review-sentences', 0, 1, _some(sentences, random, n));

/// "What does this pattern mean?" for up to [n] of [points].
List<CheckQuestion> grammarPractice(List<GrammarPoint> points, LevelData data, math.Random random, {int n = 10}) => [
  for (final p in _some(points, random, n))
    choiceQuestion(random, 'What does this pattern mean?', inlineReadings(p.pattern), p.meaning, [
      for (final x in data.points)
        if (x.level == p.level) x.meaning,
    ], hint: 'Example: ${plainOf(p.examples.first.ja)} (${chunkTextsOf(p.examples.first.romaji).join(' ')})'),
];

/// The words on the forgotten list; one the data lacks (marked in the dictionary) comes as level 0 with its saved meaning.
List<VocabWord> forgottenWords(Map<String, ForgottenCard> cards, LevelData data) {
  final byKey = <String, VocabWord>{};
  for (final w in data.words) {
    byKey.putIfAbsent(wordKey(w), () => w);
  }
  return [
    for (final c in cards.values)
      if (c.onList)
        byKey[c.key] ??
            switch (c.key.split('|')) {
              [final word, final reading] => VocabWord(word, reading, 0, c.meaning),
              _ => VocabWord(c.key, c.key, 0, c.meaning),
            },
  ];
}
