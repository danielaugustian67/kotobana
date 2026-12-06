import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';
import '../vocab/vocab_data.dart';
import 'forgotten_words.dart';

/// 🔖 for one word: puts it on the forgotten list or takes it off. Reads its state from the list.
class ForgetToggle extends StatefulWidget {
  const ForgetToggle({super.key, required this.word, required this.forgotten, this.color});
  final VocabWord word;
  final ForgottenWords forgotten;
  final Color? color; // defaults to the theme's plum

  @override
  State<ForgetToggle> createState() => _ForgetToggleState();
}

class _ForgetToggleState extends State<ForgetToggle> {
  var _on = false;

  @override
  void initState() {
    super.initState();
    widget.forgotten.load().then((cards) {
      if (mounted) setState(() => _on = cards[wordKey(widget.word)]?.onList ?? false);
    });
  }

  void _toggle() {
    setState(() => _on = !_on);
    _on ? widget.forgotten.mark(widget.word) : widget.forgotten.unmark(wordKey(widget.word));
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: _on ? 'Forgotten · tap to unmark' : 'Mark as forgotten',
    color: widget.color ?? AppColors.plum,
    icon: Icon(_on ? CupertinoIcons.bookmark_fill : CupertinoIcons.bookmark),
    onPressed: _toggle,
  );
}

/// A result page's words, each with its 🔖.
class ForgetList extends StatelessWidget {
  const ForgetList({super.key, required this.words, required this.forgotten});
  final List<VocabWord> words;
  final ForgottenWords forgotten;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Mark the words you still forget',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.ink),
          ),
          const SizedBox(height: 8),
          for (final w in words)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.8),
                borderRadius: const BorderRadius.all(Radius.circular(16)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          w.word,
                          locale: const Locale('ja'),
                          style: GoogleFonts.notoSerifJp(fontSize: 20, color: AppColors.ink),
                        ),
                        Text(
                          [if (w.reading != w.word) w.reading, w.meaning].where((s) => s.isNotEmpty).join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, color: AppColors.muted),
                        ),
                      ],
                    ),
                  ),
                  ForgetToggle(word: w, forgotten: forgotten),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
