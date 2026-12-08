import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show rootBundle;

import 'romaji.dart';

/// One JLPT word from assets/data/vocab.json (built by tool/build_vocab_asset.py).
class VocabWord {
  const VocabWord(this.word, this.reading, this.level, this.meaning);
  final String word;
  final String reading;
  final int level;

  /// English glosses from JMdict (tool/vocab_fixes.py for rows the dataset conversion broke); never empty in the asset.
  final String meaning;

  static List<VocabWord> parse(String json) => [
    for (final r in jsonDecode(json) as List) VocabWord(r[0] as String, r[1] as String, r[2] as int, r[3] as String),
  ];

  // Bytes + utf8 on this isolate: loadString hops to an isolate for big assets, which costs more than it saves here.
  static Future<List<VocabWord>> load() async =>
      parse(utf8.decode((await rootBundle.load('assets/data/vocab.json')).buffer.asUint8List()));
}

class VocabLesson {
  const VocabLesson(this.id, this.level, this.number, this.words);
  final String id;
  final int level;

  /// 1-based within its level.
  final int number;
  final List<VocabWord> words;
}

const wordsPerLesson = 10;

/// Lessons of 10 words, one level each, N5 → N1, in asset order.
List<VocabLesson> buildVocabLessons(List<VocabWord> all) => [
  for (final level in [5, 4, 3, 2, 1])
    for (final (i, words) in _chunks([
      for (final w in all)
        if (w.level == level) w,
    ]).indexed)
      VocabLesson('vocab-n$level-l${i + 1}', level, i + 1, words),
];

Iterable<List<VocabWord>> _chunks(List<VocabWord> words) sync* {
  for (var i = 0; i < words.length; i += wordsPerLesson) {
    yield words.sublist(i, math.min(i + wordsPerLesson, words.length));
  }
}

/// meaning: see the word, pick its meaning. audio: hear the word, pick its meaning. word: see a meaning, pick the word.
/// No kind can be answered by matching a sound to the hiragana shown next to every word.
enum QuizKind { meaning, audio, word }

class QuizQuestion {
  const QuizQuestion(this.word, this.kind, this.options, this.answer);
  final VocabWord word;
  final QuizKind kind;

  /// Words for [QuizKind.word], meanings otherwise.
  final List<String> options;
  final int answer;
}

/// One question per lesson word that has a meaning, shuffled, kinds cycling meaning → audio → word;
/// 3 distractors from [levelWords]. Words without a meaning are taught on their card only.
List<QuizQuestion> buildQuiz(VocabLesson lesson, List<VocabWord> levelWords, math.Random random) {
  final order = [
    for (final w in lesson.words)
      if (w.meaning.isNotEmpty) w,
  ]..shuffle(random);
  return [for (final (i, w) in order.indexed) _question(w, QuizKind.values[i % 3], levelWords, random)];
}

/// A nudge toward [q]'s answer that never names it.
String vocabHint(QuizQuestion q) => switch (q.kind) {
  QuizKind.meaning => meaningHint(q.word.meaning),
  // A loanword's romaji can be its meaning (ペン → pen): then the meaning's first letter instead.
  QuizKind.audio
      when !RegExp(
        r'\b' + RegExp.escape(toRomaji(q.word.reading)) + r'\b',
        caseSensitive: false,
      ).hasMatch(q.word.meaning) =>
    'In romaji it is "${toRomaji(q.word.reading)}". Which meaning fits?',
  QuizKind.audio => meaningHint(q.word.meaning),
  QuizKind.word => firstSoundHint(q.word.reading, word: q.word.word),
};

/// The first letter of an English meaning ("s…" for student, "to m…" for to meet).
String meaningHint(String meaning) {
  final m = meaning.split(';').first.trim();
  final start = m.startsWith('to ') ? m.substring(0, math.min(4, m.length)) : m.substring(0, 1);
  return start.length >= m.length ? 'It is a short, everyday word.' : 'The meaning starts with "$start…".';
}

/// The first sound of a kana [reading], with a small ゃ/ゅ/ょ kept on it (きょ, not き); not when that sound is the
/// whole reading or the whole kana [word].
String firstSoundHint(String reading, {String? word}) {
  final first = RegExp(r'^.[ゃゅょぁぃぅぇぉャュョァィゥェォ]?').stringMatch(reading)!;
  return first.length >= reading.length || first == word
      ? 'It is a very short word, just one sound.'
      : 'It starts with the sound "$first" (${toRomaji(first)}).';
}

QuizQuestion _question(VocabWord w, QuizKind kind, List<VocabWord> pool, math.Random random) {
  String text(VocabWord v) => kind == QuizKind.word ? v.word : v.meaning;
  // A distractor that is also right: 雨/飴 sound the same, 美味しい/おいしい mean the same.
  bool alsoRight(VocabWord v) => switch (kind) {
    QuizKind.audio => v.reading == w.reading,
    QuizKind.word => v.meaning == w.meaning,
    QuizKind.meaning => false,
  };
  final answer = text(w);
  final distractors = {
    for (final v in pool)
      if (text(v).isNotEmpty && text(v) != answer && !alsoRight(v)) text(v),
  }.toList()..shuffle(random);
  final options = distractors.take(3).toList()..insert(random.nextInt(4), answer);
  return QuizQuestion(w, kind, options, options.indexOf(answer));
}
