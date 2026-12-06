import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../notes/floating_note.dart';
import '../notes/notes.dart';
import '../../core/svg/svg_path.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/pressable.dart';
import '../learn/kanji_path.dart' show KanjiEntry;
import '../learn/learn_screen.dart' show levelColor;
import '../vocab/romaji.dart';
import '../vocab/vocab_lesson_screen.dart' show speakJapanese;
import 'kanji_writing.dart';
import 'stroke_scorer.dart';

const _faint = Color(0xFFE4D9EA);
const _good = Color(0xFF3F9A62);
const _bad = Color(0xFFD64A6A);

/// Read and write one kanji at a time: example words to hear, its stroke order animated, then writing it
/// on a canvas that is scored stroke by stroke. The arrows step through [kanji], starting at [start].
class KanjiPracticeScreen extends StatefulWidget {
  const KanjiPracticeScreen({
    super.key,
    required this.kanji,
    required this.start,
    required this.strokes,
    required this.written,
    required this.onWritten,
    this.speak = speakJapanese,
    this.meanings = const {},
  });

  final List<KanjiEntry> kanji;
  final int start;
  final KanjiStrokes strokes;

  /// Kanji already written correctly; they show a check.
  final Set<String> written;

  /// Called each time a kanji is written correctly.
  final ValueChanged<String> onWritten;
  final Future<void> Function(String reading) speak;

  /// Meaning per kanji, shown on its card when given (kanji.json has none).
  final Map<String, String> meanings;

  @override
  State<KanjiPracticeScreen> createState() => _KanjiPracticeScreenState();
}

class _KanjiPracticeScreenState extends State<KanjiPracticeScreen> with SingleTickerProviderStateMixin {
  late var _i = widget.start;
  late final _written = {...widget.written};
  final _ink = <List<Offset>>[];
  WritingScore? _score;
  var _guide = true;
  var _canvas = 300.0;
  List<Path> _paths = const [];
  // Stroke-order demo; value 1 = not playing.
  late final _demo = AnimationController(vsync: this, value: 1);

  KanjiEntry get _entry => widget.kanji[_i];

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => _watch());
  }

  @override
  void dispose() {
    _demo.dispose();
    super.dispose();
  }

  void _load() {
    _paths = [for (final d in widget.strokes[_entry.kanji] ?? const <String>[]) parseSvgPath(d)];
    _ink.clear();
    _score = null;
    _demo
      ..stop()
      ..value = 1
      ..duration = Duration(milliseconds: 600 * math.max(_paths.length, 1));
  }

  /// Plays the stroke order once on the canvas (skipped when the system asks for reduced motion).
  void _watch() {
    // Each kanji says its first example word when it shows; no voice is not worth a message here.
    if (_entry.examples.firstOrNull case (_, final reading)) widget.speak(reading).catchError((_) {});
    if (!mounted || _paths.isEmpty || MediaQuery.of(context).disableAnimations) return;
    setState(() {
      _ink.clear();
      _score = null;
    });
    _demo.forward(from: 0);
  }

  void _go(int i) {
    setState(() {
      _i = i;
      _load();
    });
    _watch();
  }

  void _clear() => setState(() {
    _ink.clear();
    _score = null;
  });

  void _check() {
    final score = scoreWriting(drawn: _ink, canvasSize: _canvas, reference: _paths);
    setState(() => _score = score);
    if (!score.passed) {
      HapticFeedback.selectionClick();
      return;
    }
    HapticFeedback.lightImpact();
    _written.add(_entry.kanji);
    widget.onWritten(_entry.kanji);
  }

  Future<void> _say(String reading) async {
    try {
      await widget.speak(reading);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('No Japanese voice on this device.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final entry = _entry;
    final color = levelColor(entry.level);
    final score = _score;
    final passed = score?.passed ?? false;
    return NoteTopicScope(
      topic: NoteTopic.kanji(entry.kanji),
      child: Scaffold(
        backgroundColor: AppColors.mistTop,
        appBar: AppBar(
          backgroundColor: AppColors.mistTop,
          surfaceTintColor: Colors.transparent,
          foregroundColor: AppColors.ink,
          title: Text(
            'N${entry.level} · ${_i + 1} / ${widget.kanji.length}',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          actions: [
            IconButton(
              tooltip: 'Previous kanji',
              onPressed: _i == 0 ? null : () => _go(_i - 1),
              icon: const Icon(CupertinoIcons.chevron_left),
            ),
            IconButton(
              tooltip: 'Next kanji',
              onPressed: _i == widget.kanji.length - 1 ? null : () => _go(_i + 1),
              icon: const Icon(CupertinoIcons.chevron_right),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ReadCard(
                  entry: entry,
                  meaning: widget.meanings[entry.kanji],
                  strokeCount: _paths.length,
                  written: _written.contains(entry.kanji),
                  color: color,
                  onSpeak: _say,
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Write it',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _watch,
                      style: TextButton.styleFrom(foregroundColor: color),
                      icon: const Icon(CupertinoIcons.play_circle, size: 18),
                      label: const Text('Watch'),
                    ),
                    const SizedBox(width: 4),
                    FilterChip(
                      label: const Text('Guide'),
                      selected: _guide,
                      onSelected: (v) => setState(() => _guide = v),
                      selectedColor: color.withValues(alpha: 0.16),
                      checkmarkColor: color,
                      side: BorderSide(color: color.withValues(alpha: 0.4)),
                      backgroundColor: Colors.white.withValues(alpha: 0.6),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      _canvas = math.min(box.maxWidth, box.maxHeight);
                      return Center(child: _canvasView(color, score));
                    },
                  ),
                ),
                SizedBox(
                  height: 44,
                  child: Center(
                    child: score == null
                        ? null
                        : Text(
                            writingFeedback(score),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: passed ? _good : AppColors.plumMid,
                            ),
                          ),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Pressable(
                        child: OutlinedButton(
                          onPressed: _ink.isEmpty ? null : withHaptic(_clear),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.plum,
                            side: BorderSide(color: color.withValues(alpha: 0.5)),
                            minimumSize: const Size.fromHeight(52),
                            shape: const StadiumBorder(),
                          ),
                          child: Text(score == null || passed ? 'Clear' : 'Try again'),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Pressable(
                        child: FilledButton(
                          onPressed: passed
                              ? (_i == widget.kanji.length - 1 ? () => Navigator.of(context).pop() : () => _go(_i + 1))
                              : (_ink.isEmpty || score != null ? null : _check),
                          style: FilledButton.styleFrom(
                            backgroundColor: color,
                            foregroundColor: Colors.white,
                            minimumSize: const Size.fromHeight(52),
                            shape: const StadiumBorder(),
                            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                          ),
                          child: Text(passed ? (_i == widget.kanji.length - 1 ? 'Done' : 'Next') : 'Check'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _canvasView(Color color, WritingScore? score) {
    final passed = score?.passed ?? false;
    return Semantics(
      label: 'Writing area for ${_entry.kanji}, ${_paths.length} strokes',
      child: Container(
        width: _canvas,
        height: _canvas,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.85),
          borderRadius: const BorderRadius.all(Radius.circular(24)),
          border: Border.all(
            color: score == null ? Colors.white : (passed ? _good : _bad),
            width: score == null ? 1 : 2,
          ),
          boxShadow: [
            BoxShadow(color: AppColors.petalStroke.withValues(alpha: 0.08), offset: Offset(0, 6), blurRadius: 20),
          ],
        ),
        child: ClipRRect(
          borderRadius: const BorderRadius.all(Radius.circular(23)),
          child: GestureDetector(
            onPanStart: passed
                ? null
                : (d) => setState(() {
                    _demo.value = 1; // writing stops the demo
                    if (_score != null) _ink.clear();
                    _score = null;
                    _ink.add([d.localPosition]);
                  }),
            onPanUpdate: passed ? null : (d) => setState(() => _ink.last.add(d.localPosition)),
            // Checks on its own once every stroke is down.
            onPanEnd: passed ? null : (_) => _ink.length == _paths.length ? _check() : null,
            child: AnimatedBuilder(
              animation: _demo,
              builder: (context, _) {
                final demo = _demo.isAnimating;
                return CustomPaint(
                  size: Size.square(_canvas),
                  painter: StrokePainter(
                    paths: demo || _guide || (score != null && !passed) ? _paths : const [],
                    progress: demo ? _demo.value * _paths.length : 0,
                    ink: AppColors.ink,
                    faint: _faint,
                    accent: color,
                    showNumbers: !demo && _guide,
                  ),
                  foregroundPainter: demo
                      ? null
                      : InkPainter(
                          strokes: _ink,
                          color: passed ? _good : AppColors.ink,
                          problem: score?.firstProblem?.index,
                          problemColor: _bad,
                        ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// The "read" half: the kanji, its stroke count, its readings and example words to hear.
class _ReadCard extends StatelessWidget {
  const _ReadCard({
    required this.entry,
    required this.meaning,
    required this.strokeCount,
    required this.written,
    required this.color,
    required this.onSpeak,
  });

  final KanjiEntry entry;
  final String? meaning;
  final int strokeCount;
  final bool written;
  final Color color;
  final ValueChanged<String> onSpeak;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.8),
        borderRadius: const BorderRadius.all(Radius.circular(22)),
        boxShadow: [
          BoxShadow(color: AppColors.petalStroke.withValues(alpha: 0.06), offset: Offset(0, 4), blurRadius: 12),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 86,
            height: 86,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: const BorderRadius.all(Radius.circular(16)),
            ),
            child: Text(
              entry.kanji,
              locale: const Locale('ja'),
              style: GoogleFonts.kleeOne(fontSize: 58, height: 1.1, color: AppColors.ink, fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (meaning case final meaning?)
                  Text(
                    meaning,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
                  ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('$strokeCount strokes', style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
                    if (written) ...[
                      const SizedBox(width: 8),
                      const Icon(CupertinoIcons.checkmark_seal_fill, size: 15, color: _good),
                      const SizedBox(width: 3),
                      const Text('Written', style: TextStyle(fontSize: 12.5, color: _good)),
                    ],
                  ],
                ),
                for (final (label, readings) in [('On', entry.on), ('Kun', entry.kun)])
                  if (readings.isNotEmpty)
                    Semantics(
                      label: '$label reading: ${readings.take(6).join(', ')}',
                      excludeSemantics: true,
                      child: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 32,
                              child: Text(
                                label,
                                style: TextStyle(fontSize: 12, height: 1.5, fontWeight: FontWeight.w700, color: color),
                              ),
                            ),
                            Expanded(
                              child: Wrap(
                                spacing: 12,
                                runSpacing: 4,
                                children: [
                                  // shortcut: shows the first 6 (生 has 18 kun); add a "more" sheet if users want all.
                                  for (final r in readings.take(6))
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          r,
                                          locale: const Locale('ja'),
                                          style: TextStyle(fontSize: 14, color: AppColors.ink),
                                        ),
                                        // The dot only marks where okurigana starts; romaji reads it as one word.
                                        Text(
                                          toRomaji(r.replaceAll('.', '')),
                                          style: TextStyle(fontSize: 11.5, color: AppColors.muted),
                                        ),
                                      ],
                                    ),
                                  if (readings.length > 6)
                                    Text('…', style: TextStyle(fontSize: 14, color: AppColors.muted)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                const SizedBox(height: 4),
                if (entry.examples.isEmpty)
                  Text('Example words are coming soon.', style: TextStyle(fontSize: 13, color: AppColors.muted))
                else
                  for (final (word, reading) in entry.examples)
                    Pressable(
                      onTap: () => onSpeak(reading),
                      semanticLabel: 'Hear $word, $reading',
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Text(
                              word,
                              locale: const Locale('ja'),
                              style: GoogleFonts.notoSerifJp(fontSize: 16, color: AppColors.ink),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text.rich(
                                TextSpan(
                                  text: reading,
                                  children: [
                                    TextSpan(
                                      text: '  ${toRomaji(reading)}',
                                      style: TextStyle(color: AppColors.muted),
                                    ),
                                  ],
                                ),
                                locale: const Locale('ja'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, color: AppColors.plumMid),
                              ),
                            ),
                            Icon(CupertinoIcons.speaker_2_fill, size: 15, color: color),
                          ],
                        ),
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One-line explanation of a writing score that names the stroke.
String writingFeedback(WritingScore s) {
  if (s.passed) return 'Well written!';
  if (!s.countMatches) return 'This kanji has ${s.expectedStrokes} strokes; you drew ${s.drawnStrokes}.';
  final p = s.firstProblem!;
  final n = p.index + 1;
  return switch (p.issue) {
    StrokeIssue.reversed => 'Stroke $n goes the other way.',
    StrokeIssue.wrongOrder => 'Stroke $n is out of order.',
    StrokeIssue.misplaced => 'Stroke $n is in the wrong place.',
    StrokeIssue.wrongShape || StrokeIssue.ok => 'Stroke $n has the wrong shape.',
  };
}

/// The user's strokes; the one the scorer flagged ([problem]) in [problemColor].
class InkPainter extends CustomPainter {
  InkPainter({required this.strokes, required this.color, required this.problem, required this.problemColor});

  final List<List<Offset>> strokes;
  final Color color;
  final int? problem;
  final Color problemColor;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < strokes.length; i++) {
      final pts = strokes[i];
      final paint = Paint()
        ..color = i == problem ? problemColor : color
        ..strokeWidth = size.width * 0.035
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      if (pts.length == 1) {
        canvas.drawCircle(pts.first, paint.strokeWidth / 2, paint..style = PaintingStyle.fill);
        continue;
      }
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (final p in pts.skip(1)) {
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(InkPainter old) => true; // strokes is mutated in place
}

/// KanjiVG strokes in a square over a dashed cross grid. [progress] counts finished strokes
/// (1.5 = first stroke done, second half drawn); strokes not reached yet are [faint].
class StrokePainter extends CustomPainter {
  StrokePainter({
    required this.paths,
    required this.progress,
    required this.ink,
    required this.faint,
    required this.accent,
    this.showNumbers = false,
  });

  final List<Path> paths;
  final double progress;
  final Color ink;
  final Color faint;
  final Color accent;
  final bool showNumbers;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / box;
    final grid = Paint()
      ..color = faint
      ..strokeWidth = 1;
    _dashed(canvas, Offset(size.width / 2, 0), Offset(size.width / 2, size.height), grid);
    _dashed(canvas, Offset(0, size.height / 2), Offset(size.width, size.height / 2), grid);

    Paint pen(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 3.2;

    canvas.save();
    canvas.scale(scale);
    for (var i = 0; i < paths.length; i++) {
      final path = paths[i];
      if (i + 1 <= progress) {
        canvas.drawPath(path, pen(ink));
      } else {
        canvas.drawPath(path, pen(faint));
        if (i < progress) {
          final metric = path.computeMetrics().first;
          canvas.drawPath(metric.extractPath(0, metric.length * (progress - i)), pen(accent));
        }
      }
    }
    canvas.restore();

    if (!showNumbers) return;
    for (var i = 0; i < paths.length; i++) {
      final start = paths[i].computeMetrics().first.getTangentForOffset(0)!.position * scale;
      final tp = TextPainter(
        text: TextSpan(
          text: '${i + 1}',
          style: TextStyle(fontSize: size.width * 0.05, color: accent, fontWeight: FontWeight.w600),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, start - Offset(tp.width + 2, tp.height / 2));
    }
  }

  void _dashed(Canvas canvas, Offset a, Offset b, Paint paint) {
    const dash = 6.0, gap = 5.0;
    final total = (b - a).distance;
    final dir = (b - a) / total;
    for (var d = 0.0; d < total; d += dash + gap) {
      canvas.drawLine(a + dir * d, a + dir * math.min(d + dash, total), paint);
    }
  }

  @override
  bool shouldRepaint(StrokePainter old) =>
      old.progress != progress || old.paths != paths || old.showNumbers != showNumbers || old.accent != accent;
}
