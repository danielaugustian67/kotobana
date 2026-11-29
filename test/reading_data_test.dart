import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/reading/reading_data.dart';

Map<String, Object?> sentence(String ja) => {'ja': ja, 'romaji': 'romaji', 'en': 'english'};
Map<String, Object?> question(String q, {List<String>? options, int answer = 0, int from = 0}) => {
  'q': q,
  'options': options ?? ['At seven', 'At eight', 'At nine', 'At ten'],
  'answer': answer,
  'from': from,
};

Map<String, Object?> passage(
  String id, {
  String type = 'sign',
  String title = 'パンやの お{知|し}らせ',
  List<Object?>? sentences,
  List<Object?>? questions,
}) => {
  'id': id,
  'type': type,
  'title': title,
  'sentences': sentences ?? [sentence('{毎朝|まいあさ} {七時|しちじ}に {開|あ}きます。'), sentence('{日曜日|にちようび}は {休|やす}みです。')],
  'questions': questions ?? [question('When?'), question('Which day?', from: 1), question('What?')],
};

List<ReadingPassage> parse(List<Object?> ps, [int level = 5]) => ReadingPassage.parse(jsonEncode(ps), level);

void main() {
  test('passages become one lesson each, N5 first', () {
    final lessons = buildReadingLessons([
      ...parse([passage('n4')], 4),
      ...parse([passage('a'), passage('b')]),
    ]);
    expect(lessons.map((l) => l.id), ['reading-n5-l1', 'reading-n5-l2', 'reading-n4-l1']);
    expect(lessons.map((l) => l.number), [1, 2, 1]);
    expect(lessons.map((l) => l.passage.id), ['a', 'b', 'n4']);
  });

  test('options are shuffled but the answer follows', () {
    final qs = parse([
      passage('a', questions: [question('Q', answer: 2, from: 1), question('Q2'), question('Q3')]),
    ]).single.questions;
    for (var seed = 0; seed < 20; seed++) {
      final q = shuffleOptions(qs, math.Random(seed)).first;
      expect(q.options[q.answer], 'At nine');
      expect(q.options.toSet(), {'At seven', 'At eight', 'At nine', 'At ten'});
      expect(q.from, 1);
      expect(q.q, 'Q');
    }
  });

  test('content problems are reported', () {
    List<String> problems(Map<String, Object?> p) => readingProblems(parse([p]));
    expect(problems(passage('ok')), isEmpty);

    expect(problems(passage('t', title: 'パンやの お知らせ')).join(), contains('kanji'));
    expect(problems(passage('s', sentences: [sentence('毎朝 あきます。'), sentence('いい')])), isNotEmpty);
    expect(problems(passage('m', sentences: [sentence('{まいあさ} あきます。'), sentence('いい')])), isNotEmpty);
    expect(problems(passage('type', type: 'poem')), isNotEmpty);
    expect(problems(passage('one', sentences: [sentence('いい')])), isNotEmpty);
    expect(problems(passage('nine', sentences: [for (var i = 0; i < 9; i++) sentence('いい')])), isNotEmpty);
    expect(problems(passage('two', questions: [question('a'), question('b')])), isNotEmpty);
    expect(problems(passage('five', questions: [for (var i = 0; i < 5; i++) question('q$i')])), isNotEmpty);
    expect(
      problems(
        passage(
          'three',
          questions: [
            question('a', options: ['x', 'y', 'z']),
            question('b'),
            question('c'),
          ],
        ),
      ),
      isNotEmpty,
    );
    expect(
      problems(
        passage(
          'dup',
          questions: [
            question('a', options: ['x', 'x', 'y', 'z']),
            question('b'),
            question('c'),
          ],
        ),
      ),
      isNotEmpty,
    );
    expect(problems(passage('ans', questions: [question('a', answer: 4), question('b'), question('c')])), isNotEmpty);
    expect(problems(passage('from', questions: [question('a', from: 2), question('b'), question('c')])), isNotEmpty);
    expect(readingProblems(parse([passage('same'), passage('same')])).join(), contains('same'));
  });
}
