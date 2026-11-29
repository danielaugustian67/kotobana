/// Hepburn romaji for a kana reading, the way learners usually type it: long vowels doubled (コーヒー → koohii),
/// ん before a vowel or y as n' (きんえん → kin'en). Anything that is not kana is kept as is.
String toRomaji(String kana) {
  if (_whole[kana] case final r?) return r;
  final chars = [for (final r in kana.runes) String.fromCharCode(r >= 0x30A1 && r <= 0x30F6 ? r - 0x60 : r)];
  final out = StringBuffer();
  var doubleNext = false;
  for (var i = 0; i < chars.length; i++) {
    final c = chars[i];
    final next = i + 1 < chars.length ? chars[i + 1] : '';
    var r = _table[c];
    if (r == null) {
      if (c == 'っ') {
        doubleNext = true;
      } else if (c == 'ー') {
        final s = out.toString();
        if (s.isNotEmpty && 'aiueo'.contains(s[s.length - 1])) out.write(s[s.length - 1]);
      } else {
        out.write(_small[c] ?? c);
      }
      continue;
    }
    if (_smallY[next] case final y? when r.length > 1 && r.endsWith('i')) {
      final stem = r.substring(0, r.length - 1); // きゃ kya, しゃ sha, ちゃ cha, じゃ ja
      r = (const {'sh', 'ch', 'j'}.contains(stem) ? stem : '${stem}y') + y;
      i++;
    } else if (_small[next] case final v?) {
      final stem = r.substring(0, r.length - 1); // ファ fa, ティ ti, ウィ wi
      r = (stem.isEmpty ? 'w' : stem) + v;
      i++;
    } else if (c == 'ん' && 'aiueoy'.contains((_table[next] ?? '-')[0])) {
      r = "n'";
    }
    if (doubleNext) {
      out.write(r.startsWith('ch') ? 't' : r[0]); // がっこう gakkou, まっちゃ matcha
      doubleNext = false;
    }
    out.write(r);
  }
  return out.toString();
}

/// Words where a particle-like は/へ is read wa/e.
const _whole = {'こんにちは': 'konnichiwa', 'こんばんは': 'konbanwa', 'では': 'dewa'};

final _table = _zip(
  'あいうえおかきくけこがぎぐげごさしすせそざじずぜぞたちつてとだぢづでどなにぬねの'
      'はひふへほばびぶべぼぱぴぷぺぽまみむめもやゆよらりるれろわをんゔ',
  'a i u e o ka ki ku ke ko ga gi gu ge go sa shi su se so za ji zu ze zo ta chi tsu te to da ji zu de do '
      'na ni nu ne no ha hi fu he ho ba bi bu be bo pa pi pu pe po ma mi mu me mo ya yu yo ra ri ru re ro wa o n vu',
);
final _small = _zip('ぁぃぅぇぉゎ', 'a i u e o wa');
final _smallY = _zip('ゃゅょ', 'a u o');

Map<String, String> _zip(String kana, String romaji) {
  final k = kana.split(''), r = romaji.split(' ');
  assert(k.length == r.length, 'kana and romaji tables out of step');
  return {for (var i = 0; i < k.length; i++) k[i]: r[i]};
}
