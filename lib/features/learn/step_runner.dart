import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../grammar/grammar_data.dart';
import '../grammar/grammar_lesson_screen.dart';
import '../kanji/kanji_practice_screen.dart';
import '../kanji/kanji_writing.dart';
import '../listening/listening_data.dart';
import '../listening/listening_lesson_screen.dart';
import '../speaking/speaking_lesson_screen.dart';
import '../vocab/vocab_data.dart';
import '../vocab/vocab_lesson_screen.dart';
import '../vocab/vocab_progress.dart';
import '../review/forgotten_words.dart';
import 'goal_check.dart';
import 'goal_screen.dart' show LevelData, doneIn;
import 'kanji_path.dart';
import 'learn_screen.dart' show levelColor;
import 'path_goals.dart';

/// Opens [step]'s lesson (or the goal check), and on a pass saves it. Returns the new done set, or null when the
/// learner left without passing or [context] is gone.
Future<Set<String>?> runStep(
  BuildContext context, {
  required PathGoal goal,
  required List<GoalStep> steps,
  required GoalStep step,
  required LevelData data,
  required VocabProgress progress,
  WrittenKanji? written,
  Future<KanjiStrokes> Function() loadStrokes = loadKanjiStrokes,
  ForgottenWords? forgotten,
}) async {
  final n = goal.level;
  final levelPoints = [
    for (final p in data.points)
      if (p.level == n) p,
  ];
  final levelWords = [
    for (final w in data.words)
      if (w.level == n) w,
  ];
  final levelKanji = [
    for (final k in data.kanji)
      if (k.level == n) k,
  ];
  Future<T?> open<T>(Widget screen) => Navigator.of(context).push<T>(MaterialPageRoute(builder: (_) => screen));
  // Kanji first: in a switch arm after an awaiting arm, the analyzer takes context as used across an async gap.
  final score = step.lesson is List<KanjiEntry>
      ? await _kanjiLesson(
          context,
          goal: goal,
          kanji: step.lesson as List<KanjiEntry>,
          data: data,
          levelKanji: levelKanji,
          written: written ?? WrittenKanji(),
          loadStrokes: loadStrokes,
        )
      : switch (step.lesson) {
          final VocabLesson l => await open<double>(
            VocabLessonScreen(lesson: l, levelWords: levelWords, forgotten: forgotten),
          ),
          final GrammarLesson l => await open<double>(GrammarLessonScreen(lesson: l, levelPoints: levelPoints)),
          final ListeningLesson l when step.kind == StepKind.speaking => await open<double>(
            SpeakingLessonScreen(lesson: l),
          ),
          final ListeningLesson l => await open<double>(
            ListeningLessonScreen(
              lesson: l,
              levelSentences: [...l.sentences, for (final p in levelPoints) ...p.examples],
            ),
          ),
          _ => switch (await open<double>(
            GoalCheckScreen(
              color: levelColor(n),
              forgotten: forgotten,
              questions: buildGoalCheck(
                steps,
                levelWords: levelWords,
                levelKanji: levelKanji,
                levelPoints: levelPoints,
                random: math.Random(),
              ),
            ),
          )) {
            final s? when s >= checkPass => s,
            _ => null, // below the pass mark the check is not done
          },
        };
  if (score == null || !context.mounted) return null;
  return doneIn(await progress.complete(step.id, score));
}

/// Read and write each kanji, then a quiz on their meanings and readings. Null until every kanji is written and
/// the quiz is passed.
Future<double?> _kanjiLesson(
  BuildContext context, {
  required PathGoal goal,
  required List<KanjiEntry> kanji,
  required LevelData data,
  required List<KanjiEntry> levelKanji,
  required WrittenKanji written,
  required Future<KanjiStrokes> Function() loadStrokes,
}) async {
  final (strokes, before) = await (loadStrokes(), written.load()).wait;
  if (!context.mounted) return null;
  var now = before;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => KanjiPracticeScreen(
        kanji: kanji,
        start: 0,
        strokes: strokes,
        written: before,
        meanings: {for (final k in goal.kanji) k.kanji: k.meaning},
        onWritten: (k) {
          now = {...now, k};
          written.add(k);
        },
      ),
    ),
  );
  if (!context.mounted) return null;
  if (!kanji.every((k) => now.contains(k.kanji))) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Write every kanji to go on to the quiz.')));
    return null;
  }
  final score = await Navigator.of(context).push<double>(
    MaterialPageRoute(
      builder: (_) => GoalCheckScreen(
        color: levelColor(goal.level),
        passTitle: 'Lesson complete',
        questions: buildKanjiQuiz(
          goal,
          levelKanji: levelKanji,
          levelMeanings: [
            for (final g in data.goals)
              if (g.level == goal.level) ...g.kanji.map((k) => k.meaning),
          ],
          random: math.Random(),
        ),
      ),
    ),
  );
  return score != null && score >= checkPass ? score : null;
}
