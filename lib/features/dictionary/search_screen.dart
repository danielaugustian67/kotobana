import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';
import '../review/forgotten_words.dart';
import 'collection.dart';
import 'dictionary_db.dart';
import 'search_history.dart';
import 'search_service.dart';
import 'word_detail_screen.dart';

/// Search in kanji, kana, romaji or English; recent words while the box is empty.
class SearchScreen extends StatefulWidget {
  const SearchScreen({
    super.key,
    required this.db,
    required this.history,
    required this.forgotten,
    required this.collection,
    this.kanjiLevels = const {},
  });
  final DictionaryDb db;
  final SearchHistory history;
  final ForgottenWords forgotten;
  final Collection collection;
  final Map<String, int> kanjiLevels;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final _search = SearchService(widget.db.db);
  final _field = TextEditingController();
  Timer? _debounce;
  String _query = '';
  List<SearchHit> _hits = const [];
  List<WordBrief> _recent = const [];

  @override
  void initState() {
    super.initState();
    _loadRecent();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _field.dispose();
    super.dispose();
  }

  Future<void> _loadRecent() async {
    final ids = await widget.history.load();
    final briefs = widget.db.briefs(ids);
    if (mounted) setState(() => _recent = [for (final id in ids) ?briefs[id]]);
  }

  void _changed(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 150), () {
      final q = text.trim();
      setState(() {
        _query = q;
        _hits = q.isEmpty ? const [] : _search.search(q);
      });
    });
  }

  Future<void> _open(int wordId) async {
    await widget.history.add(wordId);
    if (!mounted) return;
    await openWord(
      context,
      db: widget.db,
      wordId: wordId,
      forgotten: widget.forgotten,
      collection: widget.collection,
      kanjiLevels: widget.kanjiLevels,
    );
    _loadRecent();
  }

  @override
  Widget build(BuildContext context) {
    final rows = _query.isEmpty
        ? [
            for (final b in _recent)
              WordRow(headword: b.headword, kana: b.kana, gloss: b.gloss, jlpt: b.jlpt, onTap: () => _open(b.id)),
          ]
        : [
            for (final h in _hits)
              WordRow(
                headword: h.headword,
                kana: h.kana,
                gloss: h.gloss,
                jlpt: h.jlptLevel,
                onTap: () => _open(h.wordId),
              ),
          ];
    return Scaffold(
      backgroundColor: AppColors.mistTop,
      appBar: AppBar(
        backgroundColor: AppColors.mistTop,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AppColors.ink,
        titleSpacing: 0,
        title: TextField(
          controller: _field,
          autofocus: true,
          onChanged: _changed,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(hintText: 'Kanji, kana, romaji or English', border: InputBorder.none),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + MediaQuery.paddingOf(context).bottom),
        children: [
          if (_query.isEmpty && _recent.isNotEmpty)
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Recent',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.muted),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    await widget.history.clear();
                    _loadRecent();
                  },
                  style: TextButton.styleFrom(foregroundColor: AppColors.plum),
                  child: const Text('Clear'),
                ),
              ],
            ),
          if (_query.isNotEmpty && _hits.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: Center(
                child: Text('No words found.', style: TextStyle(color: AppColors.muted)),
              ),
            ),
          ...rows,
        ],
      ),
    );
  }
}

/// One word in a list: headword, reading, first meaning, level.
class WordRow extends StatelessWidget {
  const WordRow({super.key, required this.headword, required this.kana, required this.gloss, this.jlpt, this.onTap});
  final String headword, kana, gloss;
  final int? jlpt;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: const BorderRadius.all(Radius.circular(12)),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      headword,
                      locale: const Locale('ja'),
                      style: GoogleFonts.notoSansJp(fontSize: 18, fontWeight: FontWeight.w600, color: AppColors.ink),
                    ),
                    if (kana != headword) ...[
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          kana,
                          locale: const Locale('ja'),
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.notoSansJp(fontSize: 14, color: AppColors.muted),
                        ),
                      ),
                    ],
                  ],
                ),
                Text(
                  gloss,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 14, color: AppColors.plumMid),
                ),
              ],
            ),
          ),
          if (jlpt case final level?)
            Text(
              'N$level',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.roseDeep),
            ),
          if (onTap != null) ...[
            const SizedBox(width: 6),
            const Icon(CupertinoIcons.chevron_right, size: 16, color: AppColors.plumSoft),
          ],
        ],
      ),
    ),
  );
}
