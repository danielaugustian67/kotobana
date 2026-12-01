import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/profile/daily_stats.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kotobana/core/api/auth_api.dart';
import 'package:kotobana/features/vocab/vocab_progress.dart';

/// Backend stand-in for /sync/user_lesson_progress; [pull] pages are served by offset.
class FakeSync {
  final pushed = <Map<String, dynamic>>[];
  final pullQueries = <Map<String, String>>[];
  List<Map<String, dynamic>> pull = [];
  var failPush = false;
  var rejectPush = false;

  /// While set, pulls wait for it, so a test can act in the middle of a sync.
  Completer<void>? holdPull;

  late final api = AuthApi(
    baseUrl: 'http://api',
    client: MockClient((req) async {
      expect(req.headers['Authorization'], 'Bearer T');
      expect(
        req.url.path,
        req.method == 'POST' ? '/rest/v1/rpc/sync_push_user_lesson_progress' : '/rest/v1/user_lesson_progress',
      );
      if (req.method == 'POST') {
        if (failPush) return http.Response('{"code":"XX000","message":"boom"}', 500);
        if (rejectPush) return http.Response('{"code":"23514","message":"check violation"}', 400);
        pushed.addAll([for (final r in (jsonDecode(req.body) as Map)['rows'] as List) r as Map<String, dynamic>]);
        return http.Response('1', 200);
      }
      pullQueries.add(req.url.queryParameters);
      await holdPull?.future;
      final offset = int.parse(req.url.queryParameters['offset'] ?? '0');
      return http.Response(jsonEncode(pull.skip(offset).take(1000).toList()), 200);
    }),
  );
}

Map<String, dynamic> row(String lessonId, double score, String updatedAt) => {
  'lesson_id': lessonId,
  'status': 'done',
  'score': score,
  'completed_at': '2026-11-20T10:00:00+00:00',
  'client_updated_at': '2026-11-20T10:00:00+00:00',
  'updated_at': updatedAt,
};

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({'auth_token': 'T'}));

  test('row id is the old app\'s UUIDv5 of lesson:<id>', () {
    expect(lessonRowId('vocab-n5-l1'), '8441dd6f-f191-564b-b2b4-8ba47b020b56');
  });

  test('complete keeps the best score', () async {
    final p = VocabProgress();
    expect((await p.complete('vocab-n5-l1', 0.7))['vocab-n5-l1']!.score, 0.7);
    expect((await p.complete('vocab-n5-l1', 0.4))['vocab-n5-l1']!.score, 0.7);
    expect((await p.complete('vocab-n5-l1', 0.9))['vocab-n5-l1']!.score, 0.9);
    expect((await VocabProgress().load())['vocab-n5-l1']!.status, 'done');
  });

  test('sync pushes pending rows, then pulls and merges by the backend rule', () async {
    final s = FakeSync();
    final p = VocabProgress(api: s.api);
    await p.complete('vocab-n5-l1', 0.8);
    s.pull = [row('vocab-n5-l1', 0.5, '2026-11-21T06:00:00+00:00'), row('vocab-n5-l2', 1, '2026-11-21T06:10:00+00:00')];

    final merged = await p.sync();
    expect(s.pushed.single, {
      'id': lessonRowId('vocab-n5-l1'),
      'lesson_id': 'vocab-n5-l1',
      'status': 'done',
      'score': 0.8,
      'completed_at': isA<String>(),
      'client_updated_at': isA<String>(),
    });
    expect(merged['vocab-n5-l1']!.score, 0.8, reason: 'lower remote score never wins');
    expect(merged['vocab-n5-l2']!.score, 1);
    expect(s.pullQueries.single.containsKey('updated_at'), isFalse);

    await p.sync();
    expect(s.pushed, hasLength(1), reason: 'nothing pending any more');
    expect(
      DateTime.parse(s.pullQueries.last['updated_at']!.substring('gt.'.length)),
      DateTime.utc(2026, 11, 21, 6, 5),
      reason: 'newest minus 5 min',
    );
  });

  test('pull follows offset while pages are full', () async {
    final s = FakeSync()..pull = [for (var i = 0; i < 1001; i++) row('vocab-n1-l$i', 1, '2026-11-21T06:00:00+00:00')];
    expect(await VocabProgress(api: s.api).sync(), hasLength(1001));
    expect(s.pullQueries.map((q) => q['offset']), ['0', '1000']);
  });

  test('a failed push stays pending across restarts', () async {
    final s = FakeSync()..failPush = true;
    await VocabProgress(api: s.api).complete('vocab-n5-l3', 1);
    await VocabProgress(api: s.api).sync();
    expect(s.pushed, isEmpty);

    s.failPush = false;
    await VocabProgress(api: s.api).sync();
    expect(s.pushed.single['lesson_id'], 'vocab-n5-l3');
  });

  test('a lesson finished during a sync is kept and stays pending', () async {
    final s = FakeSync()..holdPull = Completer();
    final syncing = VocabProgress(api: s.api).sync();
    await pumpEventQueue();
    expect(s.pullQueries, hasLength(1), reason: 'the sync is waiting on its pull');

    s.failPush = true; // the next sync cannot deliver it either
    await VocabProgress(api: s.api).complete('vocab-n5-l4', 1);
    s.holdPull!.complete();
    await syncing;

    expect((await VocabProgress().load())['vocab-n5-l4']?.score, 1, reason: 'the old sync must not write over it');
    s
      ..failPush = false
      ..holdPull = null;
    await VocabProgress(api: s.api).sync();
    expect(s.pushed.single['lesson_id'], 'vocab-n5-l4');
  });

  test('a push the server rejects is set aside and pulls keep working', () async {
    final s = FakeSync()..rejectPush = true;
    await VocabProgress(api: s.api).complete('vocab-n5-l1', 1);
    s.pull = [row('vocab-n5-l2', 1, '2026-11-21T06:00:00+00:00')];
    expect((await VocabProgress(api: s.api).sync()).keys, containsAll(['vocab-n5-l1', 'vocab-n5-l2']));

    s.rejectPush = false;
    await VocabProgress(api: s.api).sync();
    expect(s.pushed, isEmpty, reason: 'a rejected row is not retried forever');
  });

  test('each account keeps its own progress', () async {
    await VocabProgress(userId: 'user-a').complete('vocab-n5-l1', 1);
    expect(await VocabProgress(userId: 'user-b').load(), isEmpty);
    expect((await VocabProgress(userId: 'user-a').load()).keys, ['vocab-n5-l1']);
  });

  test('grammar and vocabulary progress never mix', () async {
    FlutterSecureStorage.setMockInitialValues({});
    await VocabProgress(kind: 'grammar').complete('grammar-n5-l1', 1);
    expect(await VocabProgress().load(), isEmpty);
    expect((await VocabProgress(kind: 'grammar').load()).keys, ['grammar-n5-l1']);
    expect((await const FlutterSecureStorage().readAll()).keys, ['grammar_progress']);
  });

  test('each kind pulls only its own rows', () async {
    final s = FakeSync()
      ..pull = [
        row('vocab-n5-l1', 1, '2026-11-21T06:00:00+00:00'),
        row('grammar-n5-l1', 1, '2026-11-21T06:00:00+00:00'),
      ];
    expect((await VocabProgress(api: s.api, kind: 'grammar').sync()).keys, ['grammar-n5-l1']);
    expect((await VocabProgress(api: s.api).sync()).keys, ['vocab-n5-l1']);
  });

  test('without a session sync makes no request', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final p = VocabProgress(
      api: AuthApi(baseUrl: 'http://api', client: MockClient((_) => fail('no request'))),
    );
    await p.complete('vocab-n5-l1', 1);
    expect((await p.sync()).keys, ['vocab-n5-l1']);
  });

  test('corrupt stored progress loads as empty', () async {
    FlutterSecureStorage.setMockInitialValues({'vocab_progress': '{not json'});
    expect(await VocabProgress().load(), isEmpty);
  });

  test('every finished lesson, again or not, goes to DailyStats', () async {
    final stats = DailyStats();
    final p = VocabProgress(stats: stats);
    await p.complete('n5-1', 1);
    await p.complete('n5-1', 0.5);
    final day = (await stats.load()).values.single;
    expect((day.lessons, day.xp), (2, 2 * lessonXp));
  });
}
