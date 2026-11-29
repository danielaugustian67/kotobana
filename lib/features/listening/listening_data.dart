import 'dart:math' as math;

import '../grammar/grammar_data.dart';
import '../vocab/vocab_progress.dart' show LessonResult;

/// Listening practice reuses the grammar example sentences, read aloud by text-to-speech.
// shortcut: TTS of grammar sentences, not recorded conversations; swap in real audio when there is some.
class ListeningLesson {
  const ListeningLesson(this.id, this.level, this.number, this.sentences);
  final String id;
  final int level;

  /// 1-based within its level.
  final int number;
  final List<GrammarExample> sentences;
}

const sentencesPerLesson = 10;

/// Every example of a level in file order, 10 per lesson, N5 → N1. Speaking uses the same lessons as 'speaking-…'.
List<ListeningLesson> buildListeningLessons(List<GrammarPoint> all, {String kind = 'listening'}) => [
  for (final level in [5, 4, 3, 2, 1])
    ...() {
      final sentences = [
        for (final p in all)
          if (p.level == level) ...p.examples,
      ];
      return [
        for (var i = 0; i < sentences.length; i += sentencesPerLesson)
          ListeningLesson(
            '$kind-n$level-l${i ~/ sentencesPerLesson + 1}',
            level,
            i ~/ sentencesPerLesson + 1,
            sentences.sublist(i, math.min(i + sentencesPerLesson, sentences.length)),
          ),
      ];
    }(),
];

/// Sentences in finished lessons, optionally of one level.
int heardSentences(List<ListeningLesson> lessons, Map<String, LessonResult> results, {int? level}) => lessons
    .where((l) => (level == null || l.level == level) && results[l.id]?.status == 'done')
    .fold(0, (n, l) => n + l.sentences.length);

class ListeningQuestion {
  const ListeningQuestion(this.sentence, this.options, this.answer);
  final GrammarExample sentence;

  /// 4 English sentences.
  final List<String> options;
  final int answer;
}

/// The sentence in romaji: it helps to read what was heard, and the meaning is still the learner's to find.
String listeningHint(ListeningQuestion q) => 'You heard: "${chunkTextsOf(q.sentence.romaji).join(' ')}".';

/// One question per sentence, in lesson order: its meaning among 3 other meanings of the same level.
List<ListeningQuestion> buildListeningQuiz(
  ListeningLesson lesson,
  List<GrammarExample> levelSentences,
  math.Random random,
) => [
  for (final s in lesson.sentences)
    () {
      final options = ({for (final o in levelSentences) o.en}..remove(s.en)).toList()..shuffle(random);
      final picked = options.take(3).toList();
      picked.insert(random.nextInt(picked.length + 1), s.en);
      return ListeningQuestion(s, picked, picked.indexOf(s.en));
    }(),
];
