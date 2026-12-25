import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/lesson_back_button.dart';
import '../../core/widgets/pressable.dart';
import '../grammar/furigana.dart';
import '../grammar/grammar_data.dart';
import '../grammar/grammar_lesson_screen.dart' show LessonComplete;
import '../learn/learn_screen.dart' show levelColor;
import '../listening/listening_data.dart';
import '../notes/notes_view.dart';
import '../vocab/vocab_lesson_screen.dart' show speakJapanese;
import 'speaking_data.dart';

/// A speaking lesson: each sentence is shown and can be heard, the user says it into the microphone and sees which
/// characters were heard. A sentence counts when [passScore] of it is heard, on any try. Without speech
/// recognition the user checks themselves. Pops the score (said / sentences) when finished or skipped, null when closed.
/// Share of sentences said right that finishes a speaking lesson; skipping through does not.
const speakingPass = 0.5;

class SpeakingLessonScreen extends StatefulWidget {
  const SpeakingLessonScreen({
    super.key,
    required this.lesson,
    this.speak = speakJapanese,
    this.listen = listenJapanese,
    this.stop = stopListening,
    this.onProgress,
  });

  final ListeningLesson lesson;
  final Future<void> Function(String kana, {bool slow}) speak;

  /// What the user said, '' for nothing; throws when speech recognition is unavailable.
  final Future<String> Function() listen;

  /// Ends [listen] early, when the user taps the mic again.
  final Future<void> Function() stop;

  /// Called with the sentences tried and said right so far, so a practice closed early still counts.
  final void Function(int tried, int said)? onProgress;

  @override
  State<SpeakingLessonScreen> createState() => _SpeakingLessonScreenState();
}

class _SpeakingLessonScreenState extends State<SpeakingLessonScreen> {
  List<GrammarExample> get _sentences => widget.lesson.sentences;
  var _step = 0;
  final _saidAt = <int>{}; // sentences said right; a set so going back and on does not count one twice
  final _triedAt = <int>{}; // sentences the user spoke, right or not; skipped ones are left out
  var _listening = false;
  var _selfCheck = false; // no speech recognition on this device
  String? _heard;
  SpokenMatch? _best;

  int get _said => _saidAt.length;
  bool get _done => _step == _sentences.length;
  double get _score => _said / _sentences.length;
  bool get _passed => _score >= speakingPass;

  /// What the lesson pops when finished: the score, or null below [speakingPass] so it is not saved as done.
  double? get _result => _passed ? _score : null;

  Future<void> _play({bool slow = false}) async {
    try {
      await widget.speak(kanaOf(_sentences[_step].ja), slow: slow);
    } catch (_) {
      // No Japanese voice: the sentence is on screen anyway.
    }
  }

  Future<void> _speak() async {
    setState(() => _listening = true);
    try {
      final heard = await widget.listen();
      if (!mounted) return;
      final match = matchSpoken(_sentences[_step].ja, heard);
      setState(() {
        _heard = heard;
        if (_best == null || match.score > _best!.score) _best = match;
        if (heard.isNotEmpty) _triedAt.add(_step);
        if (match.passed) _saidAt.add(_step);
      });
      widget.onProgress?.call(_triedAt.length, _said);
    } catch (_) {
      if (mounted) setState(() => _selfCheck = true);
    } finally {
      if (mounted) setState(() => _listening = false);
    }
  }

  void _next({bool said = false}) {
    if (_done) {
      Navigator.of(context).pop(_result);
      return;
    }
    if (said) {
      _triedAt.add(_step);
      _saidAt.add(_step);
      widget.onProgress?.call(_triedAt.length, _said);
    }
    setState(() {
      _step++;
      _heard = null;
      _best = null;
    });
  }

  void _back() => setState(() {
    _step--;
    _heard = null;
    _best = null;
  });

  @override
  Widget build(BuildContext context) {
    final color = levelColor(widget.lesson.level);
    final last = _step == _sentences.length - 1;
    final label = _done
        ? 'Done'
        : _selfCheck
        ? 'I said it'
        : _heard == null
        ? 'Skip'
        : (last ? 'See result' : 'Next');
    return PopScope<double>(
      canPop: !_done, // system back on the result page pops the score too
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_result);
      },
      child: Scaffold(
        backgroundColor: AppColors.mistTop,
        floatingActionButton: const NotesButton(),
        appBar: AppBar(
          backgroundColor: AppColors.mistTop,
          surfaceTintColor: Colors.transparent,
          foregroundColor: AppColors.ink,
          leading: IconButton(
            tooltip: 'Close lesson',
            icon: const Icon(CupertinoIcons.xmark),
            onPressed: () => Navigator.of(context).pop(_done ? _result : null),
          ),
          actions: [
            // Speaking is the learner's choice (no mic, noisy place): skipping still finishes the step.
            if (!_done)
              TextButton(
                onPressed: () => Navigator.of(context).pop(_score),
                style: TextButton.styleFrom(foregroundColor: AppColors.muted),
                child: const Text('Skip speaking'),
              ),
          ],
          title: ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(5)),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: _step / _sentences.length),
              duration: const Duration(milliseconds: 300),
              builder: (context, value, _) => LinearProgressIndicator(
                value: value,
                minHeight: 10,
                backgroundColor: AppColors.line,
                color: color,
                semanticsLabel: 'Lesson progress',
              ),
            ),
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 250),
                  child: KeyedSubtree(
                    key: ValueKey(_step),
                    child: _done
                        ? LessonComplete(
                            correct: _said,
                            total: _sentences.length,
                            color: color,
                            title: _passed ? 'Lesson complete' : 'Try again',
                            note: _passed ? null : 'Say at least half the sentences to finish the lesson.',
                          )
                        : _sentence(_sentences[_step], color),
                  ),
                ),
              ),
              if (_selfCheck && !_done)
                TextButton(
                  onPressed: _next,
                  style: TextButton.styleFrom(foregroundColor: AppColors.muted),
                  child: const Text('Not yet, skip'),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
                child: Row(
                  children: [
                    if (_step > 0 && !_done && !_listening) LessonBackButton(color: color, onPressed: _back),
                    Expanded(
                      child: Pressable(
                        child: FilledButton(
                          onPressed: withHaptic(_listening ? null : () => _next(said: _selfCheck)),
                          style: FilledButton.styleFrom(
                            backgroundColor: color,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(54),
                            shape: const StadiumBorder(),
                            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                          child: Text(label),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sentence(GrammarExample s, Color color) {
    final best = _best;
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 12, 22, NotesButton.space),
      children: [
        Text(
          '${_step + 1} / ${_sentences.length} · Say it in Japanese',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.muted),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
          decoration: const BoxDecoration(
            color: Color(0xCCFFFFFF),
            borderRadius: BorderRadius.all(Radius.circular(20)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Furigana(s.ja, chunked: true),
              const SizedBox(height: 4),
              Text(
                chunkTextsOf(s.romaji).join(' '),
                style: TextStyle(fontSize: 14, color: AppColors.muted, letterSpacing: 0.2),
              ),
              const SizedBox(height: 6),
              Text(s.en, style: TextStyle(fontSize: 14.5, color: AppColors.ink)),
            ],
          ),
        ),
        const SizedBox(height: 22),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _RoundButton(
              icon: CupertinoIcons.tortoise_fill,
              label: 'Play slowly',
              size: 52,
              color: color,
              onTap: () => _play(slow: true),
            ),
            const SizedBox(width: 16),
            _RoundButton(
              icon: _listening ? CupertinoIcons.waveform : CupertinoIcons.mic_fill,
              label: _listening ? 'Listening' : 'Speak',
              size: 92,
              color: color,
              filled: true,
              onTap: _selfCheck ? null : (_listening ? widget.stop : _speak),
            ),
            const SizedBox(width: 16),
            _RoundButton(
              icon: CupertinoIcons.speaker_2_fill,
              label: 'Play sentence',
              size: 52,
              color: color,
              onTap: _play,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Center(
          child: Text(
            _selfCheck
                ? 'Speech recognition is not available on this device. Say the sentence aloud, then check yourself.'
                : _listening
                ? 'Listening… tap the mic when you are done'
                : 'Tap the microphone and say the sentence',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, color: AppColors.muted),
          ),
        ),
        if (_heard != null && best != null) ...[const SizedBox(height: 18), _Result(heard: _heard!, best: best)],
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.label,
    required this.size,
    required this.color,
    required this.onTap,
    this.filled = false,
  });
  final IconData icon;
  final String label;
  final double size;
  final Color color;
  final VoidCallback? onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: filled ? color.withValues(alpha: onTap == null ? 0.4 : 1) : color.withValues(alpha: 0.14),
          boxShadow: filled
              ? [BoxShadow(color: color.withValues(alpha: 0.35), offset: const Offset(0, 6), blurRadius: 16)]
              : null,
        ),
        child: Icon(icon, size: size * 0.42, color: filled ? Colors.white : color),
      ),
    );
  }
}

/// What was heard, then the sentence with heard characters in green and missed ones in red.
class _Result extends StatelessWidget {
  const _Result({required this.heard, required this.best});
  final String heard;
  final SpokenMatch best;

  @override
  Widget build(BuildContext context) {
    const good = Color(0xFF3F8F5C), bad = Color(0xFFC4505E);
    final chars = best.target.runes.map(String.fromCharCode).toList();
    final percent = (best.score * 100).round();
    return Container(
      key: ValueKey(best.passed ? 'spoken-pass' : 'spoken-retry'),
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
      decoration: BoxDecoration(
        color: (best.passed ? good : bad).withValues(alpha: 0.08),
        borderRadius: const BorderRadius.all(Radius.circular(20)),
        border: Border.all(color: (best.passed ? good : bad).withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            best.passed ? '$percent% · Well said!' : '$percent% · Try again',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: best.passed ? good : bad),
          ),
          const SizedBox(height: 6),
          Text(
            heard.isEmpty ? 'Nothing was heard.' : 'Heard: $heard',
            style: TextStyle(fontSize: 14, color: AppColors.muted),
          ),
          const SizedBox(height: 8),
          Semantics(
            label:
                'Best try: ${[for (final (i, c) in chars.indexed)
                  if (!best.heard[i]) c].length} characters missed',
            child: Text.rich(
              TextSpan(
                children: [
                  for (final (i, c) in chars.indexed)
                    TextSpan(
                      text: c,
                      style: TextStyle(
                        color: best.heard[i] ? good : bad,
                        decoration: best.heard[i] ? null : TextDecoration.underline,
                      ),
                    ),
                ],
              ),
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
