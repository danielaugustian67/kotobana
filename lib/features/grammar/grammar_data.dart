import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show ByteData, rootBundle;

import 'furigana.dart' show inlineReadings;

/// One run of text; [reading] is its hiragana when [text] is kanji (`{写真|しゃしん}`), null otherwise.
class Ruby {
  const Ruby(this.text, [this.reading]);
  final String text;
  final String? reading;
}

final _markup = RegExp(r'\{([^|{}]+)\|([^|{}]+)\}');
final _kanji = RegExp('[一-鿿㐀-䶿々]');
final _kana = RegExp('[぀-ヿ一-鿿]');
final _bracketed = RegExp(r'\([^()]*\)');

/// `{写真|しゃしん}を` → [Ruby('写真', 'しゃしん'), Ruby('を')]. Keeps `/` as text.
List<Ruby> rubiesOf(String marked) {
  final out = <Ruby>[];
  var at = 0;
  for (final m in _markup.allMatches(marked)) {
    if (m.start > at) out.add(Ruby(marked.substring(at, m.start)));
    out.add(Ruby(m[1]!, m[2]));
    at = m.end;
  }
  if (at < marked.length) out.add(Ruby(marked.substring(at)));
  return out;
}

/// An example sentence's chunks: split on `/`, trimmed.
List<String> chunkTextsOf(String marked) => [for (final c in marked.split('/')) c.trim()];
List<List<Ruby>> chunksOf(String marked) => [for (final c in chunkTextsOf(marked)) rubiesOf(c)];

/// The sentence as shown, without markup or chunk marks: `写真を撮って`.
String plainOf(String marked) => chunkTextsOf(marked).join().replaceAllMapped(_markup, (m) => m[1]!);

/// The sentence in kana, for text-to-speech: `しゃしんをとって`.
String kanaOf(String marked) => chunkTextsOf(marked).join().replaceAllMapped(_markup, (m) => m[2]!);

class GrammarExample {
  const GrammarExample(this.ja, this.romaji, this.en, [this.words = const []]);
  final String ja;

  /// Chunked with `/` like [ja].
  final String romaji;
  final String en;

  /// Word by word, in order: (marked Japanese, romaji, English meaning). Particles get a role in brackets: `(topic)`.
  final List<(String, String, String)> words;
}

class GrammarBlank {
  const GrammarBlank(this.ja, this.options, this.answer);

  /// Contains `___` once.
  final String ja;
  final List<String> options;
  final int answer;
}

/// One grammar pattern from `assets/data/grammar_n<level>.json`. Japanese fields use `{kanji|kana}` markup.
class GrammarPoint {
  const GrammarPoint(
    this.id,
    this.level,
    this.pattern,
    this.meaning,
    this.form,
    this.note,
    this.examples,
    this.blank, [
    this.romaji = '',
  ]);
  final String id;
  final int level;
  final String pattern;

  /// [pattern] in romaji, shown under it: `A wa B desu`. Empty when not written yet.
  final String romaji;
  final String meaning;

  /// [form] and [note] are English for readers who can't read kana: Japanese appears as romaji, kana in brackets.
  final String form;
  final String note;
  final List<GrammarExample> examples;
  final GrammarBlank blank;

  static List<GrammarPoint> parse(String json, int level) => [
    for (final p in (jsonDecode(json) as List).cast<Map<String, dynamic>>())
      GrammarPoint(
        p['id'] as String,
        level,
        p['pattern'] as String,
        p['meaning'] as String,
        p['form'] as String,
        p['note'] as String,
        [
          for (final e in (p['examples'] as List).cast<Map<String, dynamic>>())
            GrammarExample(e['ja'] as String, e['romaji'] as String, e['en'] as String, [
              for (final w in (e['words'] as List? ?? const []).cast<List>())
                (w[0] as String, w[1] as String, w[2] as String),
            ]),
        ],
        GrammarBlank(
          p['blank']['ja'] as String,
          (p['blank']['options'] as List).cast<String>(),
          p['blank']['answer'] as int,
        ),
        p['romaji'] as String? ?? '',
      ),
  ];

  /// Every level that has a file, N5 → N1. A missing file is skipped; a broken one throws.
  static Future<List<GrammarPoint>> loadAll() async {
    final all = <GrammarPoint>[];
    for (final level in [5, 4, 3, 2, 1]) {
      final ByteData bytes;
      try {
        bytes = await rootBundle.load('assets/data/grammar_n$level.json');
      } on Object {
        continue; // level not written yet
      }
      all.addAll(parse(utf8.decode(bytes.buffer.asUint8List()), level));
    }
    return all;
  }
}

class GrammarLesson {
  const GrammarLesson(this.id, this.level, this.number, this.points);
  final String id;
  final int level;

  /// 1-based within its level.
  final int number;
  final List<GrammarPoint> points;
}

const pointsPerLesson = 4;

/// Lessons of 4 patterns, one level each, N5 → N1, in file order.
List<GrammarLesson> buildGrammarLessons(List<GrammarPoint> all) => [
  for (final level in [5, 4, 3, 2, 1])
    for (final (i, points) in _chunks([
      for (final p in all)
        if (p.level == level) p,
    ]).indexed)
      GrammarLesson('grammar-n$level-l${i + 1}', level, i + 1, points),
];

Iterable<List<GrammarPoint>> _chunks(List<GrammarPoint> points) sync* {
  for (var i = 0; i < points.length; i += pointsPerLesson) {
    yield points.sublist(i, math.min(i + pointsPerLesson, points.length));
  }
}

enum GrammarQuizKind { blank, order, meaning }

class GrammarQuestion {
  const GrammarQuestion(this.point, this.kind, this.example, this.options, this.answer);
  final GrammarPoint point;
  final GrammarQuizKind kind;

  /// The sentence asked about, for [GrammarQuizKind.order] and [GrammarQuizKind.meaning].
  final GrammarExample? example;

  /// Blank: its options, shuffled. Order: the example's chunks, shuffled. Meaning: 4 English sentences.
  final List<String> options;

  /// Index of the right option; -1 for order, which [orderIsRight] checks.
  final int answer;
}

/// Right when the tapped chunks make the same sentence, so two identical chunks may swap places.
bool orderIsRight(GrammarQuestion q, List<String> tapped) => plainOf(tapped.join()) == plainOf(q.example!.ja);

final _noise = RegExp(r'[\s。、．，,.!?！？「」『』（）()・…〜~]');

/// Hiragana, without spaces or punctuation, so heard or typed text and the sentence compare char by char.
String normalizeSpoken(String s) => String.fromCharCodes(
  s.replaceAll(_noise, '').runes.map((c) => c >= 0x30A1 && c <= 0x30F6 ? c - 0x60 : c), // katakana → hiragana
);

/// An order question answered by typing: the sentence as written, all in kana or in romaji; spaces, punctuation
/// and case aside.
// shortcut: whole-sentence forms only; a mix (私はがくせいです) is marked wrong. Compare per chunk if learners ask.
bool typedIsRight(GrammarQuestion q, String typed) {
  final e = q.example!;
  String latin(String s) => s.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
  final t = normalizeSpoken(typed);
  if (t.isEmpty) return false;
  return t == normalizeSpoken(plainOf(e.ja)) ||
      t == normalizeSpoken(kanaOf(e.ja)) ||
      (latin(typed).isNotEmpty && latin(typed) == latin(e.romaji));
}

/// Per pattern: a blank, an order and a meaning question, all shuffled.
List<GrammarQuestion> buildGrammarQuiz(GrammarLesson lesson, List<GrammarPoint> levelPoints, math.Random random) {
  final quiz = <GrammarQuestion>[];
  for (final p in lesson.points) {
    final b = p.blank;
    final blankOptions = [...b.options]..shuffle(random);
    quiz.add(GrammarQuestion(p, GrammarQuizKind.blank, null, blankOptions, blankOptions.indexOf(b.options[b.answer])));

    final examples = [...p.examples]..shuffle(random);
    final ordered = examples.first;
    quiz.add(GrammarQuestion(p, GrammarQuizKind.order, ordered, chunkTextsOf(ordered.ja)..shuffle(random), -1));

    final asked = examples.length > 1 ? examples[1] : examples.first;
    final distractors = {
      for (final other in levelPoints)
        if (other.id != p.id)
          for (final e in other.examples)
            if (e.en != asked.en) e.en,
    }.toList()..shuffle(random);
    final options = distractors.take(3).toList();
    options.insert(random.nextInt(options.length + 1), asked.en);
    quiz.add(GrammarQuestion(p, GrammarQuizKind.meaning, asked, options, options.indexOf(asked.en)));
  }
  return quiz..shuffle(random);
}

/// A nudge toward [q]'s answer: what the pattern means and what the missing word does, never the answer itself.
String grammarHint(GrammarQuestion q) {
  final p = q.point;
  final means = 'This pattern means "${p.meaning}".';
  switch (q.kind) {
    case GrammarQuizKind.blank:
      final answer = plainOf(p.blank.options[p.blank.answer]);
      final role = [for (final e in p.examples) ...e.words]
          .where((w) => plainOf(w.$1) == answer && !w.$3.contains(answer))
          .map((w) => w.$3)
          .firstOrNull;
      return switch (role) {
        null => means,
        final r when r.startsWith('(') => '$means The missing word is a small marker. Its job here: $r.',
        final r => '$means The missing word means "$r".',
      };
    case GrammarQuizKind.order:
      return '$means The first word is "${q.example!.romaji.trim().split(RegExp(r'[\s/]+')).first}".';
    case GrammarQuizKind.meaning:
      return 'It uses ${inlineReadings(p.pattern)}, which means "${p.meaning}".';
  }
}

/// Rule breaks in content, one line each; empty when every pattern is fine.
List<String> grammarProblems(List<GrammarPoint> points) {
  final out = <String>[];
  final seen = <String>{};
  for (final p in points) {
    void bad(String what) => out.add('N${p.level} ${p.id}: $what');
    if (!seen.add(p.id)) bad('duplicate id');
    final texts = [
      p.pattern,
      p.meaning,
      p.form,
      p.note,
      p.blank.ja,
      ...p.blank.options,
      for (final e in p.examples) ...[e.ja, e.romaji, e.en],
    ];
    for (final t in texts) {
      if (t.trim().isEmpty) bad('empty text');
      final bare = t.replaceAll(_markup, '');
      if (_kanji.hasMatch(bare)) bad('kanji without furigana in "$t"');
      if (RegExp(r'[{}|]').hasMatch(bare)) bad('broken {kanji|kana} markup in "$t"');
    }
    for (final t in [p.meaning, p.form, p.note]) {
      var outside = t;
      while (outside.contains(_bracketed)) {
        outside = outside.replaceAll(_bracketed, '');
      }
      if (_kana.hasMatch(outside)) bad('Japanese outside brackets in "$t": write romaji, kana in (brackets)');
    }
    if (p.examples.length < 2) bad('fewer than 2 examples');
    for (final e in p.examples) {
      if (chunkTextsOf(e.ja).length != chunkTextsOf(e.romaji).length) bad('romaji chunks differ from "${e.ja}"');
      if (chunkTextsOf(e.ja).any((c) => c.isEmpty)) bad('empty chunk in "${e.ja}"');
      // The words must spell the sentence, minus chunk marks, spaces and punctuation. No words: no breakdown shown.
      if (e.words.isNotEmpty && e.words.map((w) => w.$1).join() != e.ja.replaceAll(RegExp(r'[/\s。、？！「」]'), '')) {
        bad('words do not spell "${e.ja}"');
      }
      if (e.words.isNotEmpty &&
          e.words.map((w) => w.$2).join(' ') != e.romaji.replaceAll('/', ' ').split(RegExp(r'\s+')).join(' ')) {
        bad('word romaji differs from "${e.romaji}"');
      }
      if (e.words.any((w) => w.$3.trim().isEmpty)) bad('word without meaning in "${e.ja}"');
    }
    if ('___'.allMatches(p.blank.ja).length != 1) bad('blank needs exactly one ___');
    if (p.blank.options.length != 4 || p.blank.options.toSet().length != 4) bad('blank needs 4 different options');
    if (p.blank.answer < 0 || p.blank.answer >= p.blank.options.length) bad('blank answer out of range');
  }
  return out;
}
