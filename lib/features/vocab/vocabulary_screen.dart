import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/pressable.dart';
import '../learn/learn_screen.dart' show levelColor;
import '../review/forgotten_words.dart';
import 'vocab_data.dart';
import 'vocab_lesson_screen.dart';
import 'vocab_progress.dart';

/// Words in finished lessons, optionally of one level.
int learnedWords(List<VocabLesson> lessons, Map<String, LessonResult> results, {int? level}) => lessons
    .where((l) => (level == null || l.level == level) && results[l.id]?.status == 'done')
    .fold(0, (n, l) => n + l.words.length);

/// Every vocabulary lesson, N5 → N1, all open; the first unfinished one is marked to continue.
class VocabularyScreen extends StatefulWidget {
  const VocabularyScreen({super.key, this.progress, this.loadWords = VocabWord.load, this.forgotten});
  final VocabProgress? progress;

  /// Where the lessons' 🔖 and missed words go.
  final ForgottenWords? forgotten;
  final Future<List<VocabWord>> Function() loadWords;

  @override
  State<VocabularyScreen> createState() => _VocabularyScreenState();
}

class _VocabularyScreenState extends State<VocabularyScreen> {
  late final _progress = widget.progress ?? VocabProgress();
  List<VocabWord>? _words;
  List<VocabLesson> _lessons = const [];
  Map<String, LessonResult> _results = const {};
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (words, results) = await (widget.loadWords(), _progress.load()).wait;
      if (!mounted) return;
      setState(() {
        _words = words;
        _lessons = buildVocabLessons(words);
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

  Future<void> _open(VocabLesson lesson) async {
    final score = await Navigator.of(context).push<double>(
      MaterialPageRoute(
        builder: (_) => VocabLessonScreen(
          lesson: lesson,
          levelWords: [
            for (final w in _words!)
              if (w.level == lesson.level) w,
          ],
          forgotten: widget.forgotten,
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
        title: const Text('Vocabulary', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        backgroundColor: AppColors.mistTop,
        foregroundColor: AppColors.ink,
        surfaceTintColor: Colors.transparent,
      ),
      body: _body(),
    );
  }

  Widget _body() {
    final words = _words;
    if (_error != null) {
      return Center(
        child: Text("Couldn't load the vocabulary.", style: TextStyle(color: AppColors.muted)),
      );
    }
    if (words == null) return Center(child: CircularProgressIndicator(color: AppColors.plum));

    final continueId = _lessons.where((l) => _results[l.id]?.status != 'done').firstOrNull?.id;
    // Header, a level header before each level's first lesson, the lessons, then the credit.
    final items = <Object>[
      'header',
      for (final (i, l) in _lessons.indexed) ...[if (i == 0 || _lessons[i - 1].level != l.level) l.level, l],
      'credit',
    ];
    final learned = learnedWords(_lessons, _results);
    return ListView.builder(
      padding: EdgeInsets.fromLTRB(22, 4, 22, 24 + MediaQuery.paddingOf(context).bottom),
      itemCount: items.length,
      itemBuilder: (context, i) => switch (items[i]) {
        'header' => _Header(learned: learned, total: words.length),
        'credit' => Padding(
          padding: EdgeInsets.only(top: 18),
          child: Text(
            'Vocabulary data: JMdict © EDRDG, CC BY-SA 4.0',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 11.5, color: AppColors.muted),
          ),
        ),
        final int level => _LevelHeader(
          level: level,
          learned: learnedWords(_lessons, _results, level: level),
          total: words.where((w) => w.level == level).length,
        ),
        final VocabLesson l => _LessonTile(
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
            '$learned / $total words learned',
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
              semanticsLabel: 'Vocabulary progress',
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
  final VocabLesson lesson;
  final LessonResult? result;
  final bool isContinue;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = levelColor(lesson.level);
    final n = lesson.words.length;
    final done = result?.status == 'done';
    final status = done
        ? 'done, ${((result!.score ?? 0) * n).round()}/$n'
        : isContinue
        ? 'continue'
        : 'new';
    // A kanji never stands alone in this app: 会う（あう）; kana words are their own reading.
    final preview = lesson.words.take(4).map((w) => w.reading == w.word ? w.word : '${w.word}（${w.reading}）').join(' ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Pressable(
        onTap: onTap,
        semanticLabel: 'N${lesson.level} Lesson ${lesson.number}, $preview, $n words, $status',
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
                      '$n words · ${done ? '${((result!.score ?? 0) * n).round()}/$n' : status}',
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
