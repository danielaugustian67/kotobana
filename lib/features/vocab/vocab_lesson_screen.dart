import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:google_fonts/google_fonts.dart';

import '../notes/floating_note.dart';
import '../notes/notes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/hint_button.dart';
import '../../core/widgets/lesson_back_button.dart';
import '../../core/widgets/pressable.dart';
import '../learn/learn_screen.dart' show levelColor;
import '../review/forget_toggle.dart';
import '../review/forgotten_words.dart';
import 'romaji.dart';
import 'vocab_data.dart';

FlutterTts? _tts;

/// Speaks Japanese with the device voice, at half speed when [slow]; throws when there is no ja-JP voice.
Future<void> speakJapanese(String text, {bool slow = false}) async {
  final tts = _tts ??= FlutterTts();
  if (await tts.setLanguage('ja-JP') != 1) throw StateError('no ja-JP voice');
  await tts.setSpeechRate(slow ? 0.25 : 0.5);
  await tts.speak(text);
}

/// A vocabulary lesson: one card per word, then one quiz question per word, then the score.
/// Pops the score (correct / questions) when finished, null when closed.
class VocabLessonScreen extends StatefulWidget {
  const VocabLessonScreen({
    super.key,
    required this.lesson,
    required this.levelWords,
    this.speak = speakJapanese,
    this.random,
    this.forgotten,
  });

  final VocabLesson lesson;

  /// Where missed and 🔖-marked words go; null: no 🔖 and nothing recorded.
  final ForgottenWords? forgotten;

  /// Words of the lesson's level, for quiz distractors.
  final List<VocabWord> levelWords;
  final Future<void> Function(String reading) speak;
  final math.Random? random;

  @override
  State<VocabLessonScreen> createState() => _VocabLessonScreenState();
}

class _VocabLessonScreenState extends State<VocabLessonScreen> {
  late final _quiz = buildQuiz(widget.lesson, widget.levelWords, widget.random ?? math.Random());
  var _step = 0; // cards, then questions, then the result
  final _picks = <int, int>{}; // step → option picked; kept so going back shows it locked
  var _correct = 0;
  var _audioFailed = false;

  int? get _picked => _picks[_step];

  int get _cards => widget.lesson.words.length;
  bool get _done => _step == _cards + _quiz.length;
  double get _score => _quiz.isEmpty ? 1 : _correct / _quiz.length;
  late final _readings = {for (final w in widget.levelWords) w.word: w.reading};
  QuizQuestion? get _question => _step >= _cards && !_done ? _quiz[_step - _cards] : null;

  Future<void> _say(String reading) async {
    try {
      await widget.speak(reading);
    } catch (_) {
      // No Japanese voice (or no TTS at all): show the reading instead.
      if (mounted) setState(() => _audioFailed = true);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _autoplay());
  }

  /// Each card says its word when it shows; so does an audio question.
  void _autoplay() {
    if (_done) return;
    switch (_question) {
      case null:
        _say(widget.lesson.words[_step].reading);
      case final q when q.kind == QuizKind.audio:
        _say(q.word.reading);
      default:
    }
  }

  void _pick(int i) {
    final q = _question!;
    setState(() {
      _picks[_step] = i;
      if (i == q.answer) _correct++;
    });
    if (i != q.answer) widget.forgotten?.mark(q.word);
  }

  void _next() {
    if (_done) {
      Navigator.of(context).pop(_score);
      return;
    }
    setState(() => _step++);
    _autoplay();
  }

  void _back() {
    setState(() => _step--);
    _autoplay();
  }

  @override
  Widget build(BuildContext context) {
    final color = levelColor(widget.lesson.level);
    final q = _question;
    final label = _done
        ? 'Done'
        : q == null
        ? (_step == _cards - 1 ? 'Start quiz' : 'Next')
        : (_step == _cards + _quiz.length - 1 ? 'See result' : 'Next');
    return NoteTopicScope(
      topic: NoteTopic.lesson(widget.lesson.id, widget.lesson.level, widget.lesson.number),
      child: PopScope<double>(
        canPop: !_done, // system back on the result page pops the score too
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) Navigator.of(context).pop(_score);
        },
        child: Scaffold(
          backgroundColor: AppColors.mistTop,
          appBar: AppBar(
            backgroundColor: AppColors.mistTop,
            surfaceTintColor: Colors.transparent,
            foregroundColor: AppColors.ink,
            leading: IconButton(
              tooltip: 'Close lesson',
              icon: const Icon(CupertinoIcons.xmark),
              // A finished quiz counts however the user leaves.
              onPressed: () => Navigator.of(context).pop(_done ? _score : null),
            ),
            title: ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(5)),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: _step / (_cards + _quiz.length)),
                duration: const Duration(milliseconds: 300),
                builder: (context, value, _) => LinearProgressIndicator(
                  value: value,
                  minHeight: 10,
                  backgroundColor: AppColors.line,
                  color: color,
                  semanticsLabel: 'Lesson progress',
                ),
              ),
            ),
          ),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 250),
                    child: KeyedSubtree(
                      key: ValueKey(_step),
                      child: _done
                          ? _Result(
                              correct: _correct,
                              total: _quiz.length,
                              color: color,
                              words: widget.lesson.words,
                              forgotten: widget.forgotten,
                            )
                          : q == null
                          ? _WordCard(
                              word: widget.lesson.words[_step],
                              color: color,
                              onSpeak: _say,
                              forgotten: widget.forgotten,
                            )
                          : _QuestionView(
                              question: q,
                              picked: _picked,
                              showReading: _audioFailed,
                              readings: _readings,
                              onPick: _picked == null ? _pick : null,
                              onSpeak: _say,
                            ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
                  child: Row(
                    children: [
                      if (_step > 0 && !_done) LessonBackButton(color: color, onPressed: _back),
                      Expanded(
                        child: Pressable(
                          child: FilledButton(
                            onPressed: q != null && _picked == null ? null : withHaptic(_next),
                            style: FilledButton.styleFrom(
                              backgroundColor: color,
                              foregroundColor: Colors.white,
                              minimumSize: const Size.fromHeight(54),
                              shape: const StadiumBorder(),
                              textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                            ),
                            child: Text(label),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _SpeakButton extends StatelessWidget {
  const _SpeakButton({required this.reading, required this.onSpeak, required this.color, this.size = 26});
  final String reading;
  final Future<void> Function(String) onSpeak;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Play audio',
    iconSize: size,
    color: color,
    icon: const Icon(CupertinoIcons.speaker_2_fill),
    onPressed: () => onSpeak(reading),
  );
}

class _WordCard extends StatelessWidget {
  const _WordCard({required this.word, required this.color, required this.onSpeak, this.forgotten});
  final VocabWord word;
  final ForgottenWords? forgotten;
  final Color color;
  final Future<void> Function(String) onSpeak;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 28),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.8),
            borderRadius: const BorderRadius.all(Radius.circular(28)),
            boxShadow: [
              BoxShadow(color: AppColors.petalStroke.withValues(alpha: 0.08), offset: Offset(0, 6), blurRadius: 20),
            ],
          ),
          child: Column(
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                    decoration: BoxDecoration(color: color, borderRadius: const BorderRadius.all(Radius.circular(9))),
                    child: Text(
                      'N${word.level}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Colors.white),
                    ),
                  ),
                  const Spacer(),
                  if (forgotten case final forgotten?) ForgetToggle(word: word, forgotten: forgotten, color: color),
                  _SpeakButton(reading: word.reading, onSpeak: onSpeak, color: color),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                word.word,
                locale: const Locale('ja'),
                textAlign: TextAlign.center,
                style: GoogleFonts.notoSerifJp(fontSize: 56, height: 1.2, color: AppColors.ink),
              ),
              if (word.reading != word.word) ...[
                const SizedBox(height: 6),
                Text(
                  word.reading,
                  locale: const Locale('ja'),
                  style: TextStyle(fontSize: 20, color: AppColors.plumMid),
                ),
              ],
              const SizedBox(height: 4),
              Text(toRomaji(word.reading), style: TextStyle(fontSize: 15, color: AppColors.muted, letterSpacing: 0.3)),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Text(
          'Meaning',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
        ),
        const SizedBox(height: 10),
        Text(
          word.meaning.isEmpty ? 'Meaning is coming soon.' : word.meaning,
          style: TextStyle(
            fontSize: 18,
            height: 1.4,
            color: word.meaning.isEmpty ? AppColors.muted : AppColors.plumSoft,
          ),
        ),
      ],
    );
  }
}

class _QuestionView extends StatelessWidget {
  const _QuestionView({
    required this.question,
    required this.picked,
    required this.showReading,
    required this.readings,
    required this.onPick,
    required this.onSpeak,
  });
  final QuizQuestion question;
  final int? picked;
  final bool showReading;

  /// Word → reading, for the options of word questions.
  final Map<String, String> readings;
  final ValueChanged<int>? onPick;
  final Future<void> Function(String) onSpeak;

  @override
  Widget build(BuildContext context) {
    final q = question;
    final color = levelColor(q.word.level);
    final pickWord = q.kind == QuizKind.word;
    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 12),
      children: [
        Text(switch (q.kind) {
          QuizKind.meaning => 'Pick the meaning',
          QuizKind.audio => 'Listen and pick the meaning',
          QuizKind.word => 'Pick the word',
        }, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.muted)),
        const SizedBox(height: 14),
        SizedBox(
          height: 180, // speaker + revealed word, hiragana and romaji
          child: Center(
            child: switch (q.kind) {
              QuizKind.audio => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SpeakButton(reading: q.word.reading, onSpeak: onSpeak, color: color, size: 56),
                  // Once answered, the word heard; with no voice, its reading instead of the sound.
                  if (picked != null || showReading)
                    _Reading(word: q.word, showWord: picked != null, wordSize: 28, readingSize: 20),
                ],
              ),
              QuizKind.meaning => _Reading(word: q.word, showWord: true, wordSize: 48, readingSize: 18, above: true),
              QuizKind.word => Text(
                q.word.meaning,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600, color: AppColors.ink),
              ),
            },
          ),
        ),
        HintButton(vocabHint(q), color: color, key: ObjectKey(q)),
        const SizedBox(height: 8),
        for (final (i, option) in q.options.indexed) ...[
          KeyedSubtree(
            key: ValueKey('option-$i'),
            child: _Option(
              key: picked == null
                  ? null
                  : i == q.answer
                  ? const ValueKey('answer-correct')
                  : i == picked
                  ? const ValueKey('answer-wrong')
                  : null,
              text: option,
              // A kanji never stands alone in this app: word options carry their reading.
              reading: pickWord ? readings[option] : null,
              japanese: pickWord,
              state: picked == null
                  ? null
                  : i == q.answer
                  ? true
                  : i == picked
                  ? false
                  : null,
              onTap: onPick == null ? null : () => onPick!(i),
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

/// A word with its hiragana and romaji; [above] puts the hiragana over the word, furigana-style.
class _Reading extends StatelessWidget {
  const _Reading({
    required this.word,
    required this.showWord,
    required this.wordSize,
    required this.readingSize,
    this.above = false,
  });
  final VocabWord word;
  final bool showWord;
  final double wordSize;
  final double readingSize;
  final bool above;

  @override
  Widget build(BuildContext context) {
    final hiragana = Text(
      word.reading,
      locale: const Locale('ja'),
      style: TextStyle(fontSize: readingSize, color: AppColors.plumMid),
    );
    final hasKanji = word.reading != word.word;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (above && (hasKanji || !showWord)) hiragana,
        if (showWord)
          Text(
            word.word,
            locale: const Locale('ja'),
            style: GoogleFonts.notoSerifJp(fontSize: wordSize, color: AppColors.ink),
          ),
        if (!above && (hasKanji || !showWord)) hiragana,
        Text(toRomaji(word.reading), style: TextStyle(fontSize: 15, color: AppColors.muted, letterSpacing: 0.3)),
      ],
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    super.key,
    required this.text,
    this.reading,
    required this.japanese,
    required this.state,
    required this.onTap,
  });
  final String text;
  final String? reading;
  final bool japanese;

  /// true: the right answer (shown once picked), false: the wrong pick, null: neither.
  final bool? state;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = switch (state) {
      true => (const Color(0xFFDDF0E2), const Color(0xFF2F7A48), CupertinoIcons.checkmark_circle_fill),
      false => (const Color(0xFFF8DDE3), const Color(0xFFB23A55), CupertinoIcons.xmark_circle_fill),
      null => (Colors.white.withValues(alpha: 0.8), AppColors.ink, null),
    };
    return Pressable(
      onTap: onTap,
      semanticLabel: [
        text,
        if (reading case final r? when r != text) r,
        if (state case final s?) s ? 'correct' : 'wrong',
      ].join(', '),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 15),
        decoration: BoxDecoration(color: bg, borderRadius: const BorderRadius.all(Radius.circular(16))),
        child: Row(
          children: [
            Expanded(
              // Reading beside the word, not under it, so revealing it never changes the option's height.
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Flexible(
                    child: Text(
                      text,
                      locale: japanese ? const Locale('ja') : null,
                      style: TextStyle(fontSize: japanese ? 22 : 16, fontWeight: FontWeight.w600, color: fg),
                    ),
                  ),
                  if (reading case final r?) ...[
                    if (r != text)
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.only(left: 10),
                          child: Text(
                            r,
                            locale: const Locale('ja'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 15, color: AppColors.muted),
                          ),
                        ),
                      ),
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: Text(
                          toRomaji(r),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, color: AppColors.muted),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (icon != null) Icon(icon, color: fg),
          ],
        ),
      ),
    );
  }
}

class _Result extends StatelessWidget {
  const _Result({required this.correct, required this.total, required this.color, required this.words, this.forgotten});
  final int correct;
  final int total;
  final Color color;
  final List<VocabWord> words;
  final ForgottenWords? forgotten;

  @override
  Widget build(BuildContext context) {
    final forgotten = this.forgotten;
    final score = Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
              child: const Icon(CupertinoIcons.checkmark_alt, size: 44, color: Colors.white),
            ),
            const SizedBox(height: 18),
            Text(
              'Lesson complete',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: AppColors.ink),
            ),
            const SizedBox(height: 10),
            Text(
              '$correct/$total',
              style: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: color),
            ),
            Text('correct answers', style: TextStyle(fontSize: 15, color: AppColors.muted)),
          ],
        ),
      ),
    );
    if (forgotten == null) return score;
    return ListView(
      padding: const EdgeInsets.only(bottom: 12),
      children: [
        score,
        ForgetList(words: words, forgotten: forgotten),
      ],
    );
  }
}
