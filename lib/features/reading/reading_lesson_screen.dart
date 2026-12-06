import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../notes/floating_note.dart';
import '../notes/notes.dart';
import '../../core/theme/app_colors.dart';
import '../../core/widgets/hint_button.dart';
import '../../core/widgets/pressable.dart';
import '../grammar/furigana.dart';
import '../grammar/grammar_data.dart' show kanaOf;
import '../grammar/grammar_lesson_screen.dart' show AnswerTile;
import '../learn/learn_screen.dart' show levelColor;
import '../vocab/vocab_lesson_screen.dart' show speakJapanese;
import 'reading_data.dart';

/// One passage to read (reading help on or off: furigana, the whole sentence in kana and its romaji; read aloud;
/// translation on demand) with its questions below; an
/// answered question lights up the sentence that holds its answer. Pops the score from Finish, null when closed.
class ReadingLessonScreen extends StatefulWidget {
  const ReadingLessonScreen({super.key, required this.lesson, this.speak = speakJapanese, this.random});
  final ReadingLesson lesson;
  final Future<void> Function(String kana) speak;
  final math.Random? random;

  @override
  State<ReadingLessonScreen> createState() => _ReadingLessonScreenState();
}

class _ReadingLessonScreenState extends State<ReadingLessonScreen> {
  // shortcut: the reading-help switch resets per passage; remember it when users ask.
  var _ruby = true;
  var _translation = false;
  late final _questions = shuffleOptions(widget.lesson.passage.questions, widget.random ?? math.Random());
  late final _picked = List<int?>.filled(_questions.length, null);

  int get _correct => [
    for (final (i, q) in _questions.indexed)
      if (_picked[i] == q.answer) 1,
  ].length;

  Future<void> _readAloud() async {
    try {
      await widget.speak(kanaOf(widget.lesson.passage.sentences.map((s) => s.ja).join()).replaceAll(' ', ''));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('No Japanese voice on this device.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.lesson.passage;
    final color = levelColor(p.level);
    final allAnswered = !_picked.contains(null);
    final lit = {
      for (final (i, q) in _questions.indexed)
        if (_picked[i] != null) q.from,
    };
    return NoteTopicScope(
      topic: NoteTopic.lesson(widget.lesson.id, widget.lesson.level, widget.lesson.number),
      child: Scaffold(
        backgroundColor: AppColors.mistTop,
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Close lesson',
            icon: const Icon(CupertinoIcons.xmark),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: Text(
            '${p.type[0].toUpperCase()}${p.type.substring(1)}',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
          ),
          backgroundColor: AppColors.mistTop,
          foregroundColor: AppColors.ink,
          surfaceTintColor: Colors.transparent,
          actions: [
            IconButton(
              tooltip: 'Read aloud',
              color: color,
              onPressed: _readAloud,
              icon: const Icon(CupertinoIcons.speaker_2_fill),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 12),
                  children: [
                    // Wrap, not Row: a long title pushes the switch onto its own line on narrow phones.
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Furigana(p.title, fontSize: 21, ruby: _ruby),
                        FilterChip(
                          label: const Text('Kana · romaji'),
                          selected: _ruby,
                          onSelected: (v) => setState(() => _ruby = v),
                          selectedColor: color.withValues(alpha: 0.16),
                          checkmarkColor: color,
                          side: BorderSide(color: color.withValues(alpha: 0.4)),
                          backgroundColor: Colors.white.withValues(alpha: 0.6),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                      decoration: BoxDecoration(
                        color: Color(0xE6FFFFFF),
                        borderRadius: BorderRadius.all(Radius.circular(20)),
                        boxShadow: [
                          BoxShadow(
                            color: AppColors.petalStroke.withValues(alpha: 0.08),
                            offset: Offset(0, 6),
                            blurRadius: 20,
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final (i, s) in p.sentences.indexed)
                            AnimatedContainer(
                              key: ValueKey('sentence-$i${lit.contains(i) ? '-lit' : ''}'),
                              duration: const Duration(milliseconds: 250),
                              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                              decoration: BoxDecoration(
                                color: lit.contains(i) ? color.withValues(alpha: 0.12) : Colors.transparent,
                                borderRadius: const BorderRadius.all(Radius.circular(12)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Furigana(s.ja, fontSize: 19, ruby: _ruby),
                                  if (_ruby) ...[
                                    const SizedBox(height: 2),
                                    Text(kanaOf(s.ja), style: TextStyle(fontSize: 14.5, color: color)),
                                    Text(s.romaji, style: TextStyle(fontSize: 13.5, color: AppColors.muted)),
                                  ],
                                  if (_translation) ...[
                                    const SizedBox(height: 2),
                                    Text(s.en, style: TextStyle(fontSize: 14.5, color: AppColors.plumSoft)),
                                  ],
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => setState(() => _translation = !_translation),
                        style: TextButton.styleFrom(foregroundColor: color),
                        icon: Icon(_translation ? CupertinoIcons.chevron_up : CupertinoIcons.chevron_down, size: 16),
                        label: Text(_translation ? 'Hide translation' : 'Show translation'),
                      ),
                    ),
                    for (final (qi, q) in _questions.indexed) ...[
                      const SizedBox(height: 14),
                      Text(
                        '${qi + 1}. ${q.q}',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.ink),
                      ),
                      HintButton(readingHint(p, q), color: color, key: ValueKey('hint-$qi')),
                      const SizedBox(height: 6),
                      for (final (i, option) in q.options.indexed) ...[
                        AnswerTile(
                          key: ValueKey('q$qi-option-$i'),
                          semanticLabel: option,
                          state: _picked[qi] == null
                              ? null
                              : i == q.answer
                              ? true
                              : i == _picked[qi]
                              ? false
                              : null,
                          onTap: _picked[qi] == null ? () => setState(() => _picked[qi] = i) : null,
                          child: Text(
                            option,
                            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: AppColors.ink),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
                child: Pressable(
                  child: FilledButton(
                    onPressed: withHaptic(
                      allAnswered ? () => Navigator.of(context).pop(_correct / _questions.length) : null,
                    ),
                    style: FilledButton.styleFrom(
                      backgroundColor: color,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(54),
                      shape: const StadiumBorder(),
                      textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    child: Text(allAnswered ? 'Finish · $_correct/${_questions.length}' : 'Answer every question'),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
