import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import 'pressable.dart';

/// Goes back one card or question, beside a lesson's main button. An answered question stays locked.
class LessonBackButton extends StatelessWidget {
  const LessonBackButton({super.key, required this.color, required this.onPressed});
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 10),
    child: IconButton.outlined(
      tooltip: 'Previous',
      constraints: BoxConstraints.tight(const Size.square(54)),
      style: IconButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withValues(alpha: 0.5), width: 1.5),
      ),
      icon: const Icon(CupertinoIcons.chevron_left),
      onPressed: withHaptic(onPressed),
    ),
  );
}
