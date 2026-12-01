import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kotobana/core/api/auth_api.dart';
import 'package:kotobana/features/profile/daily_stats.dart';

/// Backend stand-in for /sync/user_daily_stats.
class FakeSync {
  final pushed = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> pull = [];

  late final api = AuthApi(
    baseUrl: 'http://api',
    client: MockClient((req) async {
      expect(
        req.url.path,
        req.method == 'POST' ? '/rest/v1/rpc/sync_push_user_daily_stats' : '/rest/v1/user_daily_stats',
      );
      if (req.method == 'POST') {
        pushed.addAll([for (final r in (jsonDecode(req.body) as Map)['rows'] as List) r as Map<String, dynamic>]);
        return http.Response('1', 200);
      }
      final offset = int.parse(req.url.queryParameters['offset'] ?? '0');
      return http.Response.bytes(utf8.encode(jsonEncode(pull.skip(offset).take(1000).toList())), 200);
    }),
  );
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({'auth_token': 'T', 'device_id': 'dev-a'}));
  var now = DateTime(2026, 11, 29, 10);
  DailyStats store({AuthApi? api}) => DailyStats(api: api, clock: () => now);

  test('a lesson gives 10 XP; review answers count, each right one 1 XP', () async {
    final s = store();
    await s.lesson();
    await s.review(answered: 5, correct: 3);
    final day = (await s.load())['2026-11-29']!;
    expect((day.lessons, day.answered, day.correct, day.xp), (1, 5, 3, 13));
    expect(day.active, isTrue);
  });

  test('before 04:00 counts for the day before', () async {
    now = DateTime(2026, 11, 30, 2);
    final s = store();
    await s.lesson();
    expect((await s.load()).keys, ['2026-11-29']);
    now = DateTime(2026, 11, 29, 10);
  });

  test('a review with no right answer still makes the day active', () async {
    final s = store();
    await s.review(answered: 4, correct: 0);
    expect((await s.load())['2026-11-29']!.active, isTrue);
  });

  test('push sends this device row; pull adds other devices to the day totals', () async {
    final server = FakeSync();
    final s = store(api: server.api);
    await s.lesson();
    await s.sync();
    expect(server.pushed.single, {
      'date': '2026-11-29',
      'device_id': 'dev-a',
      'new_count': 1,
      'review_count': 0,
      'correct_count': 0,
      'study_ms': 0,
      'xp': 10,
      'client_updated_at': now.toUtc().toIso8601String(),
    });
    server.pushed.clear();
    final later = now.add(const Duration(hours: 1)).toUtc().toIso8601String();
    server.pull = [
      {
        'date': '2026-11-29',
        'device_id': 'dev-b',
        'new_count': 2,
        'review_count': 4,
        'correct_count': 4,
        'study_ms': 0,
        'xp': 24,
        'client_updated_at': later,
        'updated_at': later,
      },
      {
        'date': '2026-11-28',
        'device_id': 'dev-b',
        'new_count': 1,
        'review_count': 0,
        'correct_count': 0,
        'study_ms': 0,
        'xp': 10,
        'client_updated_at': later,
        'updated_at': later,
      },
    ];
    final days = await s.sync();
    expect(server.pushed, isEmpty, reason: 'nothing pending');
    expect((days['2026-11-29']!.lessons, days['2026-11-29']!.xp), (3, 34));
    expect(days['2026-11-28']!.xp, 10);
  });

  test('an older copy of this device row from the server does not undo a newer local one', () async {
    final server = FakeSync();
    final s = store(api: server.api);
    await s.lesson();
    await s.lesson();
    final old = now.subtract(const Duration(hours: 1)).toUtc().toIso8601String();
    server.pull = [
      {
        'date': '2026-11-29',
        'device_id': 'dev-a',
        'new_count': 1,
        'review_count': 0,
        'correct_count': 0,
        'study_ms': 0,
        'xp': 10,
        'client_updated_at': old,
        'updated_at': old,
      },
    ];
    expect((await s.sync())['2026-11-29']!.xp, 20);
  });

  test('a new install gets its own device id', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final s = store();
    await s.lesson();
    expect(await const FlutterSecureStorage().read(key: 'device_id'), isNotEmpty);
  });

  test('a corrupt store loads empty', () async {
    FlutterSecureStorage.setMockInitialValues({'daily_stats': '{oops'});
    expect(await store().load(), isEmpty);
  });

  test('levels: 0 XP is level 1; 100 XP level 2; 300 XP level 3', () {
    expect([levelOf(0), levelOf(99), levelOf(100), levelOf(299), levelOf(300), levelOf(1000)], [1, 1, 2, 2, 3, 5]);
    expect(xpForLevel(4), 600);
  });

  test('each gain is announced: XP, the streak on the first study of a day, a level reached', () async {
    final s = store();
    final gains = <XpGain>[];
    s.gains.listen(gains.add);
    now = DateTime(2026, 11, 28, 10);
    for (var i = 0; i < 5; i++) {
      await s.lesson();
    }
    now = DateTime(2026, 11, 29, 10);
    await s.lesson(); // 60 XP
    await s.review(answered: 40, correct: 40); // 100 XP: level 2
    await pumpEventQueue();
    expect(
      [for (final g in gains) (g.xp, g.today, g.streak, g.levelUp)],
      [
        (10, 10, 1, false),
        (10, 20, null, false),
        (10, 30, null, false),
        (10, 40, null, false),
        (10, 50, null, false),
        (10, 10, 2, false),
        (40, 50, null, true),
      ],
    );
    now = DateTime(2026, 11, 29, 10);
  });

  test('the daily goal is saved on the device; Regular (20 XP) until chosen', () async {
    expect(await DailyGoal.load(), DailyGoal.regular);
    await DailyGoal.serious.save();
    expect(await DailyGoal.load(), DailyGoal.serious);
    expect([for (final g in DailyGoal.values) g.xp], [10, 20, 40]);
  });
}
