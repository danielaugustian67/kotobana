import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/pressable.dart';
import '../grammar/furigana.dart';
import '../grammar/grammar_data.dart';
import '../kanji/kanji_writing.dart';
import '../listening/listening_data.dart';
import '../vocab/vocab_data.dart';
import '../vocab/vocab_progress.dart';
import '../review/forgotten_words.dart';
import 'goal_check.dart';
import 'kanji_path.dart';
import 'learn_screen.dart' show levelColor;
import 'path_goals.dart';
import 'step_runner.dart';

/// Everything a level's lessons and checks draw on.
typedef LevelData = ({List<VocabWord> words, List<KanjiEntry> kanji, List<GrammarPoint> points, List<PathGoal> goals});

Set<String> doneIn(Map<String, LessonResult> results) => {
  for (final MapEntry(:key, :value) in results.entries)
    if (value.status == 'done') key,
};

/// One goal: its lessons in order, then its check. Each opens the skill's own lesson screen.
class GoalScreen extends StatefulWidget {
  const GoalScreen({
    super.key,
    required this.goal,
    required this.data,
    required this.progress,
    required this.done,
    this.written,
    this.loadStrokes = loadKanjiStrokes,
    this.forgotten,
  });
  final PathGoal goal;
  final LevelData data;
  final VocabProgress progress;
  final Set<String> done;

  /// The Kanji menu's store, so a kanji written here counts there too.
  final WrittenKanji? written;
  final Future<KanjiStrokes> Function() loadStrokes;

  /// Where the Words step's 🔖 and missed words go.
  final ForgottenWords? forgotten;

  @override
  State<GoalScreen> createState() => _GoalScreenState();
}

class _GoalScreenState extends State<GoalScreen> {
  late final _steps = goalSteps(
    widget.goal,
    words: widget.data.words,
    kanji: widget.data.kanji,
    points: widget.data.points,
  );
  late var _done = widget.done;
  late final _written = widget.written ?? WrittenKanji();

  Future<void> _start(GoalStep step) async {
    final done = await runStep(
      context,
      goal: widget.goal,
      steps: _steps,
      step: step,
      data: widget.data,
      progress: widget.progress,
      written: _written,
      loadStrokes: widget.loadStrokes,
      forgotten: widget.forgotten,
    );
    if (done != null && mounted) setState(() => _done = done);
  }

  @override
  Widget build(BuildContext context) {
    final goal = widget.goal;
    final color = levelColor(goal.level);
    final finished = _steps.where((s) => _done.contains(s.id)).length;
    return Scaffold(
      backgroundColor: AppColors.mistTop,
      appBar: AppBar(
        backgroundColor: AppColors.mistTop,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AppColors.ink,
        title: Text('N${goal.level} · Goal', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(22, 8, 22, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          Text(
            goal.title,
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: AppColors.ink),
          ),
          const SizedBox(height: 6),
          Text(goal.canDo, style: TextStyle(fontSize: 15, color: AppColors.muted)),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(4)),
            child: LinearProgressIndicator(
              value: finished / _steps.length,
              minHeight: 8,
              backgroundColor: AppColors.line,
              color: color,
              semanticsLabel: 'Goal progress',
            ),
          ),
          const SizedBox(height: 22),
          for (final (i, step) in _steps.indexed) ...[
            _StepRow(
              step: step,
              color: color,
              done: _done.contains(step.id),
              open: stepOpen(_steps, i, _done),
              onTap: () => _start(step),
            ),
            const SizedBox(height: 10),
          ],
        ],
      ),
    );
  }
}

const _glyphs = {
  StepKind.vocab: '語',
  StepKind.kanji: '字',
  StepKind.grammar: '文',
  StepKind.listening: '聴',
  StepKind.speaking: '話',
};

String _detail(GoalStep s) => switch (s.lesson) {
  final VocabLesson l => '${l.words.length} words',
  final List<KanjiEntry> k => k.map((e) => [e.kanji, for (final r in e.readings.take(1)) '（$r）'].join()).join(' '),
  final GrammarLesson l => l.points.map((p) => inlineReadings(p.pattern)).join(' · '),
  final ListeningLesson l => '${l.sentences.length} sentences',
  _ => '10 questions · pass at ${(checkPass * 100).round()}%',
};

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.step,
    required this.color,
    required this.done,
    required this.open,
    required this.onTap,
  });
  final GoalStep step;
  final Color color;
  final bool done, open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final current = open && !done;
    final glyph = _glyphs[step.kind];
    return Pressable(
      onTap: open ? onTap : null,
      semanticLabel:
          '${step.title}${done
              ? ', done'
              : open
              ? ''
              : ', locked'}',
      child: Opacity(
        opacity: open ? 1 : 0.55,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.85),
            borderRadius: const BorderRadius.all(Radius.circular(20)),
            border: Border.all(color: current ? color : Colors.transparent, width: 1.5),
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: done ? color : color.withValues(alpha: 0.14)),
                child: done
                    ? const Icon(CupertinoIcons.checkmark_alt, color: Colors.white, size: 24)
                    : !open
                    ? Icon(CupertinoIcons.lock_fill, color: color, size: 20)
                    : glyph != null
                    ? Text(
                        glyph,
                        style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: color),
                      )
                    : Icon(CupertinoIcons.flag_fill, color: color, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      step.title,
                      style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.ink),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _detail(step),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: current ? color : AppColors.muted),
                    ),
                  ],
                ),
              ),
              if (open) Icon(CupertinoIcons.chevron_right, color: AppColors.navIdle, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}
