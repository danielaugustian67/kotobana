import 'dart:async';

import 'package:speech_to_text/speech_to_text.dart';

import '../grammar/grammar_data.dart';

/// Share of a sentence's characters that must be heard for it to count as said.
const passScore = 0.8;

final _noise = RegExp(r'[\s。、．，,.!?！？「」『』（）()・…〜~]');

/// Hiragana, without spaces or punctuation, so recognizer output and the sentence compare char by char.
String normalizeSpoken(String s) => String.fromCharCodes(
  s.replaceAll(_noise, '').runes.map((c) => c >= 0x30A1 && c <= 0x30F6 ? c - 0x60 : c), // katakana → hiragana
);

/// For each character of [target], whether it was heard: the longest common subsequence with [heard].
List<bool> heardChars(String target, String heard) {
  final t = target.runes.toList(), h = heard.runes.toList();
  final lcs = List.generate(t.length + 1, (_) => List.filled(h.length + 1, 0));
  for (var i = t.length - 1; i >= 0; i--) {
    for (var j = h.length - 1; j >= 0; j--) {
      lcs[i][j] = t[i] == h[j]
          ? lcs[i + 1][j + 1] + 1
          : (lcs[i + 1][j] > lcs[i][j + 1] ? lcs[i + 1][j] : lcs[i][j + 1]);
    }
  }
  final out = List.filled(t.length, false);
  var i = 0, j = 0;
  while (i < t.length && j < h.length) {
    if (t[i] == h[j]) {
      out[i++] = true;
      j++;
    } else if (lcs[i + 1][j] >= lcs[i][j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  return out;
}

/// How well [heard] matches a sentence: the sentence form it is compared to, which of its characters were heard,
/// and the share heard.
class SpokenMatch {
  const SpokenMatch(this.target, this.heard);
  final String target;
  final List<bool> heard;
  double get score => heard.isEmpty ? 0 : heard.where((h) => h).length / heard.length;
  bool get passed => score >= passScore;
}

/// Compares [heard] with the sentence written as usual and in kana, and keeps the closer one: recognizers write
/// kanji where they like (私 or わたし).
// shortcut: whole-sentence forms only; a mix (私 heard, 学生 written がくせい) or digits (3時 for 三時) scores low. Align
// per word with the readings if that turns out common.
SpokenMatch matchSpoken(String ja, String heard) {
  final h = normalizeSpoken(heard);
  final options = [
    for (final form in [plainOf(ja), kanaOf(ja)])
      SpokenMatch(normalizeSpoken(form), heardChars(normalizeSpoken(form), h)),
  ];
  return options[1].score > options[0].score ? options[1] : options[0];
}

final _speech = SpeechToText();
Completer<String>? _hearing;
var _heardSoFar = '';

void _finish() {
  final h = _hearing;
  if (h != null && !h.isCompleted) h.complete(_heardSoFar);
}

/// Listens once in Japanese and completes with what was heard ('' for nothing). Throws when the device has no
/// speech recognition or the microphone is refused.
Future<String> listenJapanese() async {
  final ok = await _speech.initialize(
    onStatus: (s) {
      if (s == SpeechToText.doneStatus) _finish();
    },
    onError: (_) => _finish(),
  );
  if (!ok) throw StateError('Speech recognition is not available');
  final hearing = _hearing = Completer<String>();
  _heardSoFar = '';
  await _speech.listen(
    onResult: (r) {
      _heardSoFar = r.recognizedWords;
      if (r.finalResult) _finish();
    },
    listenOptions: SpeechListenOptions(
      localeId: 'ja_JP',
      listenFor: const Duration(seconds: 12),
      pauseFor: const Duration(milliseconds: 1500), // the result waits this long after the last word

      cancelOnError: true,
    ),
  );
  return hearing.future;
}

/// Ends [listenJapanese] now; it completes with what was heard so far.
Future<void> stopListening() => _speech.stop();
