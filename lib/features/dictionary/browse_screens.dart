import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../learn/path_goals.dart';
import '../review/forgotten_words.dart';
import '../vocab/vocab_data.dart';
import 'collection.dart';
import 'dictionary_db.dart';
import 'search_screen.dart' show WordRow;
import 'word_detail_screen.dart';

PreferredSizeWidget _bar(String title) => AppBar(
  backgroundColor: AppColors.mistTop,
  surfaceTintColor: Colors.transparent,
  foregroundColor: AppColors.ink,
  title: Text(title),
);

EdgeInsets _padding(BuildContext context) => EdgeInsets.fromLTRB(16, 4, 16, 24 + MediaQuery.paddingOf(context).bottom);

/// Every JLPT word of one level in the dictionary, loaded a page at a time as the list scrolls.
class LevelWordsScreen extends StatefulWidget {
  const LevelWordsScreen({
    super.key,
    required this.db,
    required this.level,
    required this.forgotten,
    required this.collection,
    this.kanjiLevels = const {},
  });
  final DictionaryDb db;
  final int level;
  final ForgottenWords forgotten;
  final Collection collection;
  final Map<String, int> kanjiLevels;

  @override
  State<LevelWordsScreen> createState() => _LevelWordsScreenState();
}

class _LevelWordsScreenState extends State<LevelWordsScreen> {
  static const _page = 50;
  late final _count = widget.db.levelCount(widget.level);
  final _pages = <int, List<WordBrief>>{};

  WordBrief? _at(int i) {
    final page = _pages[i ~/ _page] ??= widget.db.levelWords(widget.level, limit: _page, offset: i ~/ _page * _page);
    return i % _page < page.length ? page[i % _page] : null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.mistTop,
    appBar: _bar('N${widget.level} words'),
    body: ListView.builder(
      padding: _padding(context),
      itemCount: _count + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('$_count words', style: const TextStyle(color: AppColors.muted)),
          );
        }
        final b = _at(i - 1);
        if (b == null) return const SizedBox.shrink();
        return WordRow(
          headword: b.headword,
          kana: b.kana,
          gloss: b.gloss,
          onTap: () => openWord(
            context,
            db: widget.db,
            wordId: b.id,
            forgotten: widget.forgotten,
            collection: widget.collection,
            kanjiLevels: widget.kanjiLevels,
          ),
        );
      },
    ),
  );
}

/// The Learning Path goals as topics.
class TopicListScreen extends StatelessWidget {
  const TopicListScreen({
    super.key,
    required this.db,
    required this.goals,
    required this.words,
    required this.forgotten,
    required this.collection,
    this.kanjiLevels = const {},
  });
  final DictionaryDb db;
  final List<PathGoal> goals;

  /// vocab.json, to turn a goal's word ids into words.
  final List<VocabWord> words;
  final ForgottenWords forgotten;
  final Collection collection;
  final Map<String, int> kanjiLevels;

  /// A goal's words as in its lesson; one the data lacks is left out rather than failing the page.
  List<VocabWord> _wordsOf(PathGoal g) => [
    for (final id in g.words)
      if (id.split('|') case [final word, ...final rest])
        ?words
            .where((x) => x.level == g.level && x.word == word && (rest.isEmpty || x.reading == rest.first))
            .firstOrNull,
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.mistTop,
    appBar: _bar('Topics'),
    body: ListView(
      padding: _padding(context),
      children: [
        for (final g in goals)
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 6),
            title: Text(
              g.title,
              style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.ink),
            ),
            subtitle: Text('N${g.level} · ${g.words.length} words', style: const TextStyle(color: AppColors.muted)),
            trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.plumSoft),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => TopicWordsScreen(
                  db: db,
                  title: g.title,
                  words: _wordsOf(g),
                  forgotten: forgotten,
                  collection: collection,
                  kanjiLevels: kanjiLevels,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// One topic's words; a word the dictionary has opens its page.
class TopicWordsScreen extends StatelessWidget {
  const TopicWordsScreen({
    super.key,
    required this.db,
    required this.title,
    required this.words,
    required this.forgotten,
    required this.collection,
    this.kanjiLevels = const {},
  });
  final DictionaryDb db;
  final String title;
  final List<VocabWord> words;
  final ForgottenWords forgotten;
  final Collection collection;
  final Map<String, int> kanjiLevels;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.mistTop,
    appBar: _bar(title),
    body: ListView(
      padding: _padding(context),
      children: [
        for (final w in words)
          WordRow(
            headword: w.word,
            kana: w.reading,
            gloss: w.meaning,
            onTap: switch (db.idOf(w.word, w.reading)) {
              final id? => () => openWord(
                context,
                db: db,
                wordId: id,
                forgotten: forgotten,
                collection: collection,
                kanjiLevels: kanjiLevels,
              ),
              null => null,
            },
          ),
      ],
    ),
  );
}
