import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart' show ByteData, rootBundle;

import '../dictionary/normalize.dart' show katakanaToHiragana;
import '../grammar/furigana.dart';
import '../grammar/grammar_data.dart';
import '../listening/listening_data.dart';
import '../vocab/romaji.dart';
import '../vocab/vocab_data.dart';
import 'goal_check.dart';
import 'kanji_path.dart';

/// One "can do" goal of a level: a few lessons on one theme, then a check.
class PathGoal {
  const PathGoal({
    required this.id,
    required this.level,
    required this.title,
    required this.canDo,
    required this.words,
    required this.kanji,
    required this.grammar,
    required this.sentences,
  });
  final String id;
  final int level;
  final String title;

  /// What the learner can do after it, shown under the title.
  final String canDo;

  /// Words of assets/data/vocab.json (`word|reading` when the word has two entries) and grammar point ids of
  /// `grammar_n<level>.json`.
  final List<String> words;
  final List<GoalKanji> kanji;
  final List<String> grammar;

  /// Heard in the listening lesson and said in the speaking lesson.
  final List<GrammarExample> sentences;

  /// Goals of one `assets/data/path_n<level>.json`, in order.
  static List<PathGoal> parse(String json, int level) => [
    for (final g in jsonDecode(json) as List)
      PathGoal(
        id: g['id'] as String,
        level: level,
        title: g['title'] as String,
        canDo: g['canDo'] as String,
        words: [...(g['words'] as List).cast<String>()],
        kanji: [
          for (final k in g['kanji'] as List)
            GoalKanji(k['kanji'] as String, k['meaning'] as String, [
              for (final w in k['words'] as List) (w[0] as String, w[1] as String),
            ]),
        ],
        grammar: [...(g['grammar'] as List).cast<String>()],
        sentences: [
          for (final e in g['sentences'] as List)
            GrammarExample(e['ja'] as String, e['romaji'] as String, e['en'] as String),
        ],
      ),
  ];

  /// Goals of every `assets/data/path_n<level>.json` there is, N5 first.
  static Future<List<PathGoal>> load() async {
    final all = <PathGoal>[];
    for (final level in [5, 4, 3, 2, 1]) {
      final ByteData bytes;
      try {
        bytes = await rootBundle.load('assets/data/path_n$level.json');
      } on Object {
        continue; // level not written yet
      }
      all.addAll(parse(utf8.decode(bytes.buffer.asUint8List()), level));
    }
    return all;
  }
}

/// A kanji of kanji.json as a goal teaches it: its meaning (kanji.json has none) and words from the goal's theme,
/// shown instead of the file's own examples.
class GoalKanji {
  const GoalKanji(this.kanji, this.meaning, this.words);
  final String kanji;
  final String meaning;

  /// (word, reading); the first one is asked in the quizzes.
  final List<(String, String)> words;
}

enum StepKind { vocab, kanji, grammar, listening, speaking, check }

/// One lesson of a goal, or its check. [lesson] is the skill's own lesson: VocabLesson, `List<KanjiEntry>`,
/// GrammarLesson, ListeningLesson (listening and speaking); null for the check.
class GoalStep {
  const GoalStep(this.id, this.kind, this.title, this.lesson);
  final String id;
  final StepKind kind;
  final String title;
  final Object? lesson;
}

/// The goal's lessons in teaching order, built from the level's data, then its check. Throws when the goal names
/// a word, kanji or pattern the data does not have.
List<GoalStep> goalSteps(
  PathGoal g, {
  required List<VocabWord> words,
  required List<KanjiEntry> kanji,
  required List<GrammarPoint> points,
}) {
  T find<T>(Iterable<T> all, bool Function(T) test, String what) =>
      all.firstWhere(test, orElse: () => throw StateError('${g.id}: no $what'));
  final n = g.level;
  return [
    GoalStep(
      '${g.id}-vocab',
      StepKind.vocab,
      'Words',
      VocabLesson('${g.id}-vocab', n, 1, [
        for (final w in g.words)
          if (w.split('|') case [final word, ...final rest])
            // Only the goal's level: いつも is listed at N5 and N3. No string per row: ~400 goals search 8,500 rows.
            find(words, (x) => x.level == n && x.word == word && (rest.isEmpty || x.reading == rest.first), 'word $w'),
      ]),
    ),
    if (g.kanji.isNotEmpty)
      GoalStep('${g.id}-kanji', StepKind.kanji, 'Kanji', [
        for (final k in g.kanji)
          if (find(kanji, (x) => x.kanji == k.kanji, 'kanji ${k.kanji}') case final e)
            KanjiEntry(e.kanji, e.level, k.words, e.on, e.kun),
      ]),
    GoalStep(
      '${g.id}-grammar',
      StepKind.grammar,
      'Patterns',
      GrammarLesson('${g.id}-grammar', n, 1, [
        for (final id in g.grammar) find(points, (x) => x.id == id && x.level == n, 'pattern $id'),
      ]),
    ),
    GoalStep(
      '${g.id}-listening',
      StepKind.listening,
      'Listen',
      ListeningLesson('${g.id}-listening', n, 1, g.sentences),
    ),
    GoalStep('${g.id}-speaking', StepKind.speaking, 'Speak', ListeningLesson('${g.id}-speaking', n, 1, g.sentences)),
    GoalStep('${g.id}-check', StepKind.check, 'Goal check', null),
  ];
}

/// Lessons open in order; the check opens once every lesson is done.
bool stepOpen(List<GoalStep> steps, int i, Set<String> done) => steps.take(i).every((s) => done.contains(s.id));

/// The step to do next: the first one not done. Null once every step is done.
GoalStep? nextStep(List<GoalStep> steps, Set<String> done) => steps.where((s) => !done.contains(s.id)).firstOrNull;

/// The goal check: mostly hearing the goal's sentences, plus its words, kanji and patterns, shuffled.
List<CheckQuestion> buildGoalCheck(
  List<GoalStep> steps, {
  required List<VocabWord> levelWords,
  required List<KanjiEntry> levelKanji,
  required List<GrammarPoint> levelPoints,
  required math.Random random,
}) {
  CheckQuestion q(
    String ask,
    String prompt,
    String answer,
    Iterable<String> pool, {
    String? speak,
    String? reading,
    String? hint,
    VocabWord? word,
  }) => choiceQuestion(random, ask, prompt, answer, pool, speak: speak, reading: reading, hint: hint, word: word);

  List<T> pick<T>(List<T> all, int n) => ([...all]..shuffle(random)).take(n).toList();
  final lesson = {for (final s in steps) s.kind: s.lesson};
  final words = (lesson[StepKind.vocab] as VocabLesson).words;
  final kanji = (lesson[StepKind.kanji] as List<KanjiEntry>? ?? const []).where((k) => k.examples.isNotEmpty).toList();
  final points = (lesson[StepKind.grammar] as GrammarLesson).points;
  final sentences = (lesson[StepKind.listening] as ListeningLesson).sentences;
  final english = [for (final p in levelPoints) ...p.examples.map((e) => e.en), ...sentences.map((s) => s.en)];
  return [
    for (final s in pick(sentences, 4))
      q(
        'What did you hear?',
        '',
        s.en,
        english,
        speak: kanaOf(s.ja),
        hint: 'You heard: "${chunkTextsOf(s.romaji).join(' ')}".',
      ),
    // A goal without kanji asks two more words, so every check has 10 questions.
    for (final w in pick(words, kanji.isEmpty ? 4 : 2))
      q(
        'What does this word mean?',
        w.word,
        w.meaning,
        levelWords.map((x) => x.meaning),
        reading: w.reading,
        hint: meaningHint(w.meaning),
        word: w,
      ),
    for (final k in pick(kanji, 2))
      q(
        'How is this read?',
        k.examples.first.$1,
        k.examples.first.$2,
        [for (final x in levelKanji) ...x.examples.map((e) => e.$2)],
        reading: k.examples.first.$2,
        hint: _readingHint(k.examples.first.$1, k.examples.first.$2, levelKanji),
      ),
    for (final p in pick(points, 2))
      q(
        'What does this pattern mean?',
        inlineReadings(p.pattern),
        p.meaning,
        levelPoints.map((x) => x.meaning),
        // No English: the example's translation can contain the meaning asked ("who").
        hint:
            'Example: ${inlineReadings(chunkTextsOf(p.examples.first.ja).join())} (${chunkTextsOf(p.examples.first.romaji).join(' ')})',
      ),
  ]..shuffle(random);
}

/// One question with [answer] and 3 others of [pool], shuffled; [word]: the word it asks about, if any.
CheckQuestion choiceQuestion(
  math.Random random,
  String ask,
  String prompt,
  String answer,
  Iterable<String> pool, {
  String? speak,
  String? reading,
  String? hint,
  VocabWord? word,
  Map<String, String> readings = const {},
}) {
  final wrong =
      ({...pool}
            ..remove(answer)
            ..removeWhere((o) => o.isEmpty))
          .toList()
        ..shuffle(random);
  final options = [answer, ...wrong.take(3)]..shuffle(random);
  return CheckQuestion(
    ask,
    prompt,
    options,
    options.indexOf(answer),
    speak: speak,
    reading: reading,
    hint: hint,
    word: word,
    readings: readings,
  );
}

/// The kanji lesson's quiz: each kanji's meaning, the kanji for that meaning and the reading of its first theme
/// word, shuffled. [levelGoalKanji]: every goal's kanji of the level, so a goal of one or two kanji still gets 4
/// options.
List<CheckQuestion> buildKanjiQuiz(
  PathGoal g, {
  required List<KanjiEntry> levelKanji,
  required List<GoalKanji> levelGoalKanji,
  required math.Random random,
}) {
  final readings = [
    for (final k in g.kanji) ...k.words.map((w) => w.$2),
    for (final k in levelKanji) ...k.examples.map((e) => e.$2),
  ];
  final kanjiReadings = {for (final k in levelKanji) k.kanji: k.readings.join('・')};
  return [
    for (final k in g.kanji) ...[
      choiceQuestion(
        random,
        'What does this kanji mean?',
        k.kanji,
        k.meaning,
        levelGoalKanji.map((x) => x.meaning),
        reading: kanjiReadings[k.kanji],
        hint: 'You saw it in: ${k.words.map((w) => _seenWord(w, k.meaning)).join(', ')}.',
      ),
      choiceQuestion(
        random,
        'Which kanji means this?',
        k.meaning,
        k.kanji,
        // Another kanji with the same meaning would be a second right answer.
        levelGoalKanji.where((x) => x.meaning != k.meaning).map((x) => x.kanji),
        readings: kanjiReadings,
        hint: 'You saw it in words read: ${k.words.map((w) => '${w.$2} (${toRomaji(w.$2)})').join(', ')}.',
      ),
      choiceQuestion(
        random,
        'How is this read?',
        k.words.first.$1,
        k.words.first.$2,
        readings,
        reading: k.words.first.$2,
        hint: _readingHint(k.words.first.$1, k.words.first.$2, levelKanji),
      ),
    ],
  ]..shuffle(random);
}

/// A theme word with its hiragana and romaji; no romaji when it spells the kanji's [meaning] (碁 "go" means go).
String _seenWord((String, String) w, String meaning) {
  final romaji = toRomaji(w.$2);
  final says = RegExp('\\b${RegExp.escape(meaning)}\\b', caseSensitive: false).hasMatch(romaji);
  return says ? '${w.$1}（${w.$2}）' : '${w.$1}（${w.$2}, $romaji）';
}

/// How each kanji of [word] can be read, to put together into [reading]. When one kanji's own reading already is
/// the answer (人 → ひと), or a kanji is not in [levelKanji], only the first sound.
String _readingHint(String word, String reading, List<KanjiEntry> levelKanji) {
  final answer = toRomaji(reading);
  final parts = <String>[];
  for (final c in word.split('').where((c) => RegExp(r'[一-鿿]').hasMatch(c))) {
    final e = levelKanji.where((k) => k.kanji == c).firstOrNull;
    final sounds = {
      for (final r in [...?e?.on, ...?e?.kun]) katakanaToHiragana(r.replaceAll(RegExp(r'[.\-]'), '')),
    };
    if (e == null || sounds.any((s) => s.contains(reading) || toRomaji(s) == answer)) return firstSoundHint(reading);
    parts.add('$c can be read ${sounds.take(4).map((s) => '$s (${toRomaji(s)})').join(', ')}');
  }
  return parts.isEmpty ? firstSoundHint(reading) : '${parts.join('; ')}. Put the right sounds together.';
}

final _markup = RegExp(r'\{([^|{}]+)\|([^|{}]+)\}');
final _kanjiChar = RegExp('[一-鿿㐀-䶿々]');

/// Every rule a level's goals break, one line each ("goal-id: what"); empty when they are fine.
List<String> goalProblems(
  List<PathGoal> goals, {
  required List<VocabWord> words,
  required List<KanjiEntry> kanji,
  required List<GrammarPoint> points,
}) {
  final out = <String>[];
  final seen = <String, String>{}; // word, kanji or pattern -> the goal that has it
  for (final g in goals) {
    void bad(String what) => out.add('${g.id}: $what');
    if (g.title.trim().isEmpty || g.canDo.trim().isEmpty) bad('empty title or canDo');
    try {
      final lesson = goalSteps(g, words: words, kanji: kanji, points: points).first.lesson as VocabLesson;
      // A bare word takes its first entry, which can be a meaningless variant row (ほう read より).
      for (final w in lesson.words.where((w) => w.meaning.isEmpty)) {
        bad('${w.word} has no meaning');
      }
    } on StateError catch (e) {
      bad(e.message);
    }
    // The word 人 and the kanji 人 are different things to teach.
    for (final (kind, items) in [('word', g.words), ('kanji', g.kanji.map((k) => k.kanji)), ('pattern', g.grammar)]) {
      for (final item in items) {
        if (seen['$kind $item'] case final other?) bad('$item is already in $other');
        seen['$kind $item'] = g.id;
      }
    }
    for (final k in g.kanji) {
      if (k.words.length != 2 || k.words.any((w) => !w.$1.contains(k.kanji))) {
        bad('${k.kanji} needs 2 example words that contain it');
      }
      for (final (word, reading) in k.words) {
        final known = {
          for (final w in words)
            if (w.level == g.level && w.word == word) w.reading,
        };
        if (known.isNotEmpty && !known.contains(reading)) bad('$word is not read $reading');
      }
    }
    if (g.sentences.length != 10) bad('needs 10 sentences, has ${g.sentences.length}');
    final english = <String>{};
    for (final e in g.sentences) {
      if (!english.add(e.en)) bad('two sentences mean "${e.en}"');
      for (final t in [e.ja, e.romaji, e.en]) {
        if (t.trim().isEmpty) bad('empty text in "${e.ja}"');
      }
      final bare = e.ja.replaceAll(_markup, '');
      if (_kanjiChar.hasMatch(bare)) bad('kanji without furigana in "${e.ja}"');
      if (RegExp(r'[{}|]').hasMatch(bare)) bad('broken {kanji|kana} markup in "${e.ja}"');
      if (chunkTextsOf(e.ja).length != chunkTextsOf(e.romaji).length) bad('romaji chunks differ from "${e.ja}"');
    }
  }
  return out;
}
