import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kotobana/core/api/auth_api.dart';
import 'package:kotobana/features/dictionary/collection.dart';
import 'package:kotobana/features/dictionary/dictionary_db.dart';
import 'package:kotobana/features/vocab/vocab_progress.dart';
import 'package:uuid/uuid.dart';

/// Backend stand-in for /sync/user_bookmarks; serves bytes with no charset, like the real server.
class FakeSync {
  final pushed = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> pull = [];

  late final api = AuthApi(
    baseUrl: 'http://api',
    client: MockClient((req) async {
      expect(req.url.path, req.method == 'POST' ? '/rest/v1/rpc/sync_push_user_bookmarks' : '/rest/v1/user_bookmarks');
      if (req.method == 'POST') {
        pushed.addAll([for (final r in (jsonDecode(req.body) as Map)['rows'] as List) r as Map<String, dynamic>]);
        return http.Response('1', 200);
      }
      final offset = int.parse(req.url.queryParameters['offset'] ?? '0');
      return http.Response.bytes(utf8.encode(jsonEncode(pull.skip(offset).take(1000).toList())), 200);
    }),
  );
}

const taberu = WordBrief(id: 1358280, kanji: '食べる', kana: 'たべる', romaji: 'taberu', jlpt: 5, gloss: 'to eat');

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({'auth_token': 'T'}));
  var now = DateTime(2026, 11, 29, 10);
  Collection store({AuthApi? api}) => Collection(api: api, clock: () => now);

  test('save then load', () async {
    final c = store();
    await c.save(taberu);
    await c.save(taberu);
    final words = await c.load();
    expect(words.keys, [taberu.id]);
    expect((words[taberu.id]!.headword, words[taberu.id]!.kana, words[taberu.id]!.gloss), ('食べる', 'たべる', 'to eat'));
    expect(words[taberu.id]!.saved, isTrue);
  });

  test('remove keeps a tombstone', () async {
    final c = store();
    await c.save(taberu);
    await c.remove(taberu.id);
    final w = (await c.load())[taberu.id]!;
    expect(w.saved, isFalse);
    expect(w.removed!.isAtSameMomentAs(now), isTrue);
  });

  test('push sends the server row', () async {
    final server = FakeSync();
    final c = store(api: server.api);
    await c.save(taberu);
    await c.sync();
    expect(server.pushed.single, {
      'id': const Uuid().v5(appNamespace, 'bookmark:${taberu.id}'),
      'word_id': taberu.id,
      'label_snapshot': '食べる|たべる|to eat',
      'created_at': now.toUtc().toIso8601String(),
      'client_updated_at': now.toUtc().toIso8601String(),
      'deleted_at': null,
    });
    server.pushed.clear();
    await c.sync();
    expect(server.pushed, isEmpty, reason: 'nothing pending');
  });

  test('pull takes the later edit and applies remote deletes', () async {
    final server = FakeSync();
    final c = store(api: server.api);
    await c.save(taberu);
    await c.sync();
    Map<String, dynamic> row(int id, String label, DateTime at, {DateTime? deleted}) => {
      'id': const Uuid().v5(appNamespace, 'bookmark:$id'),
      'word_id': id,
      'label_snapshot': label,
      'created_at': at.toUtc().toIso8601String(),
      'client_updated_at': at.toUtc().toIso8601String(),
      'deleted_at': deleted?.toUtc().toIso8601String(),
      'updated_at': at.toUtc().toIso8601String(),
    };
    final later = now.add(const Duration(hours: 1));
    server.pull = [
      row(taberu.id, '食べる|たべる|to eat', later, deleted: later),
      row(1, '猫|ねこ|cat', later),
      row(2, 'old|old|older', now.subtract(const Duration(days: 1))),
    ];
    final words = await c.sync();
    expect(words[taberu.id]!.saved, isFalse);
    expect((words[1]!.headword, words[1]!.kana, words[1]!.gloss, words[1]!.saved), ('猫', 'ねこ', 'cat', true));
    expect(words[2]!.saved, isTrue);
  });

  test('a label longer than 1024 bytes is clipped', () async {
    final server = FakeSync();
    final c = store(api: server.api);
    await c.save(WordBrief(id: 9, kanji: null, kana: 'ながい', romaji: 'nagai', jlpt: null, gloss: 'x' * 2000));
    await c.sync();
    expect(utf8.encode(server.pushed.single['label_snapshot'] as String).length, lessThanOrEqualTo(1024));
  });

  test('a corrupt store loads empty', () async {
    FlutterSecureStorage.setMockInitialValues({'collection': '{not json'});
    expect(await store().load(), isEmpty);
  });
}
