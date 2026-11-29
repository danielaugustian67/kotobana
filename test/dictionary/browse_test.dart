import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kotobana/features/dictionary/browse_screens.dart';
import 'package:kotobana/features/dictionary/collection.dart';
import 'package:kotobana/features/dictionary/dictionary_db.dart';
import 'package:kotobana/features/review/forgotten_words.dart';
import 'package:kotobana/features/vocab/vocab_data.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  const dbPath = 'tool/dictionary/output/dictionary.db';
  final skip = !File(dbPath).existsSync(); // dictionary.db not built
  late DictionaryDb db;
  setUpAll(() {
    if (!skip) db = DictionaryDb.open(dbPath);
  });
  tearDownAll(() {
    if (!skip) db.close();
  });
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  testWidgets('a topic word the dictionary lacks shows as a plain row', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: TopicWordsScreen(
          db: db,
          title: 'Introduce yourself',
          words: const [VocabWord('食べる', 'たべる', 5, 'to eat'), VocabWord('ぬぬぬ', 'ぬぬぬ', 5, 'not a word')],
          forgotten: ForgottenWords(),
          collection: Collection(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Introduce yourself'), findsOneWidget);
    expect(find.text('ぬぬぬ'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.chevron_right), findsOneWidget, reason: 'only 食べる opens');
  }, skip: skip);

  testWidgets('a level list pages through every word of the level', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: LevelWordsScreen(db: db, level: 5, forgotten: ForgottenWords(), collection: Collection()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('N5 words'), findsOneWidget);
    expect(find.textContaining('${db.levelCount(5)} words'), findsOneWidget);
    await tester.fling(find.byType(ListView), const Offset(0, -20000), 5000);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }, skip: skip);
}
