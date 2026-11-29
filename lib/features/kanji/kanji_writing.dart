import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// KanjiVG stroke paths (`d` strings, 109×109 box) per kanji, in writing order.
/// Built by tool/build_kanji_strokes.py.
typedef KanjiStrokes = Map<String, List<String>>;

KanjiStrokes parseKanjiStrokes(String json) => {
  for (final MapEntry(:key, :value) in (jsonDecode(json) as Map<String, dynamic>).entries)
    key: [for (final d in value as List) d as String],
};

Future<KanjiStrokes> loadKanjiStrokes() async =>
    parseKanjiStrokes(await rootBundle.loadString('assets/data/kanji_strokes.json'));

/// Kanji the user has written correctly at least once.
// shortcut: kept on this device only (not per account, not synced); move to /sync when the backend gets a table for it.
class WrittenKanji {
  WrittenKanji({FlutterSecureStorage? storage}) : _store = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _store;
  static const _key = 'kanji_written';

  Future<Set<String>> load() async {
    final raw = await _store.read(key: _key);
    return raw == null ? {} : {for (final k in jsonDecode(raw) as List) k as String};
  }

  Future<Set<String>> add(String kanji) async {
    final written = await load();
    if (written.add(kanji)) await _store.write(key: _key, value: jsonEncode(written.toList()));
    return written;
  }
}
