import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/pressable.dart';
import '../dictionary/browse_screens.dart';
import '../dictionary/collection.dart';
import '../dictionary/collection_screen.dart';
import '../dictionary/dictionary_db.dart';
import '../dictionary/open_dictionary.dart';
import '../dictionary/search_history.dart';
import '../dictionary/search_screen.dart';
import '../dictionary/word_detail_screen.dart';
import '../kanji/kanji_writing.dart';
import '../learn/goal_check.dart';
import '../profile/daily_stats.dart';
import '../learn/goal_screen.dart' show LevelData, doneIn;
import '../learn/learn_screen.dart' show loadLevelData;
import '../listening/listening_data.dart';
import '../listening/listening_lesson_screen.dart';
import '../speaking/speaking_lesson_screen.dart';
import '../vocab/vocab_progress.dart';
import 'forgotten_words.dart';
import 'review_data.dart';

/// Review tab: practise the forgotten words list, or any finished material, whenever the user likes.
class ReviewScreen extends StatefulWidget {
  const ReviewScreen({
    super.key,
    required this.forgotten,
    required this.pathProgress,
    required this.vocabProgress,
    required this.grammarProgress,
    required this.collection,
    this.stats,
    this.history,
    this.written,
    this.loadData = loadLevelData,
    this.loadDictionary = openDictionary,
    this.random,
  });
  final ForgottenWords forgotten;
  final Collection collection;

  /// Gets each finished practice, for XP and the streak.
  final DailyStats? stats;
  final SearchHistory? history;
  final Future<DictionaryDb> Function() loadDictionary;
  final VocabProgress pathProgress, vocabProgress, grammarProgress;
  final WrittenKanji? written;
  final Future<LevelData> Function() loadData;
  final math.Random? random;

  @override
  State<ReviewScreen> createState() => _ReviewScreenState();
}

class _ReviewScreenState extends State<ReviewScreen> {
  LevelData? _data;
  Learned? _learned;
  Map<String, ForgottenCard> _cards = {};
  Object? _error;
  int _saved = 0;
  DictionaryDb? _db;
  Object? _dbError;
  late final _history = widget.history ?? SearchHistory();
  late final _written = widget.written ?? WrittenKanji();
  late final _random = widget.random ?? math.Random();

  @override
  void initState() {
    super.initState();
    _load(sync: true);
    widget.loadDictionary().then(
      (db) => mounted ? setState(() => _db = db) : null,
      onError: (Object e) => mounted ? setState(() => _dbError = e) : null,
    );
  }

  Future<void> _load({bool sync = false}) async {
    try {
      final data = _data ??= await widget.loadData();
      final (cards, path, vocab, grammar, written, saved) = await (
        sync ? widget.forgotten.sync() : widget.forgotten.load(),
        widget.pathProgress.load(),
        widget.vocabProgress.load(),
        widget.grammarProgress.load(),
        _written.load(),
        // Only the Collection count depends on it, so a storage failure there leaves the count at 0.
        (sync ? widget.collection.sync() : widget.collection.load()).then(
          (w) => w.values.where((w) => w.saved).length,
          onError: (_) => 0,
        ),
      ).wait;
      final learned = learnedItems(
        data,
        pathDone: doneIn(path),
        vocabDone: doneIn(vocab),
        grammarDone: doneIn(grammar),
        written: written,
      );
      if (mounted) {
        setState(() {
          _cards = cards;
          _learned = learned;
          _saved = saved;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  Future<void> _practise(List<CheckQuestion> questions) async {
    final score = await Navigator.of(context).push<double>(
      MaterialPageRoute(
        builder: (_) => GoalCheckScreen(
          color: AppColors.rose,
          questions: questions,
          forgotten: widget.forgotten,
          review: true,
          passTitle: 'Practice done',
        ),
      ),
    );
    if (score != null) {
      await widget.stats?.review(answered: questions.length, correct: (score * questions.length).round());
    }
    await _load();
  }

  /// A listening or speaking lesson of learned sentences; its score counts like a quiz's.
  Future<void> _practiseSentences(Widget Function(ListeningLesson lesson) screen) async {
    final lesson = sentencePractice(_learned!.sentences, _random);
    final score = await Navigator.of(context).push<double>(MaterialPageRoute(builder: (_) => screen(lesson)));
    if (score != null) {
      final n = lesson.sentences.length;
      await widget.stats?.review(answered: n, correct: (score * n).round());
    }
    await _load();
  }

  Future<void> _seeList() async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => _ForgottenListPage(forgotten: widget.forgotten)));
    await _load();
  }

  /// Pushes a dictionary page, then refreshes the counts it may have changed.
  Future<void> _push(Widget page) async {
    await Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));
    await _load();
  }

  List<Widget> _dictionary(DictionaryDb db, LevelData data) {
    final kanjiLevels = {for (final k in data.kanji) k.kanji: k.level};
    final now = DateTime.now();
    final today = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final word = db.wordOfTheDay(today);
    void open(int id) => _push(
      WordDetailScreen(
        db: db,
        wordId: id,
        forgotten: widget.forgotten,
        collection: widget.collection,
        kanjiLevels: kanjiLevels,
      ),
    );
    return [
      if (word != null) ...[
        const SizedBox(height: 26),
        const _Heading('Word of the Day'),
        _Panel(
          onTap: () => open(word.id),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      word.headword,
                      locale: const Locale('ja'),
                      style: GoogleFonts.notoSerifJp(fontSize: 30, fontWeight: FontWeight.w600, color: AppColors.ink),
                    ),
                    Text(
                      [if (word.kana != word.headword) word.kana, word.gloss].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, color: AppColors.plumMid),
                    ),
                  ],
                ),
              ),
              Icon(CupertinoIcons.chevron_right, size: 16, color: AppColors.plumSoft),
            ],
          ),
        ),
      ],
      const SizedBox(height: 12),
      _Panel(
        onTap: () => _push(
          CollectionScreen(
            db: db,
            collection: widget.collection,
            forgotten: widget.forgotten,
            kanjiLevels: kanjiLevels,
          ),
        ),
        child: Row(
          children: [
            Icon(CupertinoIcons.star_fill, color: AppColors.plum, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Collection',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.ink),
              ),
            ),
            Text(_saved == 1 ? '1 word' : '$_saved words', style: TextStyle(color: AppColors.muted)),
            const SizedBox(width: 6),
            Icon(CupertinoIcons.chevron_right, size: 16, color: AppColors.plumSoft),
          ],
        ),
      ),
      const SizedBox(height: 26),
      const _Heading('Browse by level'),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final level in const [5, 4, 3, 2, 1])
            ActionChip(
              label: Text('N$level'),
              labelStyle: TextStyle(fontWeight: FontWeight.w700, color: AppColors.roseDeep),
              backgroundColor: Colors.white.withValues(alpha: 0.85),
              side: BorderSide.none,
              shape: const StadiumBorder(),
              onPressed: () => _push(
                LevelWordsScreen(
                  db: db,
                  level: level,
                  forgotten: widget.forgotten,
                  collection: widget.collection,
                  kanjiLevels: kanjiLevels,
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 12),
      _Panel(
        onTap: () => _push(
          TopicListScreen(
            db: db,
            goals: data.goals,
            words: data.words,
            forgotten: widget.forgotten,
            collection: widget.collection,
            kanjiLevels: kanjiLevels,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Browse by topic',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: AppColors.ink),
                  ),
                  Text(
                    data.goals.take(3).map((g) => g.title).join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: AppColors.muted),
                  ),
                ],
              ),
            ),
            Icon(CupertinoIcons.chevron_right, size: 16, color: AppColors.plumSoft),
          ],
        ),
      ),
    ];
  }

  Widget _searchBox(LevelData data) {
    final db = _db;
    final label = db != null
        ? 'Search words…'
        : _dbError is UnsupportedError
        ? 'Dictionary search is in the mobile app.'
        : _dbError != null
        ? "Couldn't open the dictionary."
        : 'Preparing dictionary…';
    return _Panel(
      onTap: db == null
          ? null
          : () => _push(
              SearchScreen(
                db: db,
                history: _history,
                forgotten: widget.forgotten,
                collection: widget.collection,
                kanjiLevels: {for (final k in data.kanji) k.kanji: k.level},
              ),
            ),
      child: Row(
        children: [
          Icon(CupertinoIcons.search, color: AppColors.plumSoft, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 16, color: AppColors.muted)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final learned = _learned;
    final title = Padding(
      padding: EdgeInsets.only(bottom: 18),
      child: Text(
        'Review',
        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: AppColors.ink),
      ),
    );
    final padding = EdgeInsets.fromLTRB(22, 14, 22, 32 + MediaQuery.paddingOf(context).bottom);
    if (data == null || learned == null) {
      return ListView(
        padding: padding,
        children: [
          title,
          if (_error != null)
            Text("Couldn't load your review.", style: TextStyle(color: AppColors.muted))
          else
            Center(child: CircularProgressIndicator(color: AppColors.plum)),
        ],
      );
    }
    final count = _cards.values.where((c) => c.onList).length;
    // Every word on the list, so a long list doesn't wait on the shuffle to bring a word round.
    final quiz = wordPractice(forgottenWords(_cards, data), data, _random, n: null);
    return ListView(
      padding: padding,
      children: [
        title,
        _searchBox(data),
        const SizedBox(height: 16),
        _ForgottenCard(count: count, onPractice: quiz.isEmpty ? null : () => _practise(quiz), onSeeList: _seeList),
        const SizedBox(height: 26),
        Text(
          'Free practice',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink),
        ),
        const SizedBox(height: 12),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SkillTile(
                glyph: '語',
                name: 'Vocabulary',
                count: learned.words.length,
                unit: 'words',
                color: AppColors.rose,
                onTap: () => _practise(wordPractice(learned.words, data, _random)),
              ),
              const SizedBox(width: 10),
              _SkillTile(
                glyph: '字',
                name: 'Kanji',
                count: learned.kanji.length,
                unit: 'kanji',
                color: const Color(0xFF7E62A6),
                onTap: () => _practise(kanjiPractice(learned.kanji, data, _random)),
              ),
              const SizedBox(width: 10),
              _SkillTile(
                glyph: '文',
                name: 'Grammar',
                count: learned.points.length,
                unit: 'patterns',
                color: const Color(0xFF3F9A62),
                onTap: () => _practise(grammarPractice(learned.points, data, _random)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _SkillTile(
                glyph: '聞',
                name: 'Listening',
                count: learned.sentences.length,
                unit: 'sentences',
                color: const Color(0xFF4F84C4),
                onTap: () => _practiseSentences(
                  (lesson) => ListeningLessonScreen(
                    lesson: lesson,
                    levelSentences: [for (final g in data.goals) ...g.sentences],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _SkillTile(
                glyph: '話',
                name: 'Speaking',
                count: learned.sentences.length,
                unit: 'sentences',
                color: const Color(0xFFD9692F),
                onTap: () => _practiseSentences((lesson) => SpeakingLessonScreen(lesson: lesson)),
              ),
            ],
          ),
        ),
        if (_db case final db?) ..._dictionary(db, data),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(
      text,
      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.ink),
    ),
  );
}

/// A white rounded row on the mist background.
class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.85),
        borderRadius: const BorderRadius.all(Radius.circular(18)),
        boxShadow: [
          BoxShadow(color: AppColors.petalStroke.withValues(alpha: 0.08), offset: Offset(0, 4), blurRadius: 12),
        ],
      ),
      child: child,
    ),
  );
}

class _ForgottenCard extends StatelessWidget {
  const _ForgottenCard({required this.count, required this.onPractice, required this.onSeeList});
  final int count;
  final VoidCallback? onPractice;
  final VoidCallback onSeeList;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 12, 12),
      decoration: BoxDecoration(
        color: AppColors.rose,
        borderRadius: BorderRadius.all(Radius.circular(22)),
        boxShadow: [BoxShadow(color: Color.lerp(AppColors.rose, Colors.black, 0.2)!, offset: const Offset(0, 6))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(CupertinoIcons.bookmark_fill, color: Colors.white, size: 22),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Forgotten words',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: Colors.white),
                ),
              ),
              Text(
                '$count',
                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: Colors.white),
              ),
              const SizedBox(width: 6),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            count == 0
                ? 'Mark a word with 🔖 in a lesson, or miss it in a quiz, and it shows up here.'
                : 'Right twice, on two different days, and a word leaves the list.',
            style: const TextStyle(fontSize: 14, color: Colors.white),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Pressable(
                child: FilledButton(
                  onPressed: onPractice == null ? null : withHaptic(onPractice!),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.rose,
                    disabledBackgroundColor: Colors.white38,
                    disabledForegroundColor: Colors.white70,
                    minimumSize: const Size(0, 44),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                  child: const Text('Practice'),
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: onSeeList,
                style: TextButton.styleFrom(foregroundColor: Colors.white, minimumSize: const Size(0, 44)),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('See list', style: TextStyle(fontWeight: FontWeight.w700)),
                    SizedBox(width: 4),
                    Icon(CupertinoIcons.chevron_right, size: 14),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SkillTile extends StatelessWidget {
  const _SkillTile({
    required this.glyph,
    required this.name,
    required this.count,
    required this.unit,
    required this.color,
    required this.onTap,
  });
  final String glyph, name, unit;
  final int count;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final open = count > 0;
    final detail = open ? '$count $unit' : 'Nothing learned yet';
    return Expanded(
      child: Pressable(
        onTap: open ? onTap : null,
        semanticLabel: '$name, $detail',
        child: Opacity(
          opacity: open ? 1 : 0.55,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.85),
              borderRadius: const BorderRadius.all(Radius.circular(18)),
              boxShadow: [
                BoxShadow(color: AppColors.petalStroke.withValues(alpha: 0.08), offset: Offset(0, 4), blurRadius: 12),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  glyph,
                  locale: const Locale('ja'),
                  style: GoogleFonts.notoSerifJp(fontSize: 26, color: color),
                ),
                const SizedBox(height: 6),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.ink),
                ),
                const SizedBox(height: 2),
                Text(detail, style: TextStyle(fontSize: 12.5, color: AppColors.muted)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Every word on the forgotten list, each with Remove.
class _ForgottenListPage extends StatefulWidget {
  const _ForgottenListPage({required this.forgotten});
  final ForgottenWords forgotten;

  @override
  State<_ForgottenListPage> createState() => _ForgottenListPageState();
}

class _ForgottenListPageState extends State<_ForgottenListPage> {
  List<ForgottenCard>? _cards;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final cards = await widget.forgotten.load();
    final on = cards.values.where((c) => c.onList).toList()..sort((a, b) => b.updated.compareTo(a.updated));
    if (mounted) setState(() => _cards = on);
  }

  Future<void> _remove(ForgottenCard c) async {
    await widget.forgotten.unmark(c.key);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final cards = _cards;
    return Scaffold(
      backgroundColor: AppColors.mistTop,
      appBar: AppBar(
        backgroundColor: AppColors.mistTop,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AppColors.ink,
        title: const Text('Forgotten words'),
      ),
      body: cards == null
          ? Center(child: CircularProgressIndicator(color: AppColors.plum))
          : cards.isEmpty
          ? Center(
              child: Text('No forgotten words', style: TextStyle(fontSize: 16, color: AppColors.muted)),
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(22, 8, 22, 24 + MediaQuery.paddingOf(context).bottom),
              children: [
                for (final c in cards)
                  if (c.key.split('|') case [final word, final reading])
                    Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.85),
                        borderRadius: const BorderRadius.all(Radius.circular(16)),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  word,
                                  locale: const Locale('ja'),
                                  style: GoogleFonts.notoSerifJp(fontSize: 20, color: AppColors.ink),
                                ),
                                Text(
                                  [if (reading != word) reading, c.meaning].where((s) => s.isNotEmpty).join(' · '),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 14, color: AppColors.muted),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => _remove(c),
                            style: TextButton.styleFrom(foregroundColor: AppColors.rose),
                            child: const Text('Remove'),
                          ),
                        ],
                      ),
                    ),
              ],
            ),
    );
  }
}
