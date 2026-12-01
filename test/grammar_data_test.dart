import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/grammar/grammar_data.dart';

Map<String, Object?> example(String ja, String romaji, String en) => {'ja': ja, 'romaji': romaji, 'en': en};

Map<String, Object?> point(String id, {List<Object?>? examples, Map<String, Object?>? blank, String? pattern}) => {
  'id': id,
  'pattern': pattern ?? '〜$id',
  'meaning': 'meaning $id',
  'form': 'form $id',
  'note': 'note $id',
  'examples':
      examples ??
      [
        example('{写真|しゃしん}を / {撮|と}っても / いいですか。', 'shashin o / tottemo / ii desu ka', 'May I take a photo? ($id)'),
        example('ここで / いいです。', 'koko de / ii desu', 'Here is fine. ($id)'),
      ],
  'blank':
      blank ??
      {
        'ja': 'ここで たばこを ___ もいいですか。',
        'options': ['{吸|す}って', '{吸|す}う', '{吸|す}った', '{吸|す}わ'],
        'answer': 0,
      },
};

List<GrammarPoint> parse(List<Object?> points, [int level = 5]) => GrammarPoint.parse(jsonEncode(points), level);

void main() {
  test('furigana markup splits into chunks, plain text and kana', () {
    const marked = '{写真|しゃしん}を / {撮|と}っても / いいですか。';
    final chunks = chunksOf(marked);
    expect(chunks, hasLength(3));
    expect(chunks.first.map((r) => (r.text, r.reading)), [('写真', 'しゃしん'), ('を', null)]);
    expect(plainOf(marked), '写真を撮ってもいいですか。');
    expect(kanaOf(marked), 'しゃしんをとってもいいですか。');
    expect(rubiesOf('これ/それ').single.text, 'これ/それ', reason: 'only examples are chunked');
  });

  test('lessons hold 4 patterns of one level, N5 first', () {
    final all = [
      ...parse([for (var i = 0; i < 2; i++) point('n4-$i')], 4),
      ...parse([for (var i = 0; i < 9; i++) point('n5-$i')]),
    ];
    final lessons = buildGrammarLessons(all);
    expect(lessons.map((l) => l.id), ['grammar-n5-l1', 'grammar-n5-l2', 'grammar-n5-l3', 'grammar-n4-l1']);
    expect(lessons.map((l) => l.points.length), [4, 4, 1, 2]);
    expect(lessons.map((l) => l.number), [1, 2, 3, 1]);
  });

  test('quiz asks blank, order and meaning once per pattern', () {
    final level = parse([for (var i = 0; i < 6; i++) point('p$i')]);
    final lesson = buildGrammarLessons(level).first;
    final quiz = buildGrammarQuiz(lesson, level, math.Random(1));

    expect(quiz, hasLength(12));
    expect({for (final q in quiz) (q.point.id, q.kind)}, hasLength(12));
    for (final q in quiz) {
      switch (q.kind) {
        case GrammarQuizKind.blank:
          expect(q.options[q.answer], '{吸|す}って');
          expect(q.options.toSet(), {'{吸|す}って', '{吸|す}う', '{吸|す}った', '{吸|す}わ'});
        case GrammarQuizKind.meaning:
          expect(q.options.toSet(), hasLength(4));
          expect(q.options[q.answer], q.example!.en);
          expect(q.point.examples.map((e) => e.ja), contains(q.example!.ja));
        case GrammarQuizKind.order:
          expect(q.answer, -1);
          expect([...q.options]..sort(), [for (final c in q.example!.ja.split('/')) c.trim()]..sort());
      }
    }
  });

  test('order accepts identical chunks in either place, and only the right sentence', () {
    final p = parse([
      point(
        'dup',
        examples: [example('を / {本|ほん} / を', 'o / hon / o', 'one'), example('を / {本|ほん} / を', 'o / hon / o', 'two')],
      ),
    ]).single;
    final q = buildGrammarQuiz(GrammarLesson('grammar-n5-l1', 5, 1, [p]), [
      p,
    ], math.Random(1)).firstWhere((q) => q.kind == GrammarQuizKind.order);
    expect(orderIsRight(q, ['を', '{本|ほん}', 'を']), isTrue);
    expect(orderIsRight(q, ['{本|ほん}', 'を', 'を']), isFalse);
  });

  test('a typed order answer counts in kanji, kana, katakana or romaji, not in another order', () {
    final p = parse([
      point('desu', examples: [example('{私|わたし}は / {学生|がくせい}です。', 'watashi wa / gakusei desu', 'I am a student.')]),
    ]).single;
    final q = buildGrammarQuiz(GrammarLesson('grammar-n5-l1', 5, 1, [p]), [
      p,
    ], math.Random(1)).firstWhere((q) => q.kind == GrammarQuizKind.order);
    for (final typed in ['私は学生です。', 'わたしは がくせいです', 'ワタシハガクセイデス', 'Watashi wa gakusei desu.']) {
      expect(typedIsRight(q, typed), isTrue, reason: typed);
    }
    for (final typed in ['', ' ', '学生は私です', 'gakusei wa watashi desu']) {
      expect(typedIsRight(q, typed), isFalse, reason: typed);
    }
  });

  test('content problems are reported', () {
    List<String> problems(Map<String, Object?> p) => grammarProblems(parse([p]));
    expect(problems(point('ok')), isEmpty);
    expect(problems(point('ok', pattern: '〜{前|まえ}に')), isEmpty);

    expect(problems(point('kanji', pattern: '〜前に')).join(), contains('kanji'));
    expect(
      problems(point('kanji', examples: [example('写真を / とる', 'shashin o / toru', 'a'), example('いい', 'ii', 'b')])),
      isNotEmpty,
    );
    expect(
      problems(point('romaji', examples: [example('いい / です', 'ii desu', 'a'), example('いい', 'ii', 'b')])),
      isNotEmpty,
    );
    expect(problems(point('few', examples: [example('いい', 'ii', 'a')])), isNotEmpty);
    expect(
      problems(
        point(
          'noblank',
          blank: {
            'ja': 'ここで',
            'options': ['a', 'b', 'c', 'd'],
            'answer': 0,
          },
        ),
      ),
      isNotEmpty,
    );
    expect(
      problems(
        point(
          'dupopt',
          blank: {
            'ja': '___',
            'options': ['a', 'a', 'c', 'd'],
            'answer': 0,
          },
        ),
      ),
      isNotEmpty,
    );
    expect(
      problems(
        point(
          'range',
          blank: {
            'ja': '___',
            'options': ['a', 'b', 'c', 'd'],
            'answer': 4,
          },
        ),
      ),
      isNotEmpty,
    );
    expect(problems(point('markup', pattern: '〜{まえ}に')), isNotEmpty);
    expect(problems({...point('kana'), 'note': 'も means also'}).join(), contains('outside brackets'));
    expect(problems({...point('kana'), 'note': 'mo (も) means also (as in (も))'}), isEmpty);

    Map<String, Object?> withWords(List<List<String>> words) => point(
      'words',
      examples: [
        {...example('{私|わたし}は / {学生|がくせい}です。', 'watashi wa / gakusei desu', 'a'), 'words': words},
        example('いい', 'ii', 'b'),
      ],
    );
    const good = [
      ['{私|わたし}', 'watashi', 'I'],
      ['は', 'wa', '(topic)'],
      ['{学生|がくせい}', 'gakusei', 'student'],
      ['です', 'desu', 'is'],
    ];
    expect(problems(withWords(good)), isEmpty);
    expect(problems(withWords(good.sublist(1))).join(), contains('do not spell'));
    expect(
      problems(
        withWords([
          ...good.take(3),
          ['です', 'da', 'is'],
        ]),
      ).join(),
      contains('romaji'),
    );
    expect(
      problems(
        withWords([
          ...good.take(3),
          ['です', 'desu', ' '],
        ]),
      ).join(),
      contains('meaning'),
    );
    expect(grammarProblems(parse([point('same'), point('same')])).join(), contains('same'));
  });
}
