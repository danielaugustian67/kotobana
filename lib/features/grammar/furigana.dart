import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import 'grammar_data.dart';

/// Japanese text with its hiragana above every kanji. With [chunked], breaks only between the `/` chunks of an
/// example sentence; otherwise between space-separated words.
class Furigana extends StatelessWidget {
  const Furigana(
    this.marked, {
    super.key,
    this.fontSize = 20,
    this.color,
    this.chunked = false,
    this.center = false,
    this.ruby = true,
  });
  final String marked;
  final double fontSize;
  final Color? color;
  final bool chunked;
  final bool center;

  /// False hides the hiragana, for reading practice.
  final bool ruby;

  @override
  Widget build(BuildContext context) {
    final pieces = chunked ? chunkTextsOf(marked) : marked.split(' ').where((p) => p.isNotEmpty).toList();
    final ink = color ?? AppColors.ink;
    return Wrap(
      alignment: center ? WrapAlignment.center : WrapAlignment.start,
      spacing: chunked ? 2 : fontSize * 0.3,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        for (final piece in pieces)
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final r in rubiesOf(piece))
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (r.reading case final reading? when ruby)
                      Text(
                        reading,
                        locale: const Locale('ja'),
                        style: TextStyle(fontSize: fontSize * 0.5, height: 1.1, color: AppColors.plumMid),
                      ),
                    Text(
                      r.text,
                      locale: const Locale('ja'),
                      style: TextStyle(fontSize: fontSize, height: 1.25, fontWeight: FontWeight.w500, color: ink),
                    ),
                  ],
                ),
            ],
          ),
      ],
    );
  }
}

/// For English text that quotes Japanese: `{前|まえ}に` → `前（まえ）に`, so a kanji is never shown alone.
String inlineReadings(String marked) =>
    rubiesOf(marked).map((r) => r.reading == null ? r.text : '${r.text}（${r.reading}）').join();
