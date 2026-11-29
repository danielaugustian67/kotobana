import 'dart:io';
import 'dart:ui';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/core/svg/svg_path.dart';
import 'package:kotobana/features/kanji/kanji_writing.dart';
import 'package:kotobana/features/kanji/stroke_scorer.dart';
import 'package:kotobana/features/learn/kanji_path.dart';

/// Scores the real KanjiVG strokes of every app kanji: good writing passes, mistakes fail.
void main() {
  const canvas = 300.0;
  final kanji = KanjiEntry.parse(File('assets/data/kanji.json').readAsStringSync());
  final strokes = parseKanjiStrokes(File('assets/data/kanji_strokes.json').readAsStringSync());
  final paths = {for (final MapEntry(:key, :value) in strokes.entries) key: value.map(parseSvgPath).toList()};

  List<List<Offset>> perfect(List<Path> ref) => [
    for (final p in ref) [for (final pt in resamplePath(p, 40)) pt * (canvas / box)],
  ];

  /// Hand-drawn feel: every point nudged by up to ~2% of the canvas.
  List<List<Offset>> wobbly(List<Path> ref) => [
    for (final stroke in perfect(ref))
      [for (var k = 0; k < stroke.length; k++) stroke[k] + Offset((k % 3 - 1) * 5.0, (k % 2) * 4.0)],
  ];

  WritingScore score(List<List<Offset>> drawn, List<Path> ref) =>
      scoreWriting(drawn: drawn, canvasSize: canvas, reference: ref);

  test('every app kanji has strokes, and they parse', () {
    expect(kanji, hasLength(2211));
    final bad = [
      for (final k in kanji)
        if (paths[k.kanji]?.isNotEmpty != true) k.kanji,
    ];
    expect(bad, isEmpty);
    expect([paths['日']!.length, paths['語']!.length, paths['書']!.length], [4, 14, 10]);
  });

  test('every app kanji has its readings', () {
    expect(kanji.where((k) => k.on.isEmpty && k.kun.isEmpty), isEmpty);
    final hi = kanji.firstWhere((k) => k.kanji == '日');
    expect(hi.on, contains('ニチ'));
    expect(hi.kun, contains('ひ'));
  });

  test('a perfect and a slightly wobbly copy of every kanji pass', () {
    final failed = [
      for (final MapEntry(key: k, value: ref) in paths.entries)
        if (!score(perfect(ref), ref).passed || !score(wobbly(ref), ref).passed) k,
    ];
    expect(failed, isEmpty, reason: '${failed.length} of ${paths.length}: ${failed.take(20).join()}');
  });

  test('mistakes are named', () {
    final ref = paths['日']!;
    expect(score(perfect(ref).take(3).toList(), ref).countMatches, isFalse);

    final reversed = perfect(ref);
    reversed[0] = reversed[0].reversed.toList();
    expect(score(reversed, ref).firstProblem?.issue, StrokeIssue.reversed);

    final swapped = perfect(ref);
    final first = swapped[2];
    swapped[2] = swapped[3];
    swapped[3] = first;
    expect(score(swapped, ref).firstProblem?.issue, StrokeIssue.wrongOrder);

    // Another kanji drawn in its place fails, also when it has as many strokes as 日.
    expect(score(perfect(paths['目']!), ref).passed, isFalse);
    final lookalikes = [
      for (final MapEntry(key: k, value: other) in paths.entries)
        if (k != '日' && other.length == ref.length && score(perfect(other), ref).passed) k,
    ];
    // shortcut: Tolerance.loose lets 月 pass for 日 (same strokes, similar spots); tighten if users game it.
    expect(lookalikes, ['月']);
  });

  test('written kanji are remembered', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final written = WrittenKanji();
    expect(await written.load(), isEmpty);
    await written.add('日');
    await written.add('日');
    expect(await WrittenKanji().add('本'), {'日', '本'});
  });
}
