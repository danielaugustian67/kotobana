import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/pressable.dart';
import '../learn/learn_screen.dart' show levelColor;
import '../vocab/vocab_progress.dart';
import 'furigana.dart';
import 'grammar_data.dart';
import 'grammar_lesson_screen.dart';

/// Patterns in finished lessons, optionally of one level.
int learnedPatterns(List<GrammarLesson> lessons, Map<String, LessonResult> results, {int? level}) => lessons
    .where((l) => (level == null || l.level == level) && results[l.id]?.status == 'done')
    .fold(0, (n, l) => n + l.points.length);

/// Every grammar lesson, N5 → N1, all open; the first unfinished one is marked to continue.
class GrammarScreen extends StatefulWidget {
  const GrammarScreen({super.key, this.progress, this.loadPoints = GrammarPoint.loadAll});
  final VocabProgress? progress;
  final Future<List<GrammarPoint>> Function() loadPoints;

  @override
  State<GrammarScreen> createState() => _GrammarScreenState();
}

class _GrammarScreenState extends State<GrammarScreen> {
  late final _progress = widget.progress ?? VocabProgress(kind: 'grammar');
  List<GrammarPoint>? _points;
  List<GrammarLesson> _lessons = const [];
  Map<String, LessonResult> _results = const {};
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (points, results) = await (widget.loadPoints(), _progress.load()).wait;
      if (!mounted) return;
      setState(() {
        _points = points;
        _lessons = buildGrammarLessons(points);
        _results = results;
      });
      _sync();
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _sync() async {
    final results = await _progress.sync();
    if (mounted) setState(() => _results = results);
  }

  Future<void> _open(GrammarLesson lesson) async {
    final score = await Navigator.of(context).push<double>(
      MaterialPageRoute(
        builder: (_) => GrammarLessonScreen(
          lesson: lesson,
          levelPoints: [
            for (final p in _points!)
              if (p.level == lesson.level) p,
          ],
        ),
      ),
    );
    if (score == null) return;
    final results = await _progress.complete(lesson.id, score);
    if (!mounted) return;
    setState(() => _results = results);
    _sync();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.mistTop,
      appBar: AppBar(
        title: const Text('Grammar', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        backgroundColor: AppColors.mistTop,
        foregroundColor: AppColors.ink,
        surfaceTintColor: Colors.transparent,
      ),
      body: _body(),
    );
  }

  Widget _body() {
    final points = _points;
    if (_error != null) {
      return Center(
        child: Text("Couldn't load grammar.", style: TextStyle(color: AppColors.muted)),
      );
    }
    if (points == null) return Center(child: CircularProgressIndicator(color: AppColors.plum));

    final continueId = _lessons.where((l) => _results[l.id]?.status != 'done').firstOrNull?.id;
    // Header, a level header before each level's first lesson, then the lessons.
    final items = <Object>[
      'header',
      for (final (i, l) in _lessons.indexed) ...[if (i == 0 || _lessons[i - 1].level != l.level) l.level, l],
    ];
    final learned = learnedPatterns(_lessons, _results);
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(22, 4, 22, 24 + MediaQuery.paddingOf(context).bottom),
      itemCount: items.length,
      itemBuilder: (context, i) => switch (items[i]) {
        'header' => _Header(learned: learned, total: points.length),
        final int level => _LevelHeader(
          level: level,
          learned: learnedPatterns(_lessons, _results, level: level),
          total: points.where((p) => p.level == level).length,
        ),
        final GrammarLesson l => _LessonTile(
          lesson: l,
          result: _results[l.id],
          isContinue: l.id == continueId,
          onTap: () => _open(l),
        ),
        _ => const SizedBox.shrink(),
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.learned, required this.total});
  final int learned;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$learned / $total patterns learned',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.plumSoft),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(4)),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : learned / total,
              minHeight: 8,
              backgroundColor: AppColors.line,
              color: AppColors.rose,
              semanticsLabel: 'Grammar progress',
            ),
          ),
        ],
      ),
    );
  }
}

class _LevelHeader extends StatelessWidget {
  const _LevelHeader({required this.level, required this.learned, required this.total});
  final int level;
  final int learned;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(2, 20, 2, 10),
      child: Row(
        children: [
          Text(
            'N$level',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: levelColor(level)),
          ),
          const SizedBox(width: 12),
          Expanded(child: Divider(color: AppColors.petal.withValues(alpha: 0.2))),
          const SizedBox(width: 12),
          Text('$learned / $total', style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
        ],
      ),
    );
  }
}

class _LessonTile extends StatelessWidget {
  const _LessonTile({required this.lesson, required this.result, required this.isContinue, required this.onTap});
  final GrammarLesson lesson;
  final LessonResult? result;
  final bool isContinue;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = levelColor(lesson.level);
    final n = lesson.points.length;
    final count = '$n ${n == 1 ? 'pattern' : 'patterns'}';
    final done = result?.status == 'done';
    final status = done
        ? 'done, ${((result!.score ?? 0) * n).round()}/$n'
        : isContinue
        ? 'continue'
        : 'new';
    // A kanji never stands alone in this app: 〜前（まえ）に.
    final preview = lesson.points.map((p) => inlineReadings(p.pattern)).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Pressable(
        onTap: onTap,
        semanticLabel: 'N${lesson.level} Lesson ${lesson.number}, $preview, $count, $status',
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: isContinue ? 0.95 : 0.74),
            borderRadius: const BorderRadius.all(Radius.circular(18)),
            border: isContinue ? Border.all(color: color, width: 1.5) : null,
            boxShadow: [
              BoxShadow(color: AppColors.petalStroke.withValues(alpha: 0.06), offset: Offset(0, 4), blurRadius: 12),
            ],
          ),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(shape: BoxShape.circle, color: done ? color : color.withValues(alpha: 0.14)),
                child: Icon(
                  done ? CupertinoIcons.checkmark_alt : CupertinoIcons.play_fill,
                  size: 18,
                  color: done ? Colors.white : color,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Lesson ${lesson.number}',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            preview,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            locale: const Locale('ja'),
                            style: GoogleFonts.notoSerifJp(fontSize: 14, color: AppColors.plumMid),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$count · ${done ? '${((result!.score ?? 0) * n).round()}/$n' : status}',
                      style: TextStyle(fontSize: 12.5, color: isContinue ? color : AppColors.muted),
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
}
