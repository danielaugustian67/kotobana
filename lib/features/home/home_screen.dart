import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../profile/daily_stats.dart';
import '../profile/profile_screen.dart';
import '../profile/reminders.dart';
import '../profile/streak.dart';
import '../../core/study_day.dart';
import '../dictionary/collection.dart';
import '../dictionary/search_history.dart';
import '../../core/api/auth_api.dart';
import '../../core/audio/background_music.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/pressable.dart';
import '../grammar/grammar_data.dart';
import '../grammar/grammar_screen.dart';
import '../listening/listening_data.dart';
import '../listening/listening_screen.dart';
import '../notes/notes.dart';
import '../notes/notes_view.dart';
import '../reading/reading_data.dart';
import '../reading/reading_screen.dart';
import '../kanji/kanji_screen.dart';
import '../kanji/kanji_writing.dart';
import '../learn/goal_screen.dart' show LevelData, doneIn;
import '../learn/kanji_path.dart' show KanjiEntry;
import '../learn/learn_screen.dart';
import '../learn/path_goals.dart';
import '../learn/step_runner.dart';
import '../review/forgotten_words.dart';
import '../review/review_screen.dart';
import '../vocab/vocab_data.dart';
import '../vocab/vocab_progress.dart';
import '../vocab/vocabulary_screen.dart';

/// Home page, built from the sakura Home mockup (390pt wide) with the app's bottom tabs.
// shortcut: lesson data and progress (except Vocabulary) are hard-coded from the mockup; wire them as each skill gets content.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.name,
    this.onLogout,
    this.api,
    this.music,
    this.userId,
    this.loadPathData = loadLevelData,
  });

  /// The Learning Path's data, for the Continue card and the Learn tab.
  final Future<LevelData> Function() loadPathData;

  final String name;
  final VoidCallback? onLogout;

  /// Signed-in session for syncing progress; null for guests.
  final AuthApi? api;

  /// Keeps each account's progress apart on a shared device; null for guests.
  final String? userId;

  /// Menu music; plays while this screen is on top and the app is in front. Null: no music, no mute button.
  final BackgroundMusic? music;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with RouteAware {
  var _tab = 0;
  late final _vocabProgress = VocabProgress(api: widget.api, userId: widget.userId, stats: _daily);
  var _vocabDone = 0;
  final _writtenKanji = WrittenKanji();
  var _kanjiDone = 0;
  late final _grammarProgress = VocabProgress(kind: 'grammar', api: widget.api, userId: widget.userId, stats: _daily);
  var _grammarDone = 0;
  late final _listeningProgress = VocabProgress(
    kind: 'listening',
    api: widget.api,
    userId: widget.userId,
    stats: _daily,
  );
  var _listeningDone = 0;
  late final _readingProgress = VocabProgress(kind: 'reading', api: widget.api, userId: widget.userId, stats: _daily);
  var _readingDone = 0;
  late final _speakingProgress = VocabProgress(kind: 'speaking', api: widget.api, userId: widget.userId, stats: _daily);

  /// The forgotten words list, shared by every lesson and the Review tab.
  late final _forgotten = ForgottenWords(api: widget.api, userId: widget.userId);
  late final _daily = DailyStats(api: widget.api, userId: widget.userId);
  final _reminders = Reminders();
  late final _collection = Collection(api: widget.api, userId: widget.userId);
  late final _history = SearchHistory(userId: widget.userId);
  late final _notes = Notes(api: widget.api, userId: widget.userId);
  var _speakingDone = 0;

  /// The Learning Path, for the Continue card. Same storage as the Learn tab's.
  late final _pathProgress = VocabProgress(kind: 'path', stats: _daily);
  LevelData? _pathData;
  var _pathDone = <String>{};
  ({PathGoal goal, List<GoalStep> steps, int number})? _next;
  var _pathLoaded = false;

  /// Path steps finished since Monday, for "This week's lessons".
  var _weekDone = 0;
  var _covered = false; // a lesson or other page is on top
  late final AppLifecycleListener _lifecycle;

  /// The streak and today's XP against the daily goal, for the hero.
  ({int streak, int xp, int goal})? _today;
  late final StreamSubscription<XpGain> _gainSub;

  @override
  void initState() {
    super.initState();
    Notes.current = _notes;
    _notes.sync().ignore();
    _loadCounts();
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _syncMusic();
        // Re-planned on leaving the app, so a day just studied gets no reminder.
        if (state == AppLifecycleState.paused) _reminders.refresh(_daily);
      },
    );
    _gainSub = _daily.gains.listen(_celebrate);
    _daily.sync().then((_) {
      _loadToday();
      _reminders.refresh(_daily);
    }, onError: (_) {});
  }

  Future<void> _loadToday() async {
    try {
      final (days, goal) = await (_daily.load(), DailyGoal.load()).wait;
      final date = todayStudyDate();
      final active = {
        for (final MapEntry(:key, :value) in days.entries)
          if (value.active) key,
      };
      final streak = Streak.compute(active, const {}, date).current;
      if (mounted) setState(() => _today = (streak: streak, xp: days[date]?.xp ?? 0, goal: goal.xp));
    } catch (_) {
      // The hero leaves the line out; Profile reports its own errors.
    }
  }

  /// A toast for XP just earned, or a celebration for a level reached.
  void _celebrate(XpGain g) {
    final goal = _today?.goal ?? DailyGoal.regular.xp;
    _loadToday();
    if (!mounted) return;
    if (g.levelUp) {
      showLevelUp(context, g);
      return;
    }
    final parts = [
      if (g.xp > 0) '+${g.xp} XP',
      if (g.streak case final n?) '$n-day streak',
      if (g.today >= goal && g.today - g.xp < goal) 'Daily goal reached!',
    ];
    if (parts.isEmpty) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(parts.join(' · ')),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _openSettings() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 16),
        child: StudySettings(stats: _daily, reminders: _reminders, onGoal: (_) => _loadToday()),
      ),
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) routeObserver.subscribe(this, route);
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    _lifecycle.dispose();
    _gainSub.cancel();
    widget.music?.setWanted(false);
    if (Notes.current == _notes) Notes.current = null;
    super.dispose();
  }

  @override
  void didPush() => _syncMusic();

  @override
  void didPushNext() {
    _covered = true;
    _syncMusic();
  }

  @override
  void didPopNext() {
    _covered = false;
    _syncMusic();
  }

  void _syncMusic() =>
      widget.music?.setWanted(!_covered && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);

  /// N5 words learned, for the Vocabulary row.
  Future<void> _loadVocab() async {
    try {
      final (words, results) = await (VocabWord.load(), _vocabProgress.load()).wait;
      final done = learnedWords(buildVocabLessons(words), results, level: 5);
      if (mounted) setState(() => _vocabDone = done);
    } catch (_) {
      // Row keeps showing 0; the Vocabulary page reports load errors itself.
    }
  }

  void _loadCounts() {
    _loadToday();
    _loadVocab();
    _loadKanji();
    _loadGrammar();
    _loadListening();
    _loadReading();
    _loadSpeaking();
    _loadPath();
  }

  Future<void> _loadPath() async {
    try {
      final data = _pathData ??= await widget.loadPathData();
      final results = await _pathProgress.load();
      final done = doneIn(results);
      final next = currentGoal(data, done);
      if (mounted) {
        setState(() {
          _pathDone = done;
          _next = next;
          _pathLoaded = true;
          _weekDone = doneThisWeek(results, DateTime.now());
        });
      }
    } catch (_) {
      // Leaves the card pointing at the Learn tab, which shows its own load error.
    }
  }

  /// Runs the current goal's next step, as the path's START does; with nothing left (or not loaded) opens Learn.
  Future<void> _continue() async {
    final next = _next;
    final step = next == null ? null : nextStep(next.steps, _pathDone);
    final data = _pathData;
    if (next == null || step == null || data == null) return setState(() => _tab = 1);
    await runStep(
      context,
      goal: next.goal,
      steps: next.steps,
      step: step,
      data: data,
      progress: _pathProgress,
      forgotten: _forgotten,
    );
    if (mounted) _loadCounts(); // path lessons count on the skill rows too
  }

  /// N5 kanji written correctly, for the Kanji row.
  Future<void> _loadKanji() async {
    try {
      final (kanji, written) = await (KanjiEntry.load(), _writtenKanji.load()).wait;
      final done = kanji.where((k) => k.level == 5 && written.contains(k.kanji)).length;
      if (mounted) setState(() => _kanjiDone = done);
    } catch (_) {
      // Row keeps showing 0; the Kanji page reports load errors itself.
    }
  }

  /// N5 patterns learned, for the Grammar row.
  Future<void> _loadGrammar() async {
    try {
      final (points, results) = await (GrammarPoint.loadAll(), _grammarProgress.load()).wait;
      final done = learnedPatterns(buildGrammarLessons(points), results, level: 5);
      if (mounted) setState(() => _grammarDone = done);
    } catch (_) {
      // Row keeps showing 0; the Grammar page reports load errors itself.
    }
  }

  /// N5 sentences understood, for the Listening row.
  Future<void> _loadListening() async {
    try {
      final (points, results) = await (GrammarPoint.loadAll(), _listeningProgress.load()).wait;
      final done = heardSentences(buildListeningLessons(points), results, level: 5);
      if (mounted) setState(() => _listeningDone = done);
    } catch (_) {
      // Row keeps showing 0; the Listening page reports load errors itself.
    }
  }

  Future<void> _openListening() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => ListeningScreen(progress: _listeningProgress)));
    await _loadListening();
  }

  /// N5 sentences said, for the Speaking row.
  Future<void> _loadSpeaking() async {
    try {
      final (points, results) = await (GrammarPoint.loadAll(), _speakingProgress.load()).wait;
      final done = heardSentences(buildListeningLessons(points, kind: 'speaking'), results, level: 5);
      if (mounted) setState(() => _speakingDone = done);
    } catch (_) {
      // Row keeps showing 0; the Speaking page reports load errors itself.
    }
  }

  Future<void> _openSpeaking() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => ListeningScreen(progress: _speakingProgress, speaking: true)));
    await _loadSpeaking();
  }

  /// N5 texts read, for the Reading row.
  Future<void> _loadReading() async {
    try {
      final (passages, results) = await (ReadingPassage.loadAll(), _readingProgress.load()).wait;
      final done = readPassages(buildReadingLessons(passages), results, level: 5);
      if (mounted) setState(() => _readingDone = done);
    } catch (_) {
      // Row keeps showing 0; the Reading page reports load errors itself.
    }
  }

  Future<void> _openReading() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => ReadingScreen(progress: _readingProgress)));
    await _loadReading();
  }

  Future<void> _openGrammar() async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => GrammarScreen(progress: _grammarProgress)));
    await _loadGrammar();
  }

  Future<void> _openKanji() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => KanjiScreen(written: _writtenKanji, stats: _daily),
      ),
    );
    await _loadKanji();
  }

  Future<void> _openVocabulary() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => VocabularyScreen(progress: _vocabProgress, forgotten: _forgotten),
      ),
    );
    await _loadVocab();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBody: true, // content scrolls under the floating tab bar
      backgroundColor: _Home.page,
      body: Stack(
        children: [
          // Seigaiha waves, faint, bottom-right (the top-left ones are in the hero).
          Positioned(
            right: -10,
            bottom: 128,
            child: _Seigaiha(size: Size(70, 70), fadeFrom: Alignment.bottomRight, fill: _Home.page),
          ),
          SafeArea(
            top: _tab != 0, // Home's hero runs under the status bar
            bottom: false,
            child: switch (_tab) {
              0 => _HomeTab(
                name: widget.name,
                vocabDone: _vocabDone,
                onVocabulary: _openVocabulary,
                kanjiDone: _kanjiDone,
                onKanji: _openKanji,
                grammarDone: _grammarDone,
                onGrammar: _openGrammar,
                listeningDone: _listeningDone,
                onListening: _openListening,
                readingDone: _readingDone,
                onReading: _openReading,
                speakingDone: _speakingDone,
                onSpeaking: _openSpeaking,
                music: widget.music,
                continueCard: switch ((_next, _pathLoaded)) {
                  ((:final goal, :final steps, :final number)?, _) => (
                    label: 'N${goal.level} · Goal $number',
                    title: goal.title,
                    detail:
                        'Next: ${nextStep(steps, _pathDone)?.title} · '
                        '${steps.where((s) => _pathDone.contains(s.id)).length}/${steps.length}',
                  ),
                  (null, true) => (
                    label: 'Learning Path',
                    title: 'Every goal reached',
                    detail: 'Review any goal on the path',
                  ),
                  _ => (label: 'Learning Path', title: 'Your next lesson', detail: 'Open the path'),
                },
                onContinue: _continue,
                onSeeAll: () => setState(() => _tab = 1),
                weekDone: _weekDone,
                today: _today,
                onToday: () => setState(() => _tab = 4),
                onBell: _openSettings,
              ),
              1 => LearnScreen(loadData: widget.loadPathData, progress: _pathProgress, forgotten: _forgotten),
              2 => ReviewScreen(
                forgotten: _forgotten,
                collection: _collection,
                history: _history,
                stats: _daily,
                pathProgress: _pathProgress,
                vocabProgress: _vocabProgress,
                grammarProgress: _grammarProgress,
                written: _writtenKanji,
                loadData: widget.loadPathData,
              ),
              3 => NotesList(
                notes: _notes,
                padding: EdgeInsets.fromLTRB(22, 14, 22, 32 + MediaQuery.paddingOf(context).bottom),
              ),
              _ => ProfileScreen(name: widget.name, stats: _daily, onLogout: widget.onLogout),
            },
          ),
        ],
      ),
      bottomNavigationBar: _BottomNav(
        index: _tab,
        onSelect: (i) {
          if (i == 0 && _tab != 0) _loadCounts(); // lessons done on the Learn path count here too
          setState(() => _tab = i);
        },
      ),
    );
  }
}

/// Lessons a week the Home hero aims for.
// shortcut: a fixed goal, until the user can set their own.
const _weeklyGoal = 5;

/// Steps finished since this week's Monday, 00:00 local time.
int doneThisWeek(Map<String, LessonResult> results, DateTime now) {
  final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
  return results.values.where((r) => r.status == 'done' && !(r.completedAt?.isBefore(monday) ?? true)).length;
}

/// Colours and type sampled from the Home mockup (Sakura), with a Matcha and a Momiji counterpart for each.
abstract final class _Home {
  static Color _pick(int sakura, int matcha, int momiji) => Color(switch (AppTheme.current.value) {
    AppTheme.sakura => sakura,
    AppTheme.matcha => matcha,
    AppTheme.momiji => momiji,
  });

  static Color get page => _pick(0xFFF8ECEE, 0xFFEEF3E8, 0xFFFAEDE4);
  static Color get hero => _pick(0xFFFBF2F0, 0xFFF4F8EF, 0xFFFCF3EC);
  static Color get card => _pick(0xFFFCF5F3, 0xFFF8FBF4, 0xFFFDF7F2);
  static Color get ink => _pick(0xFF2A1D38, 0xFF1F2E1C, 0xFF3A2218);
  static Color get body => _pick(0xFF3A2E4A, 0xFF2F4A2C, 0xFF4A2E22);
  static Color get muted => _pick(0xFF85778C, 0xFF6F8268, 0xFF8E7366);
  static Color get icon => _pick(0xFF6E5E7A, 0xFF5A6E54, 0xFF7A5E50);
  static Color get purple => _pick(0xFF9368AB, 0xFF5E9A48, 0xFFD2683A);
  static Color get purpleText => _pick(0xFF7E5C9F, 0xFF4A7A3C, 0xFFB0502A);
  static Color get track => _pick(0xFFEADDE6, 0xFFDCE8D2, 0xFFF0DCCC);
  static Color get badge => _pick(0xFFFBDFE4, 0xFFE3F0D6, 0xFFFBE0D0);
  static Color get badgeText => _pick(0xFFD66385, 0xFF4A8A36, 0xFFC8502E);
  static Color get border => _pick(0xFFFFFAF8, 0xFFFAFDF7, 0xFFFFFBF7);
  static Color get chevron => _pick(0xFF8E7995, 0xFF7A8E73, 0xFF9A7C6E);
  static Color get progressBg => _pick(0xFFF0E3E7, 0xFFE3EDDB, 0xFFF3E3D6);
  static Color get wave => _pick(0xFFEAD5D9, 0xFFD6E3CC, 0xFFF0D8C8); // seigaiha lines
  static Color get petal => _pick(0xFFF4A7BC, 0xFFA8CF8E, 0xFFF2A06A);
  static Color get petalCore => _pick(0xFFE0708F, 0xFF6FA855, 0xFFD9622E);
  static Color get loosePetal => _pick(0xE6F3AFC2, 0xE6B5D69E, 0xE6F4AE80);
  static Color get shadowTint => _pick(0xFF8A5A78, 0xFF4E6A44, 0xFF8A5A3A);
  static List<BoxShadow> get shadow => [
    BoxShadow(color: shadowTint.withValues(alpha: 0.06), offset: const Offset(0, 4), blurRadius: 14),
  ];

  /// Lora, falling back to Noto Serif JP for Japanese.
  static TextStyle serif(double size, {FontWeight weight = FontWeight.w400, Color? color, double? height}) =>
      GoogleFonts.lora(
        fontSize: size,
        fontWeight: weight,
        color: color ?? ink,
        height: height,
      ).copyWith(fontFamilyFallback: [GoogleFonts.notoSerifJp().fontFamily!]);
}

class _HomeTab extends StatelessWidget {
  const _HomeTab({
    required this.name,
    required this.vocabDone,
    required this.onVocabulary,
    required this.kanjiDone,
    required this.onKanji,
    required this.grammarDone,
    required this.onGrammar,
    required this.listeningDone,
    required this.onListening,
    required this.readingDone,
    required this.onReading,
    required this.speakingDone,
    required this.onSpeaking,
    required this.continueCard,
    required this.onContinue,
    required this.onSeeAll,
    required this.weekDone,
    required this.today,
    required this.onToday,
    required this.onBell,
    this.music,
  });

  final ({int streak, int xp, int goal})? today;
  final VoidCallback onToday, onBell;

  /// What the Continue card says: the Learning Path's current goal and its next step.
  final ({String label, String title, String detail}) continueCard;
  final VoidCallback onContinue, onSeeAll;

  /// Learning Path steps finished this week.
  final int weekDone;
  final String name;
  final BackgroundMusic? music;
  final int vocabDone;
  final VoidCallback onVocabulary;
  final int kanjiDone;
  final VoidCallback onKanji;
  final int grammarDone;
  final VoidCallback onGrammar;
  final int listeningDone;
  final VoidCallback onListening;
  final int readingDone;
  final VoidCallback onReading;
  final int speakingDone;
  final VoidCallback onSpeaking;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      // extendBody puts the tab bar's height into the bottom padding.
      padding: EdgeInsets.only(bottom: 20 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Hero(
            name: name,
            done: weekDone,
            total: _weeklyGoal,
            today: today,
            onToday: onToday,
            onNotifications: onBell,
            onKeepGoing: onSeeAll,
            music: music,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 19),
                _SectionHeader(title: 'Continue', action: 'See all', onAction: onSeeAll, petal: const Offset(195, -6)),
                const SizedBox(height: 8),
                _ContinueCard(text: continueCard, onTap: onContinue),
                const SizedBox(height: 21.5),
                const _SectionHeader(title: 'Lesson', petal: Offset(331, 3)),
                const SizedBox(height: 8),
                for (final (i, skill) in _skills.indexed) ...[
                  if (i > 0) const SizedBox(height: 8),
                  if (skill.title == 'Vocabulary')
                    _SkillRow(skill: skill, done: vocabDone, onTap: onVocabulary)
                  else if (skill.title == 'Kanji')
                    _SkillRow(skill: skill, done: kanjiDone, onTap: onKanji)
                  else if (skill.title == 'Grammar')
                    _SkillRow(skill: skill, done: grammarDone, onTap: onGrammar)
                  else if (skill.title == 'Listening')
                    _SkillRow(skill: skill, done: listeningDone, onTap: onListening)
                  else if (skill.title == 'Reading')
                    _SkillRow(skill: skill, done: readingDone, onTap: onReading)
                  else if (skill.title == 'Speaking')
                    _SkillRow(skill: skill, done: speakingDone, onTap: onSpeaking)
                  else
                    _SkillRow(skill: skill, onTap: () => openComingSoon(context, skill.icon, skill.title)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A skill track that moves through N5 → N1 by itself; progress is for the current level.
typedef _Skill = ({
  IconData icon,
  String glyph,
  Color tint,
  Color glyphColor,
  String title,
  String body,
  String level,
  int done,
  int total,
});

// shortcut: placeholder progress (Vocabulary's done count is live); Vocabulary and Kanji totals are the N5 counts in dataset/, the rest are guesses until content exists.
const List<_Skill> _skills = [
  (
    icon: CupertinoIcons.textformat_abc,
    glyph: '語',
    tint: Color(0xFFE76B8C),
    glyphColor: Color(0xFFCB5A75),
    title: 'Vocabulary',
    body: 'Everyday words, step by step',
    level: 'N5',
    done: 0,
    total: 699,
  ),
  (
    icon: CupertinoIcons.pencil,
    glyph: '字',
    tint: Color(0xFF9169AB),
    glyphColor: Color(0xFF8A66A6),
    title: 'Kanji',
    body: 'Read and write the essential kanji',
    level: 'N5',
    done: 24,
    total: 79,
  ),
  (
    icon: CupertinoIcons.book,
    glyph: '文',
    tint: Color(0xFF729B7E),
    glyphColor: Color(0xFF5F8C6B),
    title: 'Grammar',
    body: 'Learn “〜てもいいです” (may I...?)',
    level: 'N5',
    done: 0,
    total: 82, // patterns in assets/data/grammar_n5.json
  ),
  // Listening, Reading and Speaking are below the mockup's fold; colours follow the same recipe.
  (
    icon: CupertinoIcons.headphones,
    glyph: '聴',
    tint: Color(0xFFD4955A),
    glyphColor: Color(0xFFBF7F45),
    title: 'Listening',
    body: 'Hear everyday sentences and catch their meaning',
    level: 'N5',
    done: 0,
    total: 246, // example sentences in assets/data/grammar_n5.json
  ),
  (
    icon: CupertinoIcons.doc_text,
    glyph: '読',
    tint: Color(0xFF6F8DBA),
    glyphColor: Color(0xFF5E7BA8),
    title: 'Reading',
    body: 'Short stories, signs and messages',
    level: 'N5',
    done: 0,
    total: 20, // passages in assets/data/reading_n5.json
  ),
  (
    icon: CupertinoIcons.mic,
    glyph: '話',
    tint: Color(0xFFC56F9A),
    glyphColor: Color(0xFFB05C87),
    title: 'Speaking',
    body: 'Say everyday sentences and check your pronunciation',
    level: 'N5',
    done: 0,
    total: 246, // example sentences in assets/data/grammar_n5.json, as Listening
  ),
];

/// Pushes a "coming soon" page with a back button.
void openComingSoon(BuildContext context, IconData icon, String title) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: AppColors.mistTop,
        appBar: AppBar(
          title: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          backgroundColor: AppColors.mistTop,
          foregroundColor: AppColors.ink,
          surfaceTintColor: Colors.transparent,
        ),
        body: ComingSoon(icon: icon, title: title),
      ),
    ),
  );
}

/// Placeholder body for pages that are not built yet.
class ComingSoon extends StatelessWidget {
  const ComingSoon({super.key, required this.icon, required this.title, this.action});
  final IconData icon;
  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(shape: BoxShape.circle, color: AppColors.lilacCard),
              child: Icon(icon, size: 32, color: AppColors.petalStroke),
            ),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: AppColors.ink),
            ),
            const SizedBox(height: 6),
            Text('Coming soon', style: TextStyle(fontSize: 14, color: AppColors.muted)),
            if (action != null) ...[const SizedBox(height: 24), action],
          ],
        ),
      ),
    );
  }
}

/// Greeting, weekly progress and the Fuji illustration on one panel that runs under the status bar.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.name,
    required this.done,
    required this.total,
    required this.onNotifications,
    required this.onKeepGoing,
    required this.today,
    required this.onToday,
    this.music,
  });
  final ({int streak, int xp, int goal})? today;
  final VoidCallback onToday;
  final String name;
  final int done;
  final int total;
  final VoidCallback onNotifications;
  final VoidCallback onKeepGoing;
  final BackgroundMusic? music;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return Container(
      height: top + 248,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: _Home.hero,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
      ),
      child: Stack(
        children: [
          Positioned(
            left: -20,
            top: -24,
            child: _Seigaiha(size: Size(170, 92), fadeFrom: Alignment.topLeft, fill: _Home.hero),
          ),
          // Left and top edges fade into the panel, so full-bleed illustrations have no hard border.
          Positioned(
            right: 0,
            top: top - 17,
            width: 211,
            height: 265,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x00000000), Color(0xFF000000)],
                stops: [0, 0.15],
              ).createShader(r),
              child: ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (r) => const LinearGradient(
                  colors: [Color(0x00000000), Color(0xFF000000)],
                  stops: [0, 0.3],
                ).createShader(r),
                child: const _HeroImage(),
              ),
            ),
          ),
          if (music case final music?)
            Positioned(
              right: 48,
              top: top + 6,
              child: ValueListenableBuilder(
                valueListenable: music.muted,
                builder: (context, muted, _) => Pressable(
                  child: IconButton(
                    onPressed: withHaptic(music.toggleMute),
                    tooltip: muted ? 'Play music' : 'Mute music',
                    icon: Icon(
                      muted ? CupertinoIcons.speaker_slash : CupertinoIcons.speaker_2,
                      size: 24,
                      color: _Home.ink,
                    ),
                  ),
                ),
              ),
            ),
          Positioned(
            right: 6,
            top: top + 6,
            child: Pressable(
              child: IconButton(
                onPressed: withHaptic(onNotifications),
                tooltip: 'Daily goal and reminder',
                icon: Icon(CupertinoIcons.bell, size: 26, color: _Home.ink),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(22, top + 20, 0, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(left: 2),
                  child: Row(
                    children: [
                      Text(
                        'こんにちは！',
                        locale: const Locale('ja'),
                        style: _Home.serif(13, color: _Home.body),
                      ),
                      const SizedBox(width: 4),
                      CustomPaint(
                        size: Size(15, 15),
                        painter: _SakuraPainter(flower: true, theme: AppTheme.current.value),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                SizedBox(
                  width: 190,
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _Home.serif(24.5, weight: FontWeight.w700, height: 1.3),
                  ),
                ),
                if (today case final t?) ...[
                  const SizedBox(height: 8),
                  _TodayChip(streak: t.streak, xp: t.xp, goal: t.goal, onTap: onToday),
                  const SizedBox(height: 6),
                ] else
                  const SizedBox(height: 42),
                Row(
                  children: [
                    const _AccentBar(height: 15),
                    const SizedBox(width: 13),
                    Text('This week’s lessons', style: _Home.serif(13.5, color: _Home.body)),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 21),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: 4),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text('$done', style: _Home.serif(46, weight: FontWeight.w700, height: 1.15)),
                          const SizedBox(width: 6),
                          Text('/ $total', style: _Home.serif(20, color: _Home.muted)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Semantics(
                        label: 'Weekly lessons',
                        value: '$done of $total',
                        child: ClipRRect(
                          borderRadius: const BorderRadius.all(Radius.circular(3)),
                          child: SizedBox(
                            width: 140,
                            height: 5.5,
                            child: LinearProgressIndicator(
                              value: total == 0 ? 0 : done / total,
                              backgroundColor: _Home.track,
                              color: _Home.purple,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 7),
                      Pressable(
                        onTap: onKeepGoing,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(CupertinoIcons.calendar, size: 14, color: _Home.icon),
                              const SizedBox(width: 8),
                              Text('Keep going!', style: _Home.serif(11, color: _Home.body)),
                              const SizedBox(width: 8),
                              Icon(CupertinoIcons.chevron_right, size: 11, color: _Home.body),
                            ],
                          ),
                        ),
                      ),
                    ],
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

/// The short purple bar in front of section titles.
/// Hero illustration; cross-fades to the next one every minute.
class _HeroImage extends StatefulWidget {
  const _HeroImage();

  static List<(String, String)> get _images => AppTheme.current.value.images.heroes;

  @override
  State<_HeroImage> createState() => _HeroImageState();
}

class _HeroImageState extends State<_HeroImage> {
  var _i = 0;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => setState(() => _i = (_i + 1) % _HeroImage._images.length),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Decoded ahead so the fade never shows an empty frame.
    for (final (path, _) in _HeroImage._images) {
      precacheImage(AssetImage(path), context);
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final images = _HeroImage._images;
    final (path, label) = images[_i % images.length];
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 900),
      child: Image.asset(
        path,
        key: ValueKey(path),
        width: 211,
        height: 265,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        semanticLabel: label,
      ),
    );
  }
}

class _AccentBar extends StatelessWidget {
  const _AccentBar({required this.height});
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    width: 3,
    height: height,
    decoration: BoxDecoration(color: _Home.purple, borderRadius: BorderRadius.all(Radius.circular(2))),
  );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.action, this.onAction, this.petal});
  final String title;
  final String? action;
  final VoidCallback? onAction;

  /// Where a loose sakura petal drifts, relative to the header's top-left.
  final Offset? petal;

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    final petal = this.petal;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        if (petal != null)
          Positioned(
            left: petal.dx,
            top: petal.dy,
            child: CustomPaint(
              size: Size(18, 18),
              painter: _SakuraPainter(flower: false, theme: AppTheme.current.value),
            ),
          ),
        Row(
          children: [
            const _AccentBar(height: 16),
            const SizedBox(width: 9),
            Expanded(
              child: Text(title, style: _Home.serif(18.5, weight: FontWeight.w600)),
            ),
            if (action != null)
              Pressable(
                onTap: onAction,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 44, minHeight: 30),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(action, style: _Home.serif(11.5, color: _Home.body)),
                      const SizedBox(width: 8),
                      Icon(CupertinoIcons.chevron_right, size: 11, color: _Home.muted),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

BoxDecoration _cardDecoration(double radius) => BoxDecoration(
  color: _Home.card,
  borderRadius: BorderRadius.all(Radius.circular(radius)),
  border: Border.all(color: _Home.border, width: 1.2),
  boxShadow: _Home.shadow,
);

class _ContinueCard extends StatelessWidget {
  const _ContinueCard({required this.text, required this.onTap});
  final ({String label, String title, String detail}) text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      child: Container(
        height: 103,
        decoration: _cardDecoration(17),
        child: Stack(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.all(1),
                  child: ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(13)),
                    child: Image.asset(
                      AppTheme.current.value.images.torii.$1,
                      width: 114,
                      fit: BoxFit.cover,
                      filterQuality: FilterQuality.medium,
                      semanticLabel: AppTheme.current.value.images.torii.$2,
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(15, 16, 48, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          text.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _Home.serif(13, color: _Home.purpleText),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          text.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _Home.serif(16, weight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          text.detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _Home.serif(11, color: _Home.muted),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            Positioned(
              right: 8,
              bottom: 11,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: _Home.purple,
                  boxShadow: [
                    BoxShadow(color: _Home.purple.withValues(alpha: 0.2), offset: Offset(0, 4), blurRadius: 10),
                  ],
                ),
                child: const Icon(CupertinoIcons.arrow_right, size: 19, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SkillRow extends StatelessWidget {
  const _SkillRow({required this.skill, required this.onTap, this.done});
  final _Skill skill;
  final VoidCallback onTap;

  /// Live progress overriding the placeholder.
  final int? done;

  @override
  Widget build(BuildContext context) {
    final s = skill;
    final done = this.done ?? s.done;
    return Pressable(
      onTap: onTap,
      child: Container(
        decoration: _cardDecoration(17),
        padding: const EdgeInsets.fromLTRB(15, 9, 7, 7.5),
        child: Row(
          children: [
            // The skill's own kanji (語 word, 字 character, 文 sentence, 聴 listen, 読 read) instead of a stock icon.
            Container(
              width: 55,
              height: 51,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: s.tint.withValues(alpha: 0.14),
                borderRadius: const BorderRadius.all(Radius.circular(12)),
              ),
              child: Text(
                s.glyph,
                locale: const Locale('ja'),
                style: GoogleFonts.notoSerifJp(fontSize: 27, height: 1, color: s.glyphColor),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(s.title, style: _Home.serif(14, weight: FontWeight.w700)),
                      const SizedBox(width: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                        decoration: BoxDecoration(
                          color: _Home.badge,
                          borderRadius: BorderRadius.all(Radius.circular(8)),
                        ),
                        child: Text(s.level, style: _Home.serif(10.5, color: _Home.badgeText)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    s.body,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _Home.serif(10.5, color: _Home.muted),
                  ),
                  const SizedBox(height: 5.5),
                  Row(
                    children: [
                      Expanded(
                        child: Semantics(
                          label: '${s.title} ${s.level} progress',
                          value: '$done of ${s.total}',
                          child: ClipRRect(
                            borderRadius: const BorderRadius.all(Radius.circular(2)),
                            child: LinearProgressIndicator(
                              value: s.total == 0 ? 0 : done / s.total,
                              minHeight: 4,
                              backgroundColor: _Home.progressBg,
                              color: s.tint,
                            ),
                          ),
                        ),
                      ),
                      // Fixed width so every bar ends at the same x.
                      SizedBox(
                        width: 52,
                        child: Text(
                          '$done/${s.total}',
                          textAlign: TextAlign.right,
                          style: _Home.serif(9.5, color: _Home.muted),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 11.5),
            Icon(CupertinoIcons.chevron_right, size: 18, color: _Home.chevron),
          ],
        ),
      ),
    );
  }
}

/// Floating rounded tab bar.
class _BottomNav extends StatelessWidget {
  const _BottomNav({required this.index, required this.onSelect});
  final int index;
  final ValueChanged<int> onSelect;

  static const _items = ['Home', 'Learn', 'Review', 'Notes', 'Profile'];

  @override
  Widget build(BuildContext context) {
    // The mockup floats the bar 20pt above the screen edge, over the home indicator.
    final bottom = math.max(12.0, MediaQuery.viewPaddingOf(context).bottom - 14);
    return Padding(
      padding: EdgeInsets.fromLTRB(12, 0, 12, bottom),
      child: Container(
        height: 61,
        decoration: BoxDecoration(
          color: _Home.card.withValues(alpha: 0.97),
          borderRadius: const BorderRadius.all(Radius.circular(22)),
          boxShadow: [
            BoxShadow(color: _Home.shadowTint.withValues(alpha: 0.08), offset: const Offset(0, 6), blurRadius: 18),
          ],
        ),
        child: Row(
          children: [
            for (final (i, label) in _items.indexed)
              Expanded(
                child: _NavItem(index: i, label: label, selected: i == index, onTap: () => onSelect(i)),
              ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({required this.index, required this.label, required this.selected, required this.onTap});
  final int index;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : _Home.icon;
    final icon = switch (index) {
      0 => Icon(CupertinoIcons.house_fill, size: selected ? 15 : 22, color: color),
      1 => Icon(CupertinoIcons.book, size: 22, color: color),
      2 => CustomPaint(size: const Size(22, 22), painter: _ReviewIconPainter(color)),
      3 => Icon(CupertinoIcons.square_pencil, size: 22, color: color),
      _ => Icon(CupertinoIcons.person, size: 22, color: color),
    };
    return Semantics(
      selected: selected,
      button: true,
      child: Pressable(
        onTap: selected ? () {} : onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              width: 28,
              height: 28,
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, color: selected ? _Home.purple : Colors.transparent),
              child: icon,
            ),
            const SizedBox(height: 4),
            Text(label, style: _Home.serif(10, color: selected ? _Home.purpleText : _Home.icon, height: 1.1)),
            const SizedBox(height: 3),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 42,
              height: 2.3,
              decoration: BoxDecoration(
                color: selected ? _Home.purple : Colors.transparent,
                borderRadius: const BorderRadius.all(Radius.circular(2)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Review tab icon: a scalloped seal with a star inside.
class _ReviewIconPainter extends CustomPainter {
  const _ReviewIconPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeJoin = StrokeJoin.round;
    final seal = Path();
    for (var i = 0; i <= 96; i++) {
      final a = i / 96 * 2 * math.pi;
      final rr = r * (0.86 + 0.08 * math.cos(10 * a));
      final p = c + Offset(math.cos(a), math.sin(a)) * rr;
      i == 0 ? seal.moveTo(p.dx, p.dy) : seal.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(seal..close(), stroke);
    final star = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5;
      final p = c + Offset(math.cos(a), math.sin(a)) * (i.isEven ? r * 0.4 : r * 0.18);
      i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(star..close(), stroke..strokeWidth = 1.3);
  }

  @override
  bool shouldRepaint(_ReviewIconPainter old) => old.color != color;
}

/// A sakura flower (five notched petals) or a single loose petal.
class _SakuraPainter extends CustomPainter {
  const _SakuraPainter({required this.flower, required this.theme});
  final bool flower;
  final AppTheme theme; // colours come from it, so a theme change repaints

  static Path _petal(double len) {
    final w = len * 0.55;
    // Teardrop from the centre outwards, with the sakura notch at the tip.
    return Path()
      ..moveTo(0, 0)
      ..cubicTo(-w, -len * 0.25, -w * 0.9, -len * 0.95, -len * 0.12, -len)
      ..lineTo(0, -len * 0.86)
      ..lineTo(len * 0.12, -len)
      ..cubicTo(w * 0.9, -len * 0.95, w, -len * 0.25, 0, 0)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final fill = Paint()..color = _Home.petal;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    if (flower) {
      final len = size.width / 2;
      for (var i = 0; i < 5; i++) {
        canvas.drawPath(_petal(len), fill);
        canvas.rotate(2 * math.pi / 5);
      }
      canvas.drawCircle(Offset.zero, len * 0.16, Paint()..color = _Home.petalCore);
    } else {
      canvas.rotate(0.9);
      canvas.translate(0, size.height * 0.45);
      canvas.drawPath(_petal(size.height * 0.9), fill..color = _Home.loosePetal);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SakuraPainter old) => old.flower != flower || old.theme != theme;
}

/// Seigaiha (blue-sea-wave) pattern, faded out away from its corner.
class _Seigaiha extends StatelessWidget {
  const _Seigaiha({required this.size, required this.fadeFrom, required this.fill});
  final Size size;
  final Alignment fadeFrom;

  /// The colour behind the pattern; each wave is filled with it so it hides the row behind.
  final Color fill;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => RadialGradient(
        center: fadeFrom,
        radius: 1.0,
        colors: const [Color(0xB3000000), Color(0x00000000)],
      ).createShader(r),
      child: CustomPaint(size: size, painter: _SeigaihaPainter(fill)),
    ),
  );
}

class _SeigaihaPainter extends CustomPainter {
  const _SeigaihaPainter(this.background);
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size); // ShaderMask only fades inside its box
    const r = 26.0;
    final fill = Paint()..color = background;
    final line = Paint()
      ..color = _Home.wave
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    // Each row overlaps the one above by half a radius; later rows paint over earlier ones.
    for (var row = 0; row * r / 2 < size.height + r; row++) {
      final y = row * r / 2;
      final shift = row.isOdd ? r : 0.0;
      for (var x = -r + shift; x < size.width + r; x += 2 * r) {
        final c = Offset(x, y);
        canvas.drawCircle(c, r, fill);
        for (final k in const [1.0, 0.75, 0.5]) {
          canvas.drawArc(Rect.fromCircle(center: c, radius: r * k), math.pi, math.pi, false, line);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_SeigaihaPainter old) => old.background != background;
}

/// The streak and today's XP against the daily goal; opens Profile.
class _TodayChip extends StatelessWidget {
  const _TodayChip({required this.streak, required this.xp, required this.goal, required this.onTap});
  final int streak, xp, goal;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reached = xp >= goal;
    return Semantics(
      button: true,
      label: '$streak-day streak, $xp of $goal XP today',
      excludeSemantics: true,
      child: GestureDetector(
        onTap: withHaptic(onTap),
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(CupertinoIcons.flame_fill, size: 15, color: Color(0xFFE0783C)),
              const SizedBox(width: 3),
              Text('$streak', style: _Home.serif(13, weight: FontWeight.w700)),
              const SizedBox(width: 10),
              Icon(
                reached ? CupertinoIcons.checkmark_seal_fill : CupertinoIcons.flag_fill,
                size: 14,
                color: reached ? AppColors.rose : AppColors.plum,
              ),
              const SizedBox(width: 4),
              Text('$xp / $goal XP', style: _Home.serif(13, color: _Home.body)),
            ],
          ),
        ),
      ),
    );
  }
}
