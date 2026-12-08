import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../notes/floating_note.dart';
import '../notes/notes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/hint_button.dart';
import '../../core/widgets/lesson_back_button.dart';
import '../../core/widgets/pressable.dart';
import '../learn/learn_screen.dart' show levelColor;
import '../vocab/vocab_lesson_screen.dart' show speakJapanese;
import 'furigana.dart';
import 'grammar_data.dart';

/// A grammar lesson: one card per pattern, then 3 questions per pattern, then the score.
/// Pops the score (correct / questions) when finished, null when closed before the result.
class GrammarLessonScreen extends StatefulWidget {
  const GrammarLessonScreen({
    super.key,
    required this.lesson,
    required this.levelPoints,
    this.speak = speakJapanese,
    this.random,
  });

  final GrammarLesson lesson;

  /// Patterns of the lesson's level, for meaning distractors.
  final List<GrammarPoint> levelPoints;
  final Future<void> Function(String kana) speak;
  final math.Random? random;

  @override
  State<GrammarLessonScreen> createState() => _GrammarLessonScreenState();
}

class _GrammarLessonScreenState extends State<GrammarLessonScreen> {
  late final _quiz = buildGrammarQuiz(widget.lesson, widget.levelPoints, widget.random ?? math.Random());
  var _step = 0; // cards, then questions, then the result
  // Per step, so going back shows an answered question locked as it was.
  final _picks = <int, int>{};
  final _placedAt = <int, List<int>>{}; // order: option indices in the order tapped
  final _orderRightAt = <int, bool>{};
  final _typedAt = <int, String>{}; // order, typed instead of built from chunks
  var _typing = false; // kept for the next order question: the learner chose to type
  var _correct = 0;

  int? get _picked => _picks[_step];
  List<int> get _placed => _placedAt[_step] ?? const [];
  set _placed(List<int> v) => _placedAt[_step] = v;
  bool? get _orderRight => _orderRightAt[_step];

  int get _cards => widget.lesson.points.length;
  bool get _done => _step == _cards + _quiz.length;
  double get _score => _correct / _quiz.length;
  GrammarQuestion? get _question => _step >= _cards && !_done ? _quiz[_step - _cards] : null;
  bool get _answered => _question?.kind == GrammarQuizKind.order ? _orderRight != null : _picked != null;

  Future<void> _say(String kana) async {
    try {
      await widget.speak(kana);
    } catch (_) {
      // No Japanese voice: furigana and romaji are on screen anyway.
    }
  }

  void _pick(int i) => setState(() {
    _picks[_step] = i;
    if (i == _question!.answer) _correct++;
  });

  void _check() {
    final q = _question!;
    final right = _typing
        ? typedIsRight(q, _typedAt[_step] ?? '')
        : orderIsRight(q, [for (final i in _placed) q.options[i]]);
    setState(() {
      _orderRightAt[_step] = right;
      if (right) _correct++;
    });
  }

  void _next() {
    if (_done) {
      Navigator.of(context).pop(_score);
      return;
    }
    setState(() => _step++);
  }

  void _back() => setState(() => _step--);

  @override
  Widget build(BuildContext context) {
    final color = levelColor(widget.lesson.level);
    final q = _question;
    final checking = q?.kind == GrammarQuizKind.order && !_answered;
    final label = _done
        ? 'Done'
        : q == null
        ? (_step == _cards - 1 ? 'Start quiz' : 'Next')
        : checking
        ? 'Check'
        : (_step == _cards + _quiz.length - 1 ? 'See result' : 'Next');
    final VoidCallback? onPressed = q == null
        ? _next
        : checking
        ? ((_typing ? (_typedAt[_step] ?? '').trim().isNotEmpty : _placed.length == q.options.length) ? _check : null)
        : (_answered ? _next : null);
    return NoteTopicScope(
      topic: NoteTopic.lesson(widget.lesson.id, widget.lesson.level, widget.lesson.number),
      child: PopScope<double>(
        canPop: !_done, // system back on the result page pops the score too
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) Navigator.of(context).pop(_score);
        },
        child: Scaffold(
          backgroundColor: AppColors.mistTop,
          appBar: AppBar(
            backgroundColor: AppColors.mistTop,
            surfaceTintColor: Colors.transparent,
            foregroundColor: AppColors.ink,
            leading: IconButton(
              tooltip: 'Close lesson',
              icon: const Icon(CupertinoIcons.xmark),
              // A finished quiz counts however the user leaves.
              onPressed: () => Navigator.of(context).pop(_done ? _score : null),
            ),
            title: ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(5)),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: _step / (_cards + _quiz.length)),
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
                          : q == null
                          ? _PointCard(point: widget.lesson.points[_step], color: color, onSpeak: _say)
                          : _QuestionView(
                              question: q,
                              color: color,
                              picked: _picked,
                              placed: _placed,
                              orderRight: _orderRight,
                              onPick: _picked == null ? _pick : null,
                              onPlace: _orderRight == null ? (i) => setState(() => _placed = [..._placed, i]) : null,
                              onUnplace: _orderRight == null
                                  ? (i) => setState(() => _placed = [..._placed]..remove(i))
                                  : null,
                              onSpeak: _say,
                              typing: _typing,
                              typed: _typedAt[_step] ?? '',
                              onTyped: (v) => setState(() => _typedAt[_step] = v),
                              onToggleTyping: _orderRight == null ? () => setState(() => _typing = !_typing) : null,
                            ),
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
                            onPressed: withHaptic(onPressed),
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
      ),
    );
  }
}

final _box = BoxDecoration(
  color: Color(0xCCFFFFFF),
  borderRadius: BorderRadius.all(Radius.circular(20)),
  boxShadow: [BoxShadow(color: AppColors.petalStroke.withValues(alpha: 0.08), offset: Offset(0, 6), blurRadius: 20)],
);
final _muted = TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.muted);

class _SpeakButton extends StatelessWidget {
  const _SpeakButton({required this.kana, required this.onSpeak, required this.color});
  final String kana;
  final Future<void> Function(String) onSpeak;
  final Color color;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Play audio',
    color: color,
    icon: const Icon(CupertinoIcons.speaker_2_fill),
    onPressed: () => onSpeak(kana),
  );
}

/// An example sentence: furigana, romaji, English, and a speaker.
class _Sentence extends StatelessWidget {
  const _Sentence({
    required this.example,
    required this.color,
    required this.onSpeak,
    this.english = true,
    this.breakdown = false,
  });
  final GrammarExample example;
  final Color color;
  final Future<void> Function(String) onSpeak;
  final bool english;

  /// Each word with its romaji and meaning in place of the romaji line. Off in quizzes: it gives the answer away.
  final bool breakdown;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Furigana(example.ja, chunked: true),
              const SizedBox(height: 4),
              if (breakdown && example.words.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [for (final w in example.words) _Word(w, color: color)],
                  ),
                )
              else
                Text(
                  chunkTextsOf(example.romaji).join(' '),
                  style: TextStyle(fontSize: 14, color: AppColors.muted, letterSpacing: 0.2),
                ),
              if (english) ...[
                const SizedBox(height: 4),
                Text(example.en, style: TextStyle(fontSize: 15, color: AppColors.plumSoft)),
              ],
            ],
          ),
        ),
        _SpeakButton(kana: kanaOf(example.ja), onSpeak: onSpeak, color: color),
      ],
    );
  }
}

/// One word of a breakdown: the Japanese, its romaji, and what it means.
class _Word extends StatelessWidget {
  const _Word(this.word, {required this.color});
  final (String, String, String) word;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final (ja, romaji, meaning) = word;
    return Semantics(
      container: true, // one node per word, not merged with the sentence
      label: '${inlineReadings(ja)}, $romaji: $meaning',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 5),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: const BorderRadius.all(Radius.circular(10)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Furigana(ja, fontSize: 16, center: true),
            Text(romaji, style: TextStyle(fontSize: 11.5, color: AppColors.muted)),
            Text(
              meaning,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _PointCard extends StatelessWidget {
  const _PointCard({required this.point, required this.color, required this.onSpeak});
  final GrammarPoint point;
  final Color color;
  final Future<void> Function(String) onSpeak;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
          decoration: _box,
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                  decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.all(Radius.circular(9))),
                  child: Text(
                    'N${point.level}',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Furigana(point.pattern, fontSize: 30, center: true),
              if (point.romaji.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  point.romaji,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, color: AppColors.muted, letterSpacing: 0.2),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                inlineReadings(point.meaning),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.plumSoft),
              ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        Text(
          'Form: ${inlineReadings(point.form)}',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
        ),
        const SizedBox(height: 6),
        Text(inlineReadings(point.note), style: TextStyle(fontSize: 15, height: 1.4, color: AppColors.plumSoft)),
        const SizedBox(height: 18),
        Text(
          'Examples',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
        ),
        for (final e in point.examples) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
            decoration: _box,
            child: _Sentence(example: e, color: color, onSpeak: onSpeak, breakdown: true),
          ),
        ],
      ],
    );
  }
}

class _QuestionView extends StatelessWidget {
  const _QuestionView({
    required this.question,
    required this.color,
    required this.picked,
    required this.placed,
    required this.orderRight,
    required this.onPick,
    required this.onPlace,
    required this.onUnplace,
    required this.onSpeak,
    required this.typing,
    required this.typed,
    required this.onTyped,
    required this.onToggleTyping,
  });
  final GrammarQuestion question;
  final Color color;
  final int? picked;
  final List<int> placed;
  final bool? orderRight;
  final ValueChanged<int>? onPick;
  final ValueChanged<int>? onPlace;
  final ValueChanged<int>? onUnplace;
  final Future<void> Function(String) onSpeak;

  /// Order: typed instead of built from chunks; [onToggleTyping] is null once answered.
  final bool typing;
  final String typed;
  final ValueChanged<String> onTyped;
  final VoidCallback? onToggleTyping;

  @override
  Widget build(BuildContext context) {
    final q = question;
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
      children: [
        Text(switch (q.kind) {
          GrammarQuizKind.blank => 'Fill in the blank',
          GrammarQuizKind.order => 'Put the sentence in order',
          GrammarQuizKind.meaning => 'What does it mean?',
        }, style: _muted),
        const SizedBox(height: 6),
        HintButton(grammarHint(q), color: color, key: ObjectKey(q)),
        const SizedBox(height: 10),
        ...switch (q.kind) {
          GrammarQuizKind.blank => [
            Furigana(q.point.blank.ja, fontSize: 24),
            const SizedBox(height: 22),
            ..._options(japanese: true),
          ],
          GrammarQuizKind.meaning => [
            _Sentence(example: q.example!, color: color, onSpeak: onSpeak, english: false),
            const SizedBox(height: 22),
            ..._options(japanese: false),
          ],
          GrammarQuizKind.order => _order(),
        },
      ],
    );
  }

  List<Widget> _options({required bool japanese}) => [
    for (final (i, option) in question.options.indexed) ...[
      KeyedSubtree(
        key: ValueKey('option-$i'),
        child: AnswerTile(
          key: picked == null
              ? null
              : i == question.answer
              ? const ValueKey('answer-correct')
              : i == picked
              ? const ValueKey('answer-wrong')
              : null,
          semanticLabel: inlineReadings(option),
          state: picked == null
              ? null
              : i == question.answer
              ? true
              : i == picked
              ? false
              : null,
          onTap: onPick == null ? null : () => onPick!(i),
          child: japanese
              ? Furigana(option, fontSize: 22)
              : Text(
                  option,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.ink),
                ),
        ),
      ),
      const SizedBox(height: 10),
    ],
  ];

  List<Widget> _order() {
    final q = question;
    Widget chunk(int i, String key, ValueChanged<int>? onTap) => Pressable(
      key: ValueKey('$key-$i'),
      onTap: onTap == null ? null : () => onTap(i),
      semanticLabel: inlineReadings(q.options[i]),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.all(Radius.circular(12)),
          border: Border.all(color: const Color(0x335A4885)),
        ),
        child: Furigana(q.options[i]),
      ),
    );
    return [
      Text(
        q.example!.en,
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: AppColors.ink),
      ),
      const SizedBox(height: 16),
      if (typing)
        TextFormField(
          initialValue: typed,
          enabled: onToggleTyping != null,
          onChanged: onTyped,
          style: TextStyle(fontSize: 20, color: AppColors.ink),
          decoration: const InputDecoration(
            hintText: 'Type it in Japanese or romaji',
            filled: true,
            fillColor: Colors.white,
            border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12))),
          ),
        )
      else ...[
        Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.all(10),
          decoration: _box,
          child: Wrap(spacing: 8, runSpacing: 8, children: [for (final i in placed) chunk(i, 'placed', onUnplace)]),
        ),
        const SizedBox(height: 18),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < q.options.length; i++)
              if (!placed.contains(i)) chunk(i, 'chunk', onPlace),
          ],
        ),
      ],
      if (onToggleTyping case final toggle?)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: toggle,
            style: TextButton.styleFrom(foregroundColor: color),
            child: Text(typing ? 'Use the word tiles' : 'Type it instead'),
          ),
        ),
      if (orderRight case final right?) ...[
        const SizedBox(height: 18),
        AnswerTile(
          key: ValueKey(right ? 'answer-correct' : 'answer-wrong'),
          state: right,
          semanticLabel: right ? 'correct' : 'wrong',
          onTap: null,
          child: _Sentence(example: q.example!, color: color, onSpeak: onSpeak, english: false),
        ),
      ],
    ];
  }
}

/// An answer: plain, the right one (green) or the wrong pick (red).
class AnswerTile extends StatelessWidget {
  const AnswerTile({
    super.key,
    required this.child,
    required this.semanticLabel,
    required this.state,
    required this.onTap,
  });
  final Widget child;
  final String semanticLabel;

  /// true: the right answer (shown once answered), false: the wrong pick, null: neither.
  final bool? state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = switch (state) {
      true => (const Color(0xFFDDF0E2), const Color(0xFF2F7A48), CupertinoIcons.checkmark_circle_fill),
      false => (const Color(0xFFF8DDE3), const Color(0xFFB23A55), CupertinoIcons.xmark_circle_fill),
      null => (Colors.white.withValues(alpha: 0.8), AppColors.ink, null),
    };
    return Pressable(
      onTap: onTap,
      semanticLabel: [semanticLabel, if (state case final s?) s ? 'correct' : 'wrong'].join(', '),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        decoration: BoxDecoration(color: bg, borderRadius: const BorderRadius.all(Radius.circular(16))),
        child: Row(
          children: [
            Expanded(child: child),
            if (icon != null) Icon(icon, color: fg),
          ],
        ),
      ),
    );
  }
}

/// The last page of a lesson: correct answers out of [total].
class LessonComplete extends StatelessWidget {
  const LessonComplete({
    super.key,
    required this.correct,
    required this.total,
    required this.color,
    this.title = 'Lesson complete',
    this.note,
  });
  final String title;

  /// One line under the score, e.g. why the lesson did not count.
  final String? note;
  final int correct;
  final int total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              child: const Icon(CupertinoIcons.checkmark_alt, size: 44, color: Colors.white),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.ink),
            ),
            const SizedBox(height: 10),
            Text(
              '$correct/$total',
              style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: color),
            ),
            Text('correct answers', style: TextStyle(fontSize: 15, color: AppColors.muted)),
            if (note case final note?) ...[
              const SizedBox(height: 14),
              Text(
                note,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: AppColors.muted),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
