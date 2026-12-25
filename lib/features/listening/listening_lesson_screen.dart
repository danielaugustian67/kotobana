import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/hint_button.dart';
import '../../core/widgets/lesson_back_button.dart';
import '../../core/widgets/pressable.dart';
import '../grammar/furigana.dart';
import '../grammar/grammar_data.dart';
import '../grammar/grammar_lesson_screen.dart' show AnswerTile, LessonComplete;
import '../learn/learn_screen.dart' show levelColor;
import '../notes/notes_view.dart';
import '../vocab/vocab_lesson_screen.dart' show speakJapanese;
import 'listening_data.dart';

/// A listening lesson: each sentence is read aloud (normal or slow), the user picks its meaning, then the
/// Japanese is shown. Pops the score (correct / questions) when finished, null when closed before the result.
class ListeningLessonScreen extends StatefulWidget {
  const ListeningLessonScreen({
    super.key,
    required this.lesson,
    required this.levelSentences,
    this.speak = speakJapanese,
    this.random,
    this.onProgress,
  });

  final ListeningLesson lesson;

  /// Sentences of the lesson's level, for meaning distractors.
  final List<GrammarExample> levelSentences;
  final Future<void> Function(String kana, {bool slow}) speak;
  final math.Random? random;

  /// Called after each answer with the totals so far, so a practice closed early still counts.
  final void Function(int answered, int correct)? onProgress;

  @override
  State<ListeningLessonScreen> createState() => _ListeningLessonScreenState();
}

class _ListeningLessonScreenState extends State<ListeningLessonScreen> {
  late final _quiz = buildListeningQuiz(widget.lesson, widget.levelSentences, widget.random ?? math.Random());
  var _step = 0;
  final _picks = <int, int>{}; // step → option picked; kept so going back shows it locked
  var _correct = 0;
  var _noVoice = false;

  int? get _picked => _picks[_step];

  bool get _done => _step == _quiz.length;
  double get _score => _correct / _quiz.length;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _play());
  }

  Future<void> _play({bool slow = false}) async {
    if (_done) return;
    try {
      await widget.speak(kanaOf(_quiz[_step].sentence.ja), slow: slow);
    } catch (_) {
      // No Japanese voice: say so once and show the sentence, so the lesson still works as reading.
      if (mounted) setState(() => _noVoice = true);
    }
  }

  void _pick(int i) {
    setState(() {
      _picks[_step] = i;
      if (i == _quiz[_step].answer) _correct++;
    });
    widget.onProgress?.call(_picks.length, _correct);
  }

  void _next() {
    if (_done) {
      Navigator.of(context).pop(_score);
      return;
    }
    setState(() => _step++);
    _play();
  }

  void _back() {
    setState(() => _step--);
    _play();
  }

  @override
  Widget build(BuildContext context) {
    final color = levelColor(widget.lesson.level);
    final label = _done ? 'Done' : (_step == _quiz.length - 1 ? 'See result' : 'Next');
    return PopScope<double>(
      canPop: !_done, // system back on the result page pops the score too
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_score);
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
            onPressed: () => Navigator.of(context).pop(_done ? _score : null),
          ),
          title: ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(5)),
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: _step / _quiz.length),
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
                        ? LessonComplete(correct: _correct, total: _quiz.length, color: color)
                        : _question(_quiz[_step], color),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
                child: Row(
                  children: [
                    if (_step > 0 && !_done) LessonBackButton(color: color, onPressed: _back),
                    Expanded(
                      child: Pressable(
                        child: FilledButton(
                          onPressed: withHaptic(_done || _picked != null ? _next : null),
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

  Widget _question(ListeningQuestion q, Color color) {
    final answered = _picked != null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 12, 22, NotesButton.space),
      children: [
        Text(
          '${_step + 1} / ${_quiz.length} · Listen and pick the meaning',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.muted),
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Pressable(
              onTap: _play,
              semanticLabel: 'Play sentence',
              child: Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: color,
                  boxShadow: [
                    BoxShadow(color: color.withValues(alpha: 0.35), offset: const Offset(0, 6), blurRadius: 16),
                  ],
                ),
                child: const Icon(CupertinoIcons.speaker_2_fill, size: 38, color: Colors.white),
              ),
            ),
            const SizedBox(width: 18),
            Pressable(
              onTap: () => _play(slow: true),
              semanticLabel: 'Play slowly',
              child: Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(shape: BoxShape.circle, color: color.withValues(alpha: 0.14)),
                child: Icon(CupertinoIcons.tortoise_fill, size: 26, color: color),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        // The sentence stays hidden until answered, unless there is no voice to hear it with.
        if (answered || _noVoice)
          Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 14),
            decoration: const BoxDecoration(
              color: Color(0xCCFFFFFF),
              borderRadius: BorderRadius.all(Radius.circular(20)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Furigana(q.sentence.ja, chunked: true),
                const SizedBox(height: 4),
                Text(
                  chunkTextsOf(q.sentence.romaji).join(' '),
                  style: TextStyle(fontSize: 14, color: AppColors.muted, letterSpacing: 0.2),
                ),
              ],
            ),
          )
        else
          SizedBox(
            height: 64,
            child: Center(
              child: Text('Tap to listen again', style: TextStyle(fontSize: 13.5, color: AppColors.muted)),
            ),
          ),
        if (_noVoice && !answered)
          Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'No Japanese voice on this device, so the sentence is shown.',
              style: TextStyle(fontSize: 13, color: AppColors.muted),
            ),
          ),
        const SizedBox(height: 12),
        HintButton(listeningHint(q), color: color, key: ObjectKey(q)),
        const SizedBox(height: 8),
        for (final (i, option) in q.options.indexed) ...[
          KeyedSubtree(
            key: ValueKey('option-$i'),
            child: AnswerTile(
              key: !answered
                  ? null
                  : i == q.answer
                  ? const ValueKey('answer-correct')
                  : i == _picked
                  ? const ValueKey('answer-wrong')
                  : null,
              semanticLabel: option,
              state: !answered
                  ? null
                  : i == q.answer
                  ? true
                  : i == _picked
                  ? false
                  : null,
              onTap: answered ? null : () => _pick(i),
              child: Text(
                option,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.ink),
              ),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}
