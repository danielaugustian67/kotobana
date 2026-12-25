import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show ByteData, rootBundle;

import '../grammar/furigana.dart' show inlineReadings;
import '../grammar/grammar_data.dart' show GrammarExample;
import '../vocab/vocab_progress.dart' show LessonResult;

class ReadingQuestion {
  const ReadingQuestion(this.q, this.options, this.answer, this.from);
  final String q;

  /// 4 English answers; [answer] is the right one.
  final List<String> options;
  final int answer;

  /// Index of the sentence that holds the answer, highlighted once answered.
  final int from;
}

/// Points at the sentence that holds [q]'s answer. Japanese only: its romaji can spell a name that is the answer.
String readingHint(ReadingPassage p, ReadingQuestion q) {
  final s = p.sentences[q.from];
  return 'The answer is in this sentence: ${inlineReadings(s.ja).replaceAll(' ', '')}';
}

/// A short text from `assets/data/reading_n<level>.json`: a title and sentences in `{kanji|kana}` markup with
/// spaces between words, each with romaji and English, then questions about it.
class ReadingPassage {
  const ReadingPassage(this.id, this.level, this.type, this.title, this.sentences, this.questions);
  final String id;
  final int level;

  /// sign, notice, message or story.
  final String type;
  final String title;
  final List<GrammarExample> sentences;
  final List<ReadingQuestion> questions;

  static List<ReadingPassage> parse(String json, int level) => [
    for (final p in (jsonDecode(json) as List).cast<Map<String, dynamic>>())
      ReadingPassage(
        p['id'] as String,
        level,
        p['type'] as String,
        p['title'] as String,
        [
          for (final s in (p['sentences'] as List).cast<Map<String, dynamic>>())
            GrammarExample(s['ja'] as String, s['romaji'] as String, s['en'] as String),
        ],
        [
          for (final q in (p['questions'] as List).cast<Map<String, dynamic>>())
            ReadingQuestion(
              q['q'] as String,
              (q['options'] as List).cast<String>(),
              q['answer'] as int,
              q['from'] as int,
            ),
        ],
      ),
  ];

  /// Every level that has a file, N5 → N1. A missing file is skipped; a broken one throws.
  static Future<List<ReadingPassage>> loadAll() async {
    final all = <ReadingPassage>[];
    for (final level in [5, 4, 3, 2, 1]) {
      final ByteData bytes;
      try {
        bytes = await rootBundle.load('assets/data/reading_n$level.json');
      } on Object {
        continue; // level not written yet
      }
      all.addAll(parse(utf8.decode(bytes.buffer.asUint8List()), level));
    }
    return all;
  }
}

class ReadingLesson {
  const ReadingLesson(this.id, this.level, this.number, this.passage);
  final String id;
  final int level;

  /// 1-based within its level.
  final int number;
  final ReadingPassage passage;
}

/// One lesson per passage, in file order, N5 → N1.
// shortcut: ids are positions, so inserting a passage mid-file shifts saved progress; append only, or key by id.
List<ReadingLesson> buildReadingLessons(List<ReadingPassage> all) => [
  for (final level in [5, 4, 3, 2, 1])
    for (final (i, p) in all.where((p) => p.level == level).indexed)
      ReadingLesson('reading-n$level-l${i + 1}', level, i + 1, p),
];

/// Finished lessons, optionally of one level.
int readPassages(List<ReadingLesson> lessons, Map<String, LessonResult> results, {int? level}) =>
    lessons.where((l) => (level == null || l.level == level) && results[l.id]?.status == 'done').length;

/// The same questions with their options in a new order; [ReadingQuestion.answer] follows the right one.
List<ReadingQuestion> shuffleOptions(List<ReadingQuestion> questions, math.Random random) => [
  for (final q in questions)
    () {
      final order = [for (var i = 0; i < q.options.length; i++) i]..shuffle(random);
      return ReadingQuestion(q.q, [for (final i in order) q.options[i]], order.indexOf(q.answer), q.from);
    }(),
];

final _markup = RegExp(r'\{([^|{}]+)\|([^|{}]+)\}');
final _kanji = RegExp('[一-鿿㐀-䶿々]');

/// Rule breaks in content, one line each; empty when every passage is fine.
List<String> readingProblems(List<ReadingPassage> passages) {
  final out = <String>[];
  final seen = <String>{};
  for (final p in passages) {
    void bad(String what) => out.add('N${p.level} ${p.id}: $what');
    if (!seen.add(p.id)) bad('same id as another passage');
    if (!const {'sign', 'notice', 'message', 'story'}.contains(p.type)) bad('unknown type ${p.type}');
    for (final t in [p.title, for (final s in p.sentences) s.ja]) {
      final bare = t.replaceAll(_markup, '');
      if (t.trim().isEmpty) bad('empty text');
      if (_kanji.hasMatch(bare)) bad('kanji without furigana in "$t"');
      if (RegExp(r'[{}|]').hasMatch(bare)) bad('broken {kanji|kana} markup in "$t"');
    }
    for (final s in p.sentences) {
      if (s.romaji.trim().isEmpty || s.en.trim().isEmpty) bad('missing romaji or English for "${s.ja}"');
    }
    if (p.sentences.length < 2 || p.sentences.length > 8) bad('needs 2 to 8 sentences');
    if (p.questions.length < 3 || p.questions.length > 4) bad('needs 3 or 4 questions');
    for (final q in p.questions) {
      if (q.options.length != 4 || q.options.toSet().length != 4) bad('"${q.q}" needs 4 different options');
      if (q.answer < 0 || q.answer >= q.options.length) bad('"${q.q}" answer out of range');
      if (q.from < 0 || q.from >= p.sentences.length) bad('"${q.q}" points at no sentence');
    }
  }
  return out;
}
