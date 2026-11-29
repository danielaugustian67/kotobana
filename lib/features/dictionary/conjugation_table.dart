import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';
import '../vocab/vocab_lesson_screen.dart' show speakJapanese;
import 'conjugation.dart';

/// Name of a form in the table.
String conjFormLabel(ConjForm f) => switch (f) {
  ConjForm.plain => 'Dictionary form',
  ConjForm.polite => 'Polite',
  ConjForm.negative => 'Negative',
  ConjForm.politeNegative => 'Polite negative',
  ConjForm.past => 'Past',
  ConjForm.politePast => 'Polite past',
  ConjForm.pastNegative => 'Past negative',
  ConjForm.politePastNegative => 'Polite past negative',
  ConjForm.te => 'Te-form',
  ConjForm.potential => 'Potential (can …)',
  ConjForm.passive => 'Passive',
  ConjForm.causative => 'Causative (make / let …)',
  ConjForm.imperative => 'Imperative',
  ConjForm.volitional => "Volitional (let's …)",
  ConjForm.conditionalBa => 'Conditional 〜ば',
  ConjForm.conditionalTara => 'Conditional 〜たら',
  ConjForm.want => 'Want to (〜たい)',
  ConjForm.adverb => 'Adverb',
};

/// The ending a form is known by, shown next to its name: 〜ます, 〜ない.
String conjFormHint(ConjForm f, WordClass cls) => switch (f) {
  ConjForm.polite => cls.isAdjective ? '〜です' : '〜ます',
  ConjForm.negative => cls == WordClass.adjNa ? '〜じゃない' : '〜ない',
  ConjForm.politeNegative => cls.isAdjective ? '' : '〜ません',
  ConjForm.past => cls == WordClass.adjNa ? '〜だった' : (cls.isAdjective ? '〜かった' : '〜た'),
  ConjForm.politePast => cls.isAdjective ? '' : '〜ました',
  ConjForm.pastNegative => '〜なかった',
  ConjForm.te => '〜て',
  ConjForm.volitional => '〜よう',
  _ => '',
};

void _speak(String kana) => speakJapanese(kana);

/// Conjugation table of a verb or adjective: the common forms, "All forms" for the rest; a tap reads a form aloud.
class ConjugationTable extends StatefulWidget {
  const ConjugationTable({super.key, required this.conjugator, this.speak = _speak});
  final Conjugator conjugator;
  final void Function(String kana) speak;

  @override
  State<ConjugationTable> createState() => _ConjugationTableState();
}

class _ConjugationTableState extends State<ConjugationTable> {
  bool _all = false;

  /// Shown before "All forms".
  static const _common = 8;

  @override
  Widget build(BuildContext context) {
    final conj = widget.conjugator;
    // A verb's dictionary form is the headword above; a na-adjective's 〜だ is not.
    final forms = [
      for (final f in conj.forms)
        if (f != ConjForm.plain || conj.cls == WordClass.adjNa) f,
    ];
    final shown = _all ? forms : forms.take(_common).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.85),
            borderRadius: const BorderRadius.all(Radius.circular(16)),
          ),
          child: Column(
            children: [
              for (final (i, f) in shown.indexed) ...[
                if (i > 0) const Divider(height: 1, color: Color(0x1A5A4885)),
                _Row(
                  label: conjFormLabel(f),
                  hint: conjFormHint(f, conj.cls),
                  value: conj.conjugate(f),
                  speak: widget.speak,
                ),
              ],
            ],
          ),
        ),
        if (forms.length > _common)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _all = !_all),
              style: TextButton.styleFrom(foregroundColor: AppColors.plum),
              icon: Icon(_all ? Icons.expand_less_rounded : Icons.expand_more_rounded),
              label: Text(_all ? 'Fewer' : 'All forms (${forms.length})'),
            ),
          ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.hint, required this.value, required this.speak});
  final String label, hint;
  final Conjugated value;
  final void Function(String kana) speak;

  @override
  Widget build(BuildContext context) {
    final jp = GoogleFonts.notoSansJp(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.ink);
    return InkWell(
      onTap: () => speak(value.kana),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: const TextStyle(fontSize: 14, color: AppColors.ink)),
                  if (hint.isNotEmpty)
                    Text(
                      hint,
                      locale: const Locale('ja'),
                      style: const TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 6,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(value.written, locale: const Locale('ja'), style: jp),
                  if (value.kana != value.written)
                    Text(
                      value.kana,
                      locale: const Locale('ja'),
                      style: const TextStyle(fontSize: 13, color: AppColors.muted),
                    ),
                ],
              ),
            ),
            const Icon(Icons.volume_up_rounded, size: 18, color: AppColors.plumSoft),
          ],
        ),
      ),
    );
  }
}
