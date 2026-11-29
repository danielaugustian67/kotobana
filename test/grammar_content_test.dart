import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/grammar/grammar_data.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every bundled grammar file follows the content rules', () async {
    final all = await GrammarPoint.loadAll();
    expect(all, isNotEmpty);
    expect(grammarProblems(all), isEmpty);
    // Each level once its file has points: the spec's pattern estimates minus 20%.
    const minimum = {5: 60, 4: 80, 3: 100, 2: 120, 1: 100};
    for (final MapEntry(key: level, value: least) in minimum.entries) {
      final n = all.where((p) => p.level == level).length;
      if (n > 0) expect(n, greaterThanOrEqualTo(least), reason: 'N$level patterns');
    }
    for (final p in all) {
      expect(p.examples.length, greaterThanOrEqualTo(3), reason: p.id);
      expect(p.romaji, isNotEmpty, reason: '${p.id}: pattern romaji');
      for (final e in p.examples) {
        expect(e.words, isNotEmpty, reason: '${p.id}: word breakdown for ${e.ja}');
      }
    }
  });
}
