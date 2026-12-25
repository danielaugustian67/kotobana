import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import '../dictionary/normalize.dart' show katakanaToHiragana;

/// One JLPT kanji from assets/data/kanji.json (built by tool/build_kanji_asset.py).
class KanjiEntry {
  const KanjiEntry(this.kanji, this.level, this.examples, [this.on = const [], this.kun = const []]);
  final String kanji;
  final int level;

  /// Up to three (word, reading) pairs, easiest first; empty for some N1 kanji.
  final List<(String, String)> examples;

  /// On'yomi in katakana and kun'yomi in hiragana (`.` before okurigana), from KANJIDIC2.
  final List<String> on;
  final List<String> kun;

  /// Its first on'yomi and first kun'yomi in hiragana, to show with the kanji: 日 → にち, ひ.
  List<String> get readings => {
    for (final r in [...on.take(1), ...kun.take(1)]) katakanaToHiragana(r.replaceAll(RegExp(r'[.\-]'), '')),
  }.toList();

  static List<KanjiEntry> parse(String json) => [
    for (final row in jsonDecode(json) as List)
      KanjiEntry(
        row[0] as String,
        row[1] as int,
        [for (final w in row[2] as List) (w[0] as String, w[1] as String)],
        (row[3] as List).cast<String>(),
        (row[4] as List).cast<String>(),
      ),
  ];

  static Future<List<KanjiEntry>> load() async => parse(await rootBundle.loadString('assets/data/kanji.json'));
}
