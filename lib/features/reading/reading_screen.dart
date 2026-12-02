import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/pressable.dart';
import '../learn/learn_screen.dart' show levelColor;
import '../vocab/vocab_progress.dart';
import 'reading_data.dart';
import 'reading_lesson_screen.dart';

/// Every reading passage, N5 → N1, all open; the first unfinished one is marked to continue.
class ReadingScreen extends StatefulWidget {
  const ReadingScreen({super.key, this.progress, this.loadPassages = ReadingPassage.loadAll});
  final VocabProgress? progress;
  final Future<List<ReadingPassage>> Function() loadPassages;

  @override
  State<ReadingScreen> createState() => _ReadingScreenState();
}

class _ReadingScreenState extends State<ReadingScreen> {
  late final _progress = widget.progress ?? VocabProgress(kind: 'reading');
  List<ReadingLesson>? _lessons;
  Map<String, LessonResult> _results = const {};
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (passages, results) = await (widget.loadPassages(), _progress.load()).wait;
      if (!mounted) return;
      setState(() {
        _lessons = buildReadingLessons(passages);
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

  Future<void> _open(ReadingLesson lesson) async {
    final score = await Navigator.of(context)
        .push<double>(MaterialPageRoute(builder: (_) => ReadingLessonScreen(lesson: lesson)));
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
        title: const Text('Reading', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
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
        child: Text("Couldn't load reading.", style: TextStyle(color: AppColors.muted)),
      );
    }
    if (lessons == null) return Center(child: CircularProgressIndicator(color: AppColors.plum));

    final continueId = lessons.where((l) => _results[l.id]?.status != 'done').firstOrNull?.id;
    int total([int? level]) => lessons.where((l) => level == null || l.level == level).length;
    // Header, a level header before each level's first lesson, then the lessons.
    final items = <Object>[
      'header',
      for (final (i, l) in lessons.indexed) ...[if (i == 0 || lessons[i - 1].level != l.level) l.level, l],
    ];
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(22, 4, 22, 24 + MediaQuery.paddingOf(context).bottom),
      itemCount: items.length,
      itemBuilder: (context, i) => switch (items[i]) {
        'header' => _Header(read: readPassages(lessons, _results), total: total()),
        final int level => _LevelHeader(
          level: level,
          read: readPassages(lessons, _results, level: level),
          total: total(level),
        ),
        final ReadingLesson l => _LessonTile(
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
  const _Header({required this.read, required this.total});
  final int read;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$read / $total texts read',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.plumSoft),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: const BorderRadius.all(Radius.circular(4)),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : read / total,
              minHeight: 8,
              backgroundColor: AppColors.line,
              color: AppColors.rose,
              semanticsLabel: 'Reading progress',
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Read each text, with kana and romaji help or without, then answer its questions.',
            style: TextStyle(fontSize: 13, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _LevelHeader extends StatelessWidget {
  const _LevelHeader({required this.level, required this.read, required this.total});
  final int level;
  final int read;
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
          Text('$read / $total', style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
        ],
      ),
    );
  }
}

const _icons = {
  'sign': CupertinoIcons.info_circle,
  'notice': CupertinoIcons.doc_text,
  'message': CupertinoIcons.envelope,
  'story': CupertinoIcons.book,
};

class _LessonTile extends StatelessWidget {
  const _LessonTile({required this.lesson, required this.result, required this.isContinue, required this.onTap});
  final ReadingLesson lesson;
  final LessonResult? result;
  final bool isContinue;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = levelColor(lesson.level);
    final type = lesson.passage.type;
    final n = lesson.passage.questions.length;
    final count = '${type[0].toUpperCase()}${type.substring(1)} · $n questions';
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
        semanticLabel:
            'N${lesson.level} Lesson ${lesson.number}, ${count.replaceAll(' ·', ',')}, ${done ? 'done, $status' : status}',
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
                  done ? CupertinoIcons.checkmark_alt : (_icons[type] ?? CupertinoIcons.book),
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
