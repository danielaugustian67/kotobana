import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/pressable.dart';
import '../learn/kanji_path.dart' show KanjiEntry;
import '../learn/learn_screen.dart' show levelColor;
import 'kanji_practice_screen.dart';
import 'kanji_writing.dart';
import '../profile/daily_stats.dart';

/// Every JLPT kanji, N5 → N1, as tiles; a tile opens it to read and write.
class KanjiScreen extends StatefulWidget {
  const KanjiScreen({
    super.key,
    this.written,
    this.stats,
    this.loadKanji = KanjiEntry.load,
    this.loadStrokes = loadKanjiStrokes,
  });

  final WrittenKanji? written;

  /// Gets each kanji written well, for XP and the streak.
  final DailyStats? stats;
  final Future<List<KanjiEntry>> Function() loadKanji;
  final Future<KanjiStrokes> Function() loadStrokes;

  @override
  State<KanjiScreen> createState() => _KanjiScreenState();
}

class _KanjiScreenState extends State<KanjiScreen> {
  late final _store = widget.written ?? WrittenKanji();
  List<KanjiEntry>? _kanji;
  KanjiStrokes _strokes = const {};
  Set<String> _written = const {};
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final (kanji, strokes, written) = await (widget.loadKanji(), widget.loadStrokes(), _store.load()).wait;
      if (mounted) {
        setState(() {
          _kanji = kanji;
          _strokes = strokes;
          _written = written;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _open(List<KanjiEntry> level, int index) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => KanjiPracticeScreen(
          kanji: level,
          start: index,
          strokes: _strokes,
          written: _written,
          onWritten: (k) async {
            widget.stats?.review(answered: 1, correct: 1);
            final written = await _store.add(k);
            if (mounted) setState(() => _written = written);
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.mistTop,
      appBar: AppBar(
        title: const Text('Kanji', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        backgroundColor: AppColors.mistTop,
        foregroundColor: AppColors.ink,
        surfaceTintColor: Colors.transparent,
      ),
      body: _body(),
    );
  }

  Widget _body() {
    final kanji = _kanji;
    if (_error != null) {
      return Center(
        child: Text("Couldn't load the kanji.", style: TextStyle(color: AppColors.muted)),
      );
    }
    if (kanji == null) return Center(child: CircularProgressIndicator(color: AppColors.plum));

    final levels = [
      for (final n in [5, 4, 3, 2, 1])
        [
          for (final k in kanji)
            if (k.level == n) k,
        ],
    ].where((l) => l.isNotEmpty);
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 0),
          sliver: SliverToBoxAdapter(
            child: _Header(written: kanji.where((k) => _written.contains(k.kanji)).length, total: kanji.length),
          ),
        ),
        for (final level in levels) ...[
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            sliver: SliverToBoxAdapter(
              child: _LevelHeader(
                level: level.first.level,
                written: level.where((k) => _written.contains(k.kanji)).length,
                total: level.length,
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 76,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: level.length,
              itemBuilder: (context, i) =>
                  _KanjiTile(entry: level[i], written: _written.contains(level[i].kanji), onTap: () => _open(level, i)),
            ),
          ),
        ],
        SliverPadding(
          padding: EdgeInsets.fromLTRB(22, 18, 22, 24 + MediaQuery.paddingOf(context).bottom),
          sliver: SliverToBoxAdapter(
            child: Text(
              'Stroke order: KanjiVG © Ulrich Apel, CC BY-SA 3.0',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: AppColors.muted),
            ),
          ),
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.written, required this.total});
  final int written;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$written / $total kanji written',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.plumSoft),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: const BorderRadius.all(Radius.circular(4)),
          child: LinearProgressIndicator(
            value: total == 0 ? 0 : written / total,
            minHeight: 8,
            backgroundColor: AppColors.line,
            color: AppColors.rose,
            semanticsLabel: 'Kanji progress',
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Tap a kanji to hear its words, watch the stroke order and write it.',
          style: TextStyle(fontSize: 13, color: AppColors.muted),
        ),
      ],
    );
  }
}

class _LevelHeader extends StatelessWidget {
  const _LevelHeader({required this.level, required this.written, required this.total});
  final int level;
  final int written;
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
          Text('$written / $total', style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
        ],
      ),
    );
  }
}

class _KanjiTile extends StatelessWidget {
  const _KanjiTile({required this.entry, required this.written, required this.onTap});
  final KanjiEntry entry;
  final bool written;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = levelColor(entry.level);
    return Pressable(
      onTap: onTap,
      semanticLabel: written ? '${entry.kanji}, written' : entry.kanji,
      child: Container(
        decoration: BoxDecoration(
          color: written ? color.withValues(alpha: 0.12) : Colors.white.withValues(alpha: 0.74),
          borderRadius: const BorderRadius.all(Radius.circular(14)),
          border: written ? Border.all(color: color.withValues(alpha: 0.6), width: 1.2) : null,
          boxShadow: [
            BoxShadow(color: AppColors.petalStroke.withValues(alpha: 0.06), offset: Offset(0, 3), blurRadius: 8),
          ],
        ),
        child: Stack(
          children: [
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    entry.readings.firstOrNull ?? '',
                    locale: const Locale('ja'),
                    maxLines: 1,
                    style: TextStyle(fontSize: 11, height: 1.2, color: AppColors.muted),
                  ),
                  Text(
                    entry.kanji,
                    locale: const Locale('ja'),
                    style: GoogleFonts.notoSerifJp(fontSize: 26, height: 1.25, color: AppColors.ink),
                  ),
                ],
              ),
            ),
            if (written)
              Positioned(
                right: 4,
                top: 4,
                child: Icon(CupertinoIcons.checkmark_alt_circle_fill, size: 14, color: color),
              ),
          ],
        ),
      ),
    );
  }
}
