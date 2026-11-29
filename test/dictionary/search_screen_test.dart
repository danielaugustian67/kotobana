import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:kotobana/features/dictionary/collection.dart';
import 'package:kotobana/features/dictionary/dictionary_db.dart';
import 'package:kotobana/features/dictionary/search_history.dart';
import 'package:kotobana/features/dictionary/search_screen.dart';
import 'package:kotobana/features/dictionary/word_detail_screen.dart';
import 'package:kotobana/features/review/forgotten_words.dart';

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('SearchHistory', () {
    test('newest first, re-adding moves to the front', () async {
      final h = SearchHistory();
      await h.add(1);
      await h.add(2);
      await h.add(1);
      expect(await h.load(), [1, 2]);
      await h.clear();
      expect(await h.load(), isEmpty);
    });

    test('keeps 50', () async {
      final h = SearchHistory();
      for (var i = 0; i < 51; i++) {
        await h.add(i);
      }
      final ids = await h.load();
      expect(ids.length, 50);
      expect(ids.first, 50);
      expect(ids, isNot(contains(0)));
    });

    test('each account on the phone has its own', () async {
      await SearchHistory(userId: 'a').add(1);
      await SearchHistory(userId: 'b').add(2);
      expect(await SearchHistory(userId: 'a').load(), [1]);
      expect(await SearchHistory(userId: 'b').load(), [2]);
    });
  });

  const dbPath = 'tool/dictionary/output/dictionary.db';
  final skip = !File(dbPath).existsSync(); // dictionary.db not built
  late DictionaryDb db;
  setUpAll(() {
    if (!skip) db = DictionaryDb.open(dbPath);
  });
  tearDownAll(() {
    if (!skip) db.close();
  });

  Future<SearchHistory> open(WidgetTester tester, {List<int> history = const []}) async {
    final h = SearchHistory();
    for (final id in history.reversed) {
      await h.add(id);
    }
    await tester.pumpWidget(
      MaterialApp(
        home: SearchScreen(db: db, history: h, forgotten: ForgottenWords(), collection: Collection()),
      ),
    );
    await tester.pumpAndSettle();
    return h;
  }

  testWidgets('an empty box shows history, newest first, and Clear empties it', (tester) async {
    final taberu = db.idOf('食べる', 'たべる')!, nomu = db.idOf('飲む', 'のむ')!;
    final h = await open(tester, history: [nomu, taberu]);
    expect(tester.getTopLeft(find.text('飲む')).dy, lessThan(tester.getTopLeft(find.text('食べる')).dy));
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(find.text('食べる'), findsNothing);
    expect(await h.load(), isEmpty);
  }, skip: skip);

  testWidgets('typing taberu lists 食べる; opening it shows the word and records it', (tester) async {
    final h = await open(tester);
    await tester.enterText(find.byType(TextField), 'taberu');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('食べる'), findsWidgets);
    await tester.tap(find.text('食べる').first);
    await tester.pumpAndSettle();
    expect(find.byType(WordDetailScreen), findsOneWidget);
    expect(await h.load(), [db.idOf('食べる', 'たべる')]);
  }, skip: skip);

  testWidgets('a query with no match says so', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'zzqqxx');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('No words found.'), findsOneWidget);
  }, skip: skip);
}
