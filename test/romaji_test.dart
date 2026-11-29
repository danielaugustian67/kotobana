import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/vocab/romaji.dart';

void main() {
  test('kana to Hepburn romaji', () {
    const cases = {
      'あう': 'au',
      'この': 'kono',
      'きょう': 'kyou',
      'しゃしん': 'shashin',
      'ちゃわん': 'chawan',
      'じゅぎょう': 'jugyou',
      'がっこう': 'gakkou',
      'まっちゃ': 'matcha',
      'しんぶん': 'shinbun',
      'きんえん': "kin'en",
      'ほんや': "hon'ya",
      'ふじさん': 'fujisan',
      'つづく': 'tsuzuku',
      'はなぢ': 'hanaji',
      'コーヒー': 'koohii',
      'ファイル': 'fairu',
      'パーティー': 'paatii',
      'ウィーク': 'wiiku',
      'こんにちは': 'konnichiwa',
      'こんばんは': 'konbanwa',
      'では': 'dewa',
    };
    for (final MapEntry(key: kana, value: romaji) in cases.entries) {
      expect(toRomaji(kana), romaji, reason: kana);
    }
  });

  test('anything that is not kana passes through', () {
    expect(toRomaji('ご0'), 'go0');
    expect(toRomaji('～ばん'), '～ban');
  });
}
