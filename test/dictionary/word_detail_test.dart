import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kotobana/features/dictionary/collection.dart';
import 'package:kotobana/features/dictionary/dictionary_db.dart';
import 'package:kotobana/features/dictionary/word_detail_screen.dart';
import 'package:kotobana/features/review/forgotten_words.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  const dbPath = 'tool/dictionary/output/dictionary.db';
  final available = File(dbPath).existsSync();
  final skip = !available; // dictionary.db not built
  late DictionaryDb db;
  setUpAll(() {
    if (available) db = DictionaryDb.open(dbPath);
  });
  tearDownAll(() {
    if (available) db.close();
  });

  late ForgottenWords forgotten;
  late Collection collection;
  late List<String> spoken;

  Future<void> open(WidgetTester tester, int id) async {
    FlutterSecureStorage.setMockInitialValues({});
    forgotten = ForgottenWords();
    collection = Collection();
    spoken = [];
    await tester.pumpWidget(
      MaterialApp(
        home: WordDetailScreen(
          db: db,
          wordId: id,
          forgotten: forgotten,
          collection: collection,
          kanjiLevels: const {'食': 5},
          speak: spoken.add,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('食べる shows its reading, level, senses, conjugation and kanji', (tester) async {
    await open(tester, db.idOf('食べる', 'たべる')!);
    expect(find.text('食べる'), findsOneWidget);
    expect(find.text('たべる'), findsOneWidget);
    expect(find.text('N5'), findsWidgets);
    expect(find.text('Common'), findsOneWidget);
    // The word class shows once, in the first sense's heading.
    expect(find.textContaining('Ichidan verb'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('Conjugation'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('食べます'), 200);
    expect(find.text('食べます'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Kanji in this word'), 200);
    expect(find.text('食'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Other forms'), -200);
  }, skip: skip);

  testWidgets('🔊 speaks the kana; ☆ saves and removes; 🔖 marks the first sense', (tester) async {
    await open(tester, db.idOf('食べる', 'たべる')!);
    await tester.tap(find.byTooltip('Listen'));
    expect(spoken, ['たべる']);

    await tester.tap(find.byTooltip('Save to Collection'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Saved · tap to remove'), findsOneWidget);
    expect((await collection.load()).values.single.saved, isTrue);
    await tester.tap(find.byTooltip('Saved · tap to remove'));
    await tester.pumpAndSettle();
    expect((await collection.load()).values.single.saved, isFalse);

    await tester.tap(find.byTooltip('Mark as forgotten'));
    await tester.pumpAndSettle();
    final card = (await forgotten.load())['食べる|たべる']!;
    expect(card.onList, isTrue);
    expect(card.meaning, db.entry(db.idOf('食べる', 'たべる')!)!.senses.first.gloss);
  }, skip: skip);

  testWidgets('a kana-only word without level or conjugation hides those sections', (tester) async {
    await open(tester, db.idOf('いらっしゃいませ', 'いらっしゃいませ')!);
    expect(tester.takeException(), isNull);
    expect(find.text('いらっしゃいませ'), findsOneWidget);
    expect(find.text('Conjugation'), findsNothing);
    expect(find.text('Kanji in this word'), findsNothing);
    expect(find.textContaining(RegExp(r'^N[1-5]$')), findsNothing);
  }, skip: skip);

  testWidgets('long-press on the headword copies it', (tester) async {
    final copied = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied.add((call.arguments as Map)['text'] as String);
      return null;
    });
    await open(tester, db.idOf('食べる', 'たべる')!);
    await tester.longPress(find.text('食べる'));
    await tester.pumpAndSettle();
    expect(copied, ['食べる']);
  }, skip: skip);
}
