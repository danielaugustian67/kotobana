import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kotobana/core/api/auth_api.dart';
import 'package:kotobana/features/notes/notes.dart';
import 'package:kotobana/features/vocab/vocab_progress.dart';
import 'package:uuid/uuid.dart';

/// Backend stand-in for /sync/user_notes.
class FakeSync {
  final pushed = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> pull = [];

  late final api = AuthApi(
    baseUrl: 'http://api',
    client: MockClient((req) async {
      expect(req.url.path, req.method == 'POST' ? '/rest/v1/rpc/sync_push_user_notes' : '/rest/v1/user_notes');
      if (req.method == 'POST') {
        pushed.addAll([for (final r in (jsonDecode(req.body) as Map)['rows'] as List) r as Map<String, dynamic>]);
        return http.Response('1', 200);
      }
      return http.Response.bytes(utf8.encode(jsonEncode(pull)), 200);
    }),
  );
}

const lesson = NoteTopic('vocab-n5-1', 'Vocabulary N5 · Lesson 1');

void main() {
  late DateTime now;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'T'});
    now = DateTime.utc(2026, 12, 6, 9);
  });

  Notes store({AuthApi? api}) => Notes(api: api, userId: 'u1', clock: () => now);

  test('topics are titled from the lesson kind', () {
    expect(NoteTopic.lesson('grammar-n4-3', 4, 3).title, 'Grammar N4 · Lesson 3');
    expect(NoteTopic.lesson('speaking-n5-2', 5, 2).title, 'Speaking N5 · Lesson 2');
    expect(NoteTopic.kanji('日'), const NoteTopic('kanji-日', 'Kanji 日'));
  });

  test('edit saves per topic; blank text removes; unchanged text writes nothing', () async {
    final n = store();
    await n.edit(lesson, 'は marks the topic');
    expect(await n.body(lesson.id), 'は marks the topic');
    expect(await n.body(NoteTopic.general.id), '');

    final saved = (await n.load())[lesson.id]!.updated;
    now = now.add(const Duration(minutes: 1));
    await n.edit(lesson, 'は marks the topic');
    expect((await n.load())[lesson.id]!.updated, saved);

    await n.edit(lesson, '  \n ');
    expect(await n.body(lesson.id), '');
    expect((await n.load())[lesson.id]!.live, isFalse);
  });

  test('notes are kept per account', () async {
    await store().edit(lesson, 'mine');
    expect(await Notes(userId: 'u2').body(lesson.id), '');
  });

  test('a note longer than the limit is cut', () async {
    final n = store();
    await n.edit(lesson, 'あ' * (maxNoteLength + 5));
    expect((await n.body(lesson.id)).length, maxNoteLength);
  });

  test('sync pushes the server row shape once', () async {
    final server = FakeSync();
    final n = store(api: server.api);
    await n.edit(lesson, 'first note');
    await n.sync();
    expect(server.pushed, [
      {
        'id': const Uuid().v5(appNamespace, 'note:vocab-n5-1'),
        'topic': 'vocab-n5-1',
        'title': 'Vocabulary N5 · Lesson 1',
        'body': 'first note',
        'created_at': '2026-12-06T09:00:00.000Z',
        'client_updated_at': '2026-12-06T09:00:00.000Z',
        'deleted_at': null,
      },
    ]);
    await n.sync();
    expect(server.pushed, hasLength(1));
  });

  test('sync takes a newer remote note and keeps a newer local one', () async {
    final server = FakeSync();
    final n = store(api: server.api);
    await n.edit(lesson, 'local, older');
    await n.edit(NoteTopic.general, 'local, newer');
    Map<String, dynamic> row(String topic, String body, String at) => {
      'topic': topic,
      'title': topic,
      'body': body,
      'created_at': at,
      'client_updated_at': at,
      'updated_at': at,
      'deleted_at': null,
    };
    server.pull = [
      row(lesson.id, 'from the other phone', '2026-12-06T10:00:00.000Z'),
      row('general', 'remote, older', '2026-12-06T08:00:00.000Z'),
    ];
    final notes = await n.sync();
    expect(notes[lesson.id]!.body, 'from the other phone');
    expect(notes['general']!.body, 'local, newer');
  });

  test('a corrupt store starts empty', () async {
    FlutterSecureStorage.setMockInitialValues({'notes:u1': '{not json'});
    expect(await store().load(), isEmpty);
  });
}
