import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// A "Hint" button that opens [hint] in place. Key it by its question so the next question starts folded.
class HintButton extends StatefulWidget {
  const HintButton(this.hint, {super.key, required this.color});
  final String hint;
  final Color color;

  @override
  State<HintButton> createState() => _HintButtonState();
}

class _HintButtonState extends State<HintButton> {
  var _open = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.color;
    if (!_open) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => setState(() => _open = true),
          style: TextButton.styleFrom(foregroundColor: color),
          icon: const Icon(CupertinoIcons.lightbulb, size: 18),
          label: const Text('Hint'),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: const BorderRadius.all(Radius.circular(16)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(CupertinoIcons.lightbulb_fill, size: 18, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              widget.hint,
              locale: const Locale('ja'), // Japanese words in it get Japanese glyphs
              style: const TextStyle(fontSize: 14.5, height: 1.35, color: AppColors.ink),
            ),
          ),
        ],
      ),
    );
  }
}
