import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/hint_button.dart';
import '../../core/widgets/lesson_back_button.dart';
import '../../core/widgets/pressable.dart';
import '../grammar/grammar_lesson_screen.dart' show AnswerTile, LessonComplete;
import '../notes/notes_view.dart';
import '../review/forget_toggle.dart';
import '../review/forgotten_words.dart';
import '../vocab/romaji.dart';
import '../vocab/vocab_data.dart';
import '../vocab/vocab_lesson_screen.dart' show speakJapanese;

/// Share of right answers that passes a goal check.
const checkPass = 0.7;

/// One multiple-choice question. [prompt] is shown big; with [speak] the prompt is heard instead (kana for TTS).
/// [reading] (kana) is shown under the prompt, but only once answered when it is the answer; it is heard once answered.
class CheckQuestion {
  const CheckQuestion(
    this.ask,
    this.prompt,
    this.options,
    this.answer, {
    this.speak,
    this.reading,
    this.hint,
    this.word,
    this.readings = const {},
  });
  final String ask;
  final String prompt;
  final List<String> options;
  final int answer;
  final String? speak;
  final String? reading;

  /// Kana for the [options] that are kanji.
  final Map<String, String> readings;

  /// Whether [reading] may show before the answer: not when it is asked, nor when the prompt is that kana already.
  bool get readingIsHelp => reading != prompt && reading != options[answer];

  /// Help toward the answer that never gives it, behind a Hint button.
  final String? hint;

  /// The word this question asks about: a wrong answer puts it on the forgotten list.
  final VocabWord? word;
}

final _kanaOnly = RegExp(r'^[ぁ-ゟ゠-ヿ]+$');

/// A goal check: one question at a time, right/wrong shown on the options. Pops the score (right / questions) when
/// finished, null when closed early; below [checkPass] the result asks to try again.
class GoalCheckScreen extends StatefulWidget {
  const GoalCheckScreen({
    super.key,
    required this.questions,
    required this.color,
    this.speak = speakJapanese,
    this.passTitle = 'Goal reached',
    this.forgotten,
    this.review = false,
    this.onProgress,
  });
  final List<CheckQuestion> questions;
  final Color color;
  final Future<void> Function(String kana, {bool slow}) speak;

  /// Result title at or above [checkPass]; always, in [review].
  final String passTitle;

  /// Where missed words go; null: nothing is recorded and the result lists no words.
  final ForgottenWords? forgotten;

  /// Review practice: a right answer counts toward taking its word off the forgotten list.
  final bool review;

  /// Called after each answer with the totals so far, so a session closed early still counts.
  final void Function(int answered, int correct)? onProgress;

  @override
  State<GoalCheckScreen> createState() => _GoalCheckScreenState();
}

class _GoalCheckScreenState extends State<GoalCheckScreen> {
  List<CheckQuestion> get _quiz => widget.questions;
  var _step = 0;
  final _picks = <int, int>{}; // step → option picked; kept so going back shows it locked
  var _correct = 0;

  int? get _picked => _picks[_step];

  bool get _done => _step == _quiz.length;
  double get _score => _quiz.isEmpty ? 1 : _correct / _quiz.length;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _play());
  }

  Future<void> _play({bool slow = false, bool reading = false}) async {
    final kana = _done ? null : (reading ? _quiz[_step].reading : _quiz[_step].speak);
    if (kana == null) return;
    try {
      await widget.speak(kana, slow: slow);
    } catch (_) {
      // No Japanese voice: the options can still be read; nothing else to do.
    }
  }

  void _pick(int i) {
    final q = _quiz[_step];
    final right = i == q.answer;
    setState(() {
      _picks[_step] = i;
      if (right) _correct++;
    });
    widget.onProgress?.call(_picks.length, _correct);
    if ((widget.forgotten, q.word) case (final forgotten?, final word?)) {
      if (!right) {
        forgotten.mark(word);
      } else if (widget.review) {
        forgotten.right(wordKey(word));
      }
    }
    _play(reading: true);
  }

  /// The quiz's words, once each, for the result page.
  late final _words = {for (final q in _quiz) ?q.word}.toList();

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
    final color = widget.color;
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
            tooltip: 'Close check',
            icon: const Icon(CupertinoIcons.xmark),
            onPressed: () => Navigator.of(context).pop(_done ? _score : null),
          ),
          title: ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(5)),
            child: LinearProgressIndicator(
              value: _quiz.isEmpty ? 1 : _step / _quiz.length,
              minHeight: 10,
              backgroundColor: AppColors.line,
              color: color,
              semanticsLabel: 'Check progress',
            ),
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(child: _done ? _result(color) : _question(_quiz[_step], color)),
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

  Widget _result(Color color) {
    final score = LessonComplete(
      correct: _correct,
      total: _quiz.length,
      color: color,
      title: widget.review || _score >= checkPass ? widget.passTitle : 'Try again',
    );
    final forgotten = widget.forgotten;
    if (forgotten == null || _words.isEmpty) return score;
    return ListView(
      padding: const EdgeInsets.only(bottom: NotesButton.space),
      children: [score, ...forgetRows(_words, forgotten)],
    );
  }

  Widget _question(CheckQuestion q, Color color) {
    final answered = _picked != null;
    return ListView(
      key: ValueKey(_step),
      padding: const EdgeInsets.fromLTRB(22, 12, 22, NotesButton.space),
      children: [
        Text(
          '${_step + 1} / ${_quiz.length} · ${q.ask}',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.muted),
        ),
        const SizedBox(height: 22),
        Center(
          child: q.speak != null
              ? Pressable(
                  onTap: _play,
                  semanticLabel: 'Play sentence',
                  child: Container(
                    width: 88,
                    height: 88,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: color),
                    child: const Icon(CupertinoIcons.speaker_2_fill, size: 38, color: Colors.white),
                  ),
                )
              : Text(
                  q.prompt,
                  locale: const Locale('ja'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
        ),
        if (q.reading case final reading? when answered || q.readingIsHelp) ...[
          const SizedBox(height: 6),
          Text(
            reading,
            locale: const Locale('ja'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: color),
          ),
          Text(
            toRomaji(reading),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 15, color: AppColors.muted, letterSpacing: 0.3),
          ),
        ],
        const SizedBox(height: 26),
        if (q.hint case final hint?) ...[HintButton(hint, color: color, key: ObjectKey(q)), const SizedBox(height: 10)],
        for (final (i, option) in q.options.indexed) ...[
          AnswerTile(
            semanticLabel: option,
            state: !answered
                ? null
                : i == q.answer
                ? true
                : i == _picked
                ? false
                : null,
            onTap: answered ? null : () => _pick(i),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  option,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
                if (q.readings[option] case final kana?)
                  Text(
                    '$kana (${toRomaji(kana)})',
                    locale: const Locale('ja'),
                    style: TextStyle(fontSize: 14, color: AppColors.muted),
                  )
                else if (_kanaOnly.hasMatch(option))
                  Text(toRomaji(option), style: TextStyle(fontSize: 13, color: AppColors.muted, letterSpacing: 0.3)),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}
