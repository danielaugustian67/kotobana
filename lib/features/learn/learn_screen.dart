import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/pressable.dart';
import '../grammar/grammar_data.dart';
import '../vocab/vocab_data.dart';
import '../vocab/vocab_progress.dart';
import '../review/forgotten_words.dart';
import 'goal_screen.dart';
import 'kanji_path.dart';
import 'path_goals.dart';
import 'step_runner.dart';

Future<LevelData> loadLevelData() async {
  final (words, kanji, points, goals) = await (
    VocabWord.load(),
    KanjiEntry.load(),
    GrammarPoint.loadAll(),
    PathGoal.load(),
  ).wait;
  return (words: words, kanji: kanji, points: points, goals: goals);
}

/// The first goal not yet reached, with its steps and 1-based place in its level; null once every goal is reached.
({PathGoal goal, List<GoalStep> steps, int number})? currentGoal(LevelData data, Set<String> done) {
  var number = 0;
  for (final (i, g) in data.goals.indexed) {
    number = i > 0 && data.goals[i - 1].level == g.level ? number + 1 : 1;
    final steps = goalSteps(g, words: data.words, kanji: data.kanji, points: data.points);
    if (!steps.every((s) => done.contains(s.id))) return (goal: g, steps: steps, number: number);
  }
  return null;
}

/// Learn tab: each level's "can do" goals as 3D nodes on a snaking path.
class LearnScreen extends StatefulWidget {
  const LearnScreen({super.key, this.progress, this.loadData = loadLevelData, this.forgotten});

  final VocabProgress? progress;

  /// Where the Words step's 🔖 and missed words go.
  final ForgottenWords? forgotten;
  final Future<LevelData> Function() loadData;

  @override
  State<LearnScreen> createState() => _LearnScreenState();
}

class _LearnScreenState extends State<LearnScreen> {
  // shortcut: path progress stays on the device (no api); sync it like the menus once the path's ids are settled.
  late final _progress = widget.progress ?? VocabProgress(kind: 'path');
  LevelData? _data;

  /// Each goal's steps by goal id, built once: ~400 goals are too many to build on every rebuild.
  var _steps = <String, List<GoalStep>>{};
  var _done = <String>{};
  Object? _error;

  /// The goal whose card is open; one at a time.
  String? _openGoal;
  ScrollController? _scroll;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final (data, results) = await (widget.loadData(), _progress.load()).wait;
      if (mounted) {
        setState(() {
          _data = data;
          _steps = {
            for (final g in data.goals) g.id: goalSteps(g, words: data.words, kanji: data.kanji, points: data.points),
          };
          _done = doneIn(results);
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _open(PathGoal goal) async {
    setState(() => _openGoal = null);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            GoalScreen(goal: goal, data: _data!, progress: _progress, done: _done, forgotten: widget.forgotten),
      ),
    );
    final results = await _progress.load();
    if (mounted) setState(() => _done = doneIn(results));
  }

  /// Start runs the next step; a reached goal has none, so it opens the goal screen to review.
  Future<void> _start(PathGoal goal, List<GoalStep> steps) async {
    final step = nextStep(steps, _done);
    if (step == null) return _open(goal);
    setState(() => _openGoal = null);
    final done = await runStep(
      context,
      goal: goal,
      steps: steps,
      step: step,
      data: _data!,
      progress: _progress,
      forgotten: widget.forgotten,
    );
    if (done != null && mounted) setState(() => _done = done);
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final padding = EdgeInsets.fromLTRB(22, 14, 22, 32 + MediaQuery.paddingOf(context).bottom);
    final title = SizedBox(
      height: _titleH,
      child: Text(
        'Learning Path',
        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: AppColors.ink),
      ),
    );
    if (_error != null || data == null) {
      return ListView(
        padding: padding,
        children: [
          title,
          if (_error != null)
            Text("Couldn't load the learning path.", style: TextStyle(color: AppColors.muted))
          else
            Center(child: CircularProgressIndicator(color: AppColors.plum)),
        ],
      );
    }
    // A level header (goal null) or a goal with its 0-based place in its level.
    final items = <({int level, int n, PathGoal? goal})>[];
    for (final (i, g) in data.goals.indexed) {
      if (i == 0 || data.goals[i - 1].level != g.level) items.add((level: g.level, n: -1, goal: null));
      items.add((level: g.level, n: items.last.n + 1, goal: g));
    }
    final current = data.goals.where((g) => !_steps[g.id]!.every((s) => _done.contains(s.id))).firstOrNull;
    double? alignAt(int i) =>
        i >= 0 && i < items.length && items[i].goal != null ? _zig[items[i].n % _zig.length] : null;

    return LayoutBuilder(
      builder: (context, box) {
        // Every row has a fixed height while no card is open, so the current node's offset is known up front.
        final at = items.indexWhere((it) => it.goal != null && it.goal == current);
        _scroll ??= ScrollController(
          initialScrollOffset: at < 0
              ? 0
              : math.max(
                  0,
                  padding.top +
                      _titleH +
                      items.take(at).fold(0.0, (sum, it) => sum + (it.goal == null ? _headerH : _rowH)) +
                      _rowH / 2 -
                      box.maxHeight / 2,
                ),
        );
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: _openGoal == null ? null : () => setState(() => _openGoal = null),
          child: ListView.builder(
            controller: _scroll,
            padding: padding,
            itemCount: items.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) return title;
              final it = items[i - 1];
              final goal = it.goal;
              if (goal == null) {
                return SizedBox(
                  height: _headerH,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _LevelHeader(level: it.level, title: _levelTitles[it.level] ?? ''),
                  ),
                );
              }
              final steps = _steps[goal.id]!;
              return _NodeRow(
                goal: goal,
                number: it.n + 1,
                steps: steps,
                done: steps.where((s) => _done.contains(s.id)).length,
                next: nextStep(steps, _done),
                current: goal == current,
                align: alignAt(i - 1)!,
                open: _openGoal == goal.id,
                onTap: () => setState(() => _openGoal = _openGoal == goal.id ? null : goal.id),
                onStart: () => _start(goal, steps),
                onAll: () => _open(goal),
              );
            },
          ),
        );
      },
    );
  }
}

const _titleH = 58.0, _headerH = 100.0, _rowH = 104.0;

/// Node face size and the depth of its 3D lip.
const _nodeW = 72.0, _nodeH = 62.0, _lip = 7.0;

/// Node places across a row, -1 left to 1 right: a smooth snake.
const _zig = [0.0, -0.35, -0.6, -0.35, 0.0, 0.35, 0.6, 0.35];

const _levelTitles = {
  5: 'Everyday life',
  4: 'Getting around',
  3: 'Living in Japan',
  2: 'Work and the news',
  1: 'Fluent',
};

/// [color] darkened for a 3D lip.
Color _lipOf(Color color) => Color.lerp(color, Colors.black, 0.25)!;

/// Face of a node not started yet: the theme's page tint, washed out.
Color get _lockedFace => Color.lerp(AppColors.lavender, Colors.white, 0.5)!;

class _LevelHeader extends StatelessWidget {
  const _LevelHeader({required this.level, required this.title});
  final int level;
  final String title;

  @override
  Widget build(BuildContext context) {
    final color = levelColor(level);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 13),
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.all(Radius.circular(18)),
        boxShadow: [BoxShadow(color: _lipOf(color), offset: const Offset(0, 5))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'LEVEL N$level',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1, color: Colors.white70),
          ),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

/// A 3D button: a face over a darker lip, sinking onto the lip while pressed.
class _Bump extends StatefulWidget {
  const _Bump({
    required this.face,
    required this.lip,
    required this.height,
    required this.radius,
    required this.label,
    required this.onTap,
    required this.child,
    this.width,
  });
  final Color face, lip;
  final double? width;
  final double height;
  final BorderRadius radius;
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_Bump> createState() => _BumpState();
}

class _BumpState extends State<_Bump> {
  var _down = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true, // its own node, not merged into the row's
      button: true,
      label: widget.label,
      child: GestureDetector(
        onTap: withHaptic(widget.onTap),
        onTapDown: (_) => _set(true),
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        child: ExcludeSemantics(
          child: SizedBox(
            width: widget.width,
            height: widget.height + _lip,
            child: Align(
              alignment: Alignment.topCenter,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 70),
                margin: EdgeInsets.only(top: _down ? _lip : 0),
                height: widget.height,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: widget.face,
                  borderRadius: widget.radius,
                  boxShadow: [BoxShadow(color: widget.lip, offset: Offset(0, _down ? 0 : _lip))],
                ),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NodeRow extends StatelessWidget {
  const _NodeRow({
    required this.goal,
    required this.number,
    required this.steps,
    required this.done,
    required this.next,
    required this.current,
    required this.align,
    required this.open,
    required this.onTap,
    required this.onStart,
    required this.onAll,
  });
  final PathGoal goal;

  /// 1-based place in its level.
  final int number;
  final List<GoalStep> steps;
  final int done;
  final GoalStep? next;
  final bool current, open;

  /// This node's place across the row, as in [_zig].
  final double align;
  final VoidCallback onTap, onStart, onAll;

  @override
  Widget build(BuildContext context) {
    final color = levelColor(goal.level);
    final reached = done == steps.length;
    final fresh = done == 0 && !current;
    const top = _rowH - _nodeH - _lip - 4; // the space above holds the START bubble
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final x = w / 2 + align * (w / 2 - _nodeW / 2 - 10);
        return Column(
          children: [
            SizedBox(
              height: _rowH,
              child: Stack(
                clipBehavior: Clip.none, // the progress ring reaches past the row
                children: [
                  if (!reached && !fresh)
                    Positioned(
                      left: x - 47,
                      top: top + _nodeH / 2 - 47,
                      width: 94,
                      height: 94,
                      child: ExcludeSemantics(
                        child: CircularProgressIndicator(
                          value: done / steps.length,
                          strokeWidth: 7,
                          strokeCap: StrokeCap.round,
                          color: color,
                          backgroundColor: color.withValues(alpha: 0.18),
                        ),
                      ),
                    ),
                  Positioned(
                    left: x - _nodeW / 2,
                    top: top,
                    child: _Bump(
                      face: fresh ? _lockedFace : color,
                      lip: fresh ? AppColors.lavender : _lipOf(color),
                      width: _nodeW,
                      height: _nodeH,
                      radius: const BorderRadius.all(Radius.elliptical(_nodeW / 2, _nodeH / 2)),
                      label: '${goal.title}, $done of ${steps.length}${reached ? ', reached' : ''}',
                      onTap: onTap,
                      child: reached
                          ? const Icon(CupertinoIcons.checkmark_alt, color: Colors.white, size: 32)
                          : current
                          ? const Icon(CupertinoIcons.star_fill, color: Colors.white, size: 30)
                          : Text(
                              '$number',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                color: fresh ? AppColors.navIdle : Colors.white,
                              ),
                            ),
                    ),
                  ),
                  if (current && !open)
                    Positioned(
                      left: x - 50,
                      width: 100,
                      top: 0,
                      child: GestureDetector(
                        onTap: onTap,
                        excludeFromSemantics: true,
                        child: _StartBubble(color: color),
                      ),
                    ),
                ],
              ),
            ),
            if (open)
              _NodeCard(
                goal: goal,
                color: color,
                arrowX: x,
                done: done,
                steps: steps.length,
                next: next,
                onStart: onStart,
                onAll: onAll,
              ),
          ],
        );
      },
    );
  }
}

/// "START" over the current node; it bobs a few times, then rests, so the screen can settle.
class _StartBubble extends StatefulWidget {
  const _StartBubble({required this.color});
  final Color color;

  @override
  State<_StartBubble> createState() => _StartBubbleState();
}

class _StartBubbleState extends State<_StartBubble> with SingleTickerProviderStateMixin {
  late final _bob = AnimationController(vsync: this, duration: const Duration(milliseconds: 550));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_bob.isAnimating && _bob.value == 0 && !MediaQuery.disableAnimationsOf(context)) {
      _bob.repeat(reverse: true, count: 6);
    }
  }

  @override
  void dispose() {
    _bob.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _bob,
        builder: (context, child) =>
            Transform.translate(offset: Offset(0, -4 * Curves.easeInOut.transform(_bob.value)), child: child),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: const BorderRadius.all(Radius.circular(12)),
                border: Border.all(color: _lockedFace, width: 2),
              ),
              child: Text(
                'START',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 0.6, color: widget.color),
              ),
            ),
            CustomPaint(size: const Size(14, 7), painter: _Arrow(Colors.white, down: true)),
          ],
        ),
      ),
    );
  }
}

/// The open node's card: what comes next, START (REVIEW once reached) and the goal's full step list.
class _NodeCard extends StatelessWidget {
  const _NodeCard({
    required this.goal,
    required this.color,
    required this.arrowX,
    required this.done,
    required this.steps,
    required this.next,
    required this.onStart,
    required this.onAll,
  });
  final PathGoal goal;
  final Color color;

  /// Where the node sits across the row, for the arrow pointing at it.
  final double arrowX;
  final int done, steps;
  final GoalStep? next;
  final VoidCallback onStart, onAll;

  @override
  Widget build(BuildContext context) {
    final next = this.next;
    final label = next == null ? 'REVIEW' : 'START';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.only(left: math.max(0, arrowX - 11)),
          child: CustomPaint(size: const Size(22, 11), painter: _Arrow(color, down: false)),
        ),
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 18),
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
          decoration: BoxDecoration(
            color: color,
            borderRadius: const BorderRadius.all(Radius.circular(20)),
            boxShadow: [BoxShadow(color: _lipOf(color), offset: const Offset(0, 6))],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                goal.title,
                style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Colors.white),
              ),
              const SizedBox(height: 3),
              Text(
                next == null ? 'Reached · $done/$steps' : 'Next: ${next.title} · $done/$steps',
                style: const TextStyle(fontSize: 14, color: Colors.white),
              ),
              const SizedBox(height: 14),
              _Bump(
                face: Colors.white,
                lip: Color.lerp(color, Colors.white, 0.75)!,
                height: 48,
                radius: const BorderRadius.all(Radius.circular(14)),
                label: label,
                onTap: onStart,
                child: Text(
                  label,
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, letterSpacing: 0.8, color: color),
                ),
              ),
              Center(
                child: TextButton(
                  onPressed: onAll,
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  child: const Text('See all steps', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A small triangle: the bubble's tail (pointing down) or the card's pointer (pointing up).
class _Arrow extends CustomPainter {
  _Arrow(this.color, {required this.down});
  final Color color;
  final bool down;

  @override
  void paint(Canvas canvas, Size size) {
    final path = down
        ? (Path()
            ..lineTo(size.width, 0)
            ..lineTo(size.width / 2, size.height))
        : (Path()
            ..moveTo(0, size.height)
            ..lineTo(size.width / 2, 0)
            ..lineTo(size.width, size.height));
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Arrow old) => old.color != color || old.down != down;
}

/// Unit and accent color per JLPT level, matching its island season.
Color levelColor(int level) => switch (level) {
  5 => AppColors.rose,
  4 => const Color(0xFF3F9A62),
  3 => const Color(0xFFD9692F),
  2 => const Color(0xFF4F84C4),
  _ => const Color(0xFF7E62A6),
};
