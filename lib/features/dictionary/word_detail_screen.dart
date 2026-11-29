import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';
import '../review/forget_toggle.dart';
import '../review/forgotten_words.dart';
import '../vocab/vocab_data.dart';
import '../vocab/vocab_lesson_screen.dart' show speakJapanese;
import 'collection.dart';
import 'conjugation.dart';
import 'conjugation_table.dart';
import 'dictionary_db.dart';

void _speak(String kana) => speakJapanese(kana);

final _han = RegExp(r'\p{Script=Han}', unicode: true);

/// Pushes the page of [wordId].
Future<void> openWord(
  BuildContext context, {
  required DictionaryDb db,
  required int wordId,
  required ForgottenWords forgotten,
  required Collection collection,
  Map<String, int> kanjiLevels = const {},
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) => WordDetailScreen(
      db: db,
      wordId: wordId,
      forgotten: forgotten,
      collection: collection,
      kanjiLevels: kanjiLevels,
    ),
  ),
);

/// Everything about one dictionary entry, with 🔊, 🔖 (Forgotten words) and ☆ (Collection).
class WordDetailScreen extends StatefulWidget {
  const WordDetailScreen({
    super.key,
    required this.db,
    required this.wordId,
    required this.forgotten,
    required this.collection,
    this.kanjiLevels = const {},
    this.speak = _speak,
  });
  final DictionaryDb db;
  final int wordId;
  final ForgottenWords forgotten;
  final Collection collection;

  /// JLPT level of each kanji the app teaches; others show without one.
  final Map<String, int> kanjiLevels;
  final void Function(String kana) speak;

  @override
  State<WordDetailScreen> createState() => _WordDetailScreenState();
}

class _WordDetailScreenState extends State<WordDetailScreen> {
  late final _entry = widget.db.entry(widget.wordId);
  bool? _saved;

  @override
  void initState() {
    super.initState();
    widget.collection.load().then((words) {
      if (mounted) setState(() => _saved = words[widget.wordId]?.saved ?? false);
    });
  }

  Future<void> _toggleSaved(WordEntry e) async {
    final saved = !(_saved ?? false);
    setState(() => _saved = saved);
    if (saved) {
      await widget.collection.save(
        WordBrief(
          id: e.id,
          kanji: e.kanji,
          kana: e.kana,
          romaji: e.romaji,
          jlpt: e.jlpt,
          gloss: e.senses.firstOrNull?.gloss ?? '',
        ),
      );
    } else {
      await widget.collection.remove(e.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = _entry;
    return Scaffold(
      backgroundColor: AppColors.mistTop,
      appBar: AppBar(
        backgroundColor: AppColors.mistTop,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AppColors.ink,
        actions: [
          if (e != null) ...[
            ForgetToggle(
              word: VocabWord(e.headword, e.kana, e.jlpt ?? 0, e.senses.firstOrNull?.gloss ?? ''),
              forgotten: widget.forgotten,
            ),
            IconButton(
              tooltip: _saved == true ? 'Saved · tap to remove' : 'Save to Collection',
              color: AppColors.plum,
              icon: Icon(_saved == true ? CupertinoIcons.star_fill : CupertinoIcons.star),
              onPressed: _saved == null ? null : () => _toggleSaved(e),
            ),
          ],
        ],
      ),
      body: e == null
          ? const Center(
              child: Text('This word is not in the dictionary.', style: TextStyle(color: AppColors.muted)),
            )
          : _Body(entry: e, kanjiLevels: widget.kanjiLevels, speak: widget.speak),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.entry, required this.kanjiLevels, required this.speak});
  final WordEntry entry;
  final Map<String, int> kanjiLevels;
  final void Function(String kana) speak;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final conj = Conjugator.fromPos(e.posCodes, written: e.headword, kana: e.kana);
    final others = {...e.kanjiForms, ...e.kanaForms}.where((f) => f != e.headword && f != e.kana).toList();
    final kanji = {for (final m in _han.allMatches(e.headword)) m.group(0)!}.toList();
    final jp = GoogleFonts.notoSansJp(color: AppColors.ink);

    return ListView(
      padding: EdgeInsets.fromLTRB(22, 0, 22, 32 + MediaQuery.paddingOf(context).bottom),
      children: [
        if (e.kanji != null)
          _Copyable(
            text: e.kana,
            child: Text(
              e.kana,
              locale: const Locale('ja'),
              style: jp.copyWith(fontSize: 20, color: AppColors.muted),
            ),
          ),
        _Copyable(
          text: e.headword,
          child: Text(
            e.headword,
            locale: const Locale('ja'),
            style: GoogleFonts.notoSerifJp(fontSize: 44, fontWeight: FontWeight.w600, color: AppColors.ink),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 10,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(e.romaji, style: const TextStyle(fontSize: 15, color: AppColors.muted)),
            if (e.jlpt case final level?) _Tag('N$level', strong: true),
            if (e.isCommon) const _Tag('Common'),
            // Read from the kana: the kanji alone could be read several ways.
            IconButton(
              tooltip: 'Listen',
              color: AppColors.plum,
              icon: const Icon(CupertinoIcons.speaker_2_fill),
              onPressed: () => speak(e.kana),
            ),
          ],
        ),
        const SizedBox(height: 14),
        for (final (i, s) in e.senses.indexed) ...[
          // Part of speech once per group of senses that share it.
          if (s.pos.isNotEmpty && (i == 0 || s.pos.join() != e.senses[i - 1].pos.join()))
            Padding(
              padding: EdgeInsets.only(top: i == 0 ? 0 : 12, bottom: 4),
              child: Text(
                s.pos.join(' · '),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: AppColors.roseDeep),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 26,
                  child: Text('${s.number}', style: const TextStyle(fontSize: 16, color: AppColors.muted)),
                ),
                Expanded(
                  child: Text(s.gloss, style: const TextStyle(fontSize: 16, color: AppColors.ink)),
                ),
              ],
            ),
          ),
        ],
        if (conj != null) ...[const _Section('Conjugation'), ConjugationTable(conjugator: conj, speak: speak)],
        if (others.isNotEmpty) ...[
          const _Section('Other forms'),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              for (final f in others)
                _Copyable(
                  text: f,
                  child: Text(f, locale: const Locale('ja'), style: jp.copyWith(fontSize: 18)),
                ),
            ],
          ),
        ],
        if (kanji.isNotEmpty) ...[
          const _Section('Kanji in this word'),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final k in kanji)
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.85),
                    borderRadius: const BorderRadius.all(Radius.circular(14)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _Copyable(
                        text: k,
                        child: Text(
                          k,
                          locale: const Locale('ja'),
                          style: GoogleFonts.notoSerifJp(fontSize: 28, color: AppColors.ink),
                        ),
                      ),
                      if (kanjiLevels[k] case final level?) ...[const SizedBox(width: 8), _Tag('N$level')],
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 24, bottom: 8),
    child: Text(
      title,
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink),
    ),
  );
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.strong = false});
  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: strong ? AppColors.blush : const Color(0xFFEDE6F5),
      borderRadius: const BorderRadius.all(Radius.circular(10)),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: strong ? AppColors.roseDeep : AppColors.plumMid,
      ),
    ),
  );
}

/// Long-press copies [text].
class _Copyable extends StatelessWidget {
  const _Copyable({required this.text, required this.child});
  final String text;
  final Widget child;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onLongPress: () {
      Clipboard.setData(ClipboardData(text: text));
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text('Copied: $text')));
    },
    child: child,
  );
}
