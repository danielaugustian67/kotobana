import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/dictionary/dictionary_db.dart';
import 'package:kotobana/features/dictionary/search_service.dart';

/// Runs against the pipeline output; build it first with `python -X utf8 tool/dictionary/build_all.py`.
void main() {
  const dbPath = 'tool/dictionary/output/dictionary.db';
  final available = File(dbPath).existsSync();
  final skip = available ? false : 'dictionary.db not built';

  late DictionaryDb dict;
  late SearchService search;
  setUpAll(() {
    if (!available) return;
    dict = DictionaryDb.open(dbPath);
    search = SearchService(dict.db);
  });
  tearDownAll(() {
    if (available) dict.close();
  });

  test('FTS syntax in a query never throws', () {
    for (final q in ['"', '*', '-', 'OR', '   ', 'a"b*', 'NEAR(', '(', '^']) {
      expect(() => search.search(q), returnsNormally, reason: q);
    }
  }, skip: skip);

  test('idOf finds an entry by spelling and reading', () {
    final id = dict.idOf('食べる', 'たべる');
    expect(id, isNotNull);
    expect(dict.entry(id!)!.headword, '食べる');
    expect(dict.idOf('食べる', 'のむ'), isNull);
    expect(dict.idOf('ああ', 'ああ'), isNotNull, reason: 'kana-only words match on their kana form');
  }, skip: skip);

  test('Word of the Day is stable per date', () {
    final a = dict.wordOfTheDay('2026-11-29');
    expect(a, isNotNull);
    expect(dict.wordOfTheDay('2026-11-29')!.id, a!.id);
    expect(a.jlpt, isNotNull);
  }, skip: skip);
}
