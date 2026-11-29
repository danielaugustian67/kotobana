import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../review/forgotten_words.dart';
import 'collection.dart';
import 'dictionary_db.dart';
import 'search_screen.dart' show WordRow;
import 'word_detail_screen.dart';

/// The ☆ Collection, newest first; each word opens its page.
class CollectionScreen extends StatefulWidget {
  const CollectionScreen({
    super.key,
    required this.db,
    required this.collection,
    required this.forgotten,
    this.kanjiLevels = const {},
  });
  final DictionaryDb db;
  final Collection collection;
  final ForgottenWords forgotten;
  final Map<String, int> kanjiLevels;

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  List<SavedWord>? _words;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final words = (await widget.collection.load()).values.where((w) => w.saved).toList()
      ..sort((a, b) => b.updated.compareTo(a.updated));
    if (mounted) setState(() => _words = words);
  }

  @override
  Widget build(BuildContext context) {
    final words = _words;
    return Scaffold(
      backgroundColor: AppColors.mistTop,
      appBar: AppBar(
        backgroundColor: AppColors.mistTop,
        surfaceTintColor: Colors.transparent,
        foregroundColor: AppColors.ink,
        title: const Text('Collection'),
      ),
      body: words == null
          ? const SizedBox.shrink()
          : words.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Tap ☆ on a word to keep it here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 16, color: AppColors.muted),
                ),
              ),
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(16, 4, 16, 24 + MediaQuery.paddingOf(context).bottom),
              children: [
                for (final w in words)
                  WordRow(
                    headword: w.headword,
                    kana: w.kana,
                    gloss: w.gloss,
                    onTap: () async {
                      await openWord(
                        context,
                        db: widget.db,
                        wordId: w.wordId,
                        forgotten: widget.forgotten,
                        collection: widget.collection,
                        kanjiLevels: widget.kanjiLevels,
                      );
                      _load();
                    },
                  ),
              ],
            ),
    );
  }
}
