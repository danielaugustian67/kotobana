import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/pressable.dart';
import '../grammar/grammar_data.dart';
import '../learn/learn_screen.dart' show levelColor;
import '../speaking/speaking_lesson_screen.dart';
import '../vocab/vocab_progress.dart';
import 'listening_data.dart';
import 'listening_lesson_screen.dart';

/// Every listening lesson, N5 → N1, all open; the first unfinished one is marked to continue. With [speaking] the
/// same sentences are lessons for saying them aloud.
class ListeningScreen extends StatefulWidget {
  const ListeningScreen({super.key, this.progress, this.loadPoints = GrammarPoint.loadAll, this.speaking = false});
  final VocabProgress? progress;
  final bool speaking;
  final Future<List<GrammarPoint>> Function() loadPoints;

  @override
  State<ListeningScreen> createState() => _ListeningScreenState();
}

class _ListeningScreenState extends State<ListeningScreen> {
  String get _kind => widget.speaking ? 'speaking' : 'listening';
  late final _progress = widget.progress ?? VocabProgress(kind: _kind);
  List<ListeningLesson>? _lessons;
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
        _lessons = buildListeningLessons(points, kind: _kind);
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

  Future<void> _open(ListeningLesson lesson) async {
    final score = await Navigator.of(context).push<double>(
      MaterialPageRoute(
        builder: (_) => widget.speaking
            ? SpeakingLessonScreen(lesson: lesson)
            : ListeningLessonScreen(
                lesson: lesson,
                levelSentences: [
                  for (final l in _lessons!)
                    if (l.level == lesson.level) ...l.sentences,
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
        title: Text(
          widget.speaking ? 'Speaking' : 'Listening',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
        backgroundColor: AppColors.mistTop,
        foregroundColor: AppColors.ink,
        surfaceTintColor: Colors.transparent,
      ),
      body: _body(),
    );
  }

  Widget _body() {
    final lessons = _lessons;
    if (_error != null) {
      return Center(
        child: Text("Couldn't load $_kind.", style: TextStyle(color: AppColors.muted)),
      );
    }
    if (lessons == null) return Center(child: CircularProgressIndicator(color: AppColors.plum));

    final continueId = lessons.where((l) => _results[l.id]?.status != 'done').firstOrNull?.id;
    int total([int? level]) =>
        lessons.where((l) => level == null || l.level == level).fold(0, (n, l) => n + l.sentences.length);
    // Header, a level header before each level's first lesson, then the lessons.
    final items = <Object>[
      'header',
      for (final (i, l) in lessons.indexed) ...[if (i == 0 || lessons[i - 1].level != l.level) l.level, l],
    ];
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(22, 4, 22, 24 + MediaQuery.paddingOf(context).bottom),
      itemCount: items.length,
      itemBuilder: (context, i) => switch (items[i]) {
        'header' => _Header(heard: heardSentences(lessons, _results), total: total(), speaking: widget.speaking),
        final int level => _LevelHeader(
          level: level,
          heard: heardSentences(lessons, _results, level: level),
          total: total(level),
        ),
        final ListeningLesson l => _LessonTile(
          lesson: l,
          result: _results[l.id],
          isContinue: l.id == continueId,
          onTap: () => _open(l),
          speaking: widget.speaking,
        ),
        _ => const SizedBox.shrink(),
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.heard, required this.total, required this.speaking});
  final int heard;
  final int total;
  final bool speaking;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$heard / $total sentences ${speaking ? 'said' : 'understood'}',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.plumSoft),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(4)),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : heard / total,
              minHeight: 8,
              backgroundColor: AppColors.line,
              color: AppColors.rose,
              semanticsLabel: speaking ? 'Speaking progress' : 'Listening progress',
            ),
          ),
          const SizedBox(height: 10),
          Text(
            speaking
                ? 'Hear each sentence, then say it into the microphone. 80% of it heard counts as said.'
                : 'Listen to each sentence, slow it down if you need, then pick what it means.',
            style: TextStyle(fontSize: 13, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _LevelHeader extends StatelessWidget {
  const _LevelHeader({required this.level, required this.heard, required this.total});
  final int level;
  final int heard;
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
          Text('$heard / $total', style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
        ],
      ),
    );
  }
}

class _LessonTile extends StatelessWidget {
  const _LessonTile({
    required this.lesson,
    required this.result,
    required this.isContinue,
    required this.onTap,
    required this.speaking,
  });
  final ListeningLesson lesson;
  final bool speaking;
  final LessonResult? result;
  final bool isContinue;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = levelColor(lesson.level);
    final n = lesson.sentences.length;
    final count = '$n sentences';
    final done = result?.status == 'done';
    final status = done
        ? '${((result!.score ?? 0) * n).round()}/$n'
        : isContinue
        ? 'continue'
        : 'new';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Pressable(
        onTap: onTap,
        semanticLabel: 'N${lesson.level} Lesson ${lesson.number}, $count, ${done ? 'done, $status' : status}',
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
                  done ? CupertinoIcons.checkmark_alt : (speaking ? CupertinoIcons.mic : CupertinoIcons.headphones),
                  size: 18,
                  color: done ? Colors.white : color,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Lesson ${lesson.number}',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$count · $status',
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
