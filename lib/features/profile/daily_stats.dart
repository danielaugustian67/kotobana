import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/auth_api.dart';
import '../../core/study_day.dart';
import 'streak.dart';

/// XP for a finished lesson; a right answer in Review gives 1.
const lessonXp = 10;

/// Level reached with [xp]: level L starts at 50·L·(L−1) XP (100, 300, 600, 1000…).
int levelOf(int xp) => ((1 + math.sqrt(1 + 8 * xp / 100)) / 2).floor();

/// Total XP at which [level] starts.
int xpForLevel(int level) => 50 * level * (level - 1);

/// How much XP a day is the goal; once reached, that day's reminder is dropped.
/// shortcut: kept on this device only, not synced; move it to the account when settings sync.
enum DailyGoal {
  relaxed('Relaxed', 10),
  regular('Regular', 20),
  serious('Serious', 40);

  const DailyGoal(this.label, this.xp);
  final String label;
  final int xp;
  static const _key = 'daily_goal';

  static Future<DailyGoal> load({FlutterSecureStorage? storage}) async {
    final name = await (storage ?? const FlutterSecureStorage()).read(key: _key);
    return values.asNameMap()[name] ?? regular;
  }

  Future<void> save({FlutterSecureStorage? storage}) =>
      (storage ?? const FlutterSecureStorage()).write(key: _key, value: name);
}

/// XP just earned, for the toast and the level-up celebration.
class XpGain {
  const XpGain({required this.xp, required this.total, required this.today, this.streak});
  final int xp;

  /// All XP and today's XP, this gain included.
  final int total, today;

  /// On the day's first study: the streak it makes.
  final int? streak;

  bool get levelUp => levelOf(total) > levelOf(total - xp);
}

/// One day's activity on one device, as a row of the server's user_daily_stats.
class DayRow {
  DayRow(this.date, this.device, this.updated, {this.lessons = 0, this.answered = 0, this.correct = 0, this.xp = 0});
  final String date, device;
  DateTime updated;

  /// Lessons finished (new_count), Review questions answered (review_count) and answered right (correct_count).
  int lessons, answered, correct, xp;

  Map<String, dynamic> toJson() => {
    'date': date,
    'device_id': device,
    'new_count': lessons,
    'review_count': answered,
    'correct_count': correct,
    'study_ms': 0,
    'xp': xp,
    'client_updated_at': updated.toUtc().toIso8601String(),
  };

  static DayRow fromJson(Map<String, dynamic> j) => DayRow(
    // The server may send a full timestamp for a date column.
    (j['date'] as String).substring(0, 10),
    j['device_id'] as String,
    DateTime.parse(j['client_updated_at'] as String),
    lessons: j['new_count'] as int,
    answered: j['review_count'] as int,
    correct: j['correct_count'] as int,
    xp: j['xp'] as int,
  );
}

/// A day's activity summed over every device.
class DayTotals {
  const DayTotals({this.lessons = 0, this.answered = 0, this.correct = 0, this.xp = 0});
  final int lessons, answered, correct, xp;

  /// Any lesson or Review practice: the day gets a stamp and keeps the streak.
  bool get active => lessons > 0 || answered > 0;

  DayTotals operator +(DayRow r) => DayTotals(
    lessons: lessons + r.lessons,
    answered: answered + r.answered,
    correct: correct + r.correct,
    xp: xp + r.xp,
  );
}

/// Study activity per day, per account, synced to /sync/user_daily_stats when signed in. This device writes only
/// its own rows (keyed by date and device id), so other devices' days are added, never overwritten.
/// One instance is shared from Home, so its writes run one at a time.
class DailyStats {
  DailyStats({FlutterSecureStorage? storage, this.api, String? userId, DateTime Function()? clock})
    : _store = storage ?? const FlutterSecureStorage(),
      _key = userId == null ? 'daily_stats' : 'daily_stats:$userId',
      _clock = clock ?? DateTime.now;
  final FlutterSecureStorage _store;
  final AuthApi? api;
  final String _key;
  final DateTime Function() _clock;
  static const _table = '/sync/user_daily_stats';

  Future<void> _queue = Future.value();
  String? _device;
  final _gains = StreamController<XpGain>.broadcast();

  /// Every lesson and practice recorded here, as it is recorded.
  Stream<XpGain> get gains => _gains.stream;

  /// This install's id; every account on the phone shares it.
  Future<String> _deviceId() async {
    if (_device case final d?) return d;
    var id = await _store.read(key: 'device_id');
    if (id == null || id.isEmpty) {
      id = const Uuid().v4();
      await _store.write(key: 'device_id', value: id);
    }
    return _device = id;
  }

  Future<Map<String, DayTotals>> _update(void Function(_State s, String device) change) {
    final run = _queue.then((_) async {
      final device = await _deviceId();
      final s = await _read();
      change(s, device);
      await _write(s);
      return _totals(s);
    });
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<void> _add({int lessons = 0, int answered = 0, int correct = 0, int xp = 0}) async {
    final now = _clock();
    final date = studyDate(now);
    var first = false;
    final days = await _update((s, device) {
      first = !(_totals(s)[date]?.active ?? false);
      final r = s.rows['$date|$device'] ??= DayRow(date, device, now);
      r
        ..lessons += lessons
        ..answered += answered
        ..correct += correct
        ..xp += xp
        ..updated = now;
      s.pending.add('$date|$device');
    });
    final active = {
      for (final MapEntry(:key, :value) in days.entries)
        if (value.active) key,
    };
    _gains.add(
      XpGain(
        xp: xp,
        total: days.values.fold(0, (a, d) => a + d.xp),
        today: days[date]!.xp,
        streak: first ? Streak.compute(active, const {}, date).current : null,
      ),
    );
  }

  /// A finished lesson, any kind, first time or again.
  Future<void> lesson() => _add(lessons: 1, xp: lessonXp);

  /// A Review practice of [answered] questions, [correct] of them right.
  Future<void> review({required int answered, required int correct}) =>
      _add(answered: answered, correct: correct, xp: correct);

  /// Totals per study date (`yyyy-MM-dd`) over every device; after any queued write.
  Future<Map<String, DayTotals>> load() => _queue.then((_) => _read()).then(_totals);

  static Map<String, DayTotals> _totals(_State s) {
    final days = <String, DayTotals>{};
    for (final r in s.rows.values) {
      days[r.date] = (days[r.date] ?? const DayTotals()) + r;
    }
    return days;
  }

  /// Pushes this device's pending days, then pulls newer rows. Offline or signed out: the local days, pending kept.
  Future<Map<String, DayTotals>> sync() async {
    final start = await _read();
    final api = this.api;
    if (api == null) return _totals(start);

    final sent = {for (final k in start.pending) k: ?start.rows[k]};
    if (sent.isNotEmpty) {
      try {
        await api.request(
          'POST',
          _table,
          json: {
            'rows': [for (final r in sent.values) r.toJson()],
          },
        );
      } on AuthException catch (e) {
        // As in ForgottenWords.sync: retry on network/server trouble; a rejected row stops blocking later syncs.
        if (const {'network', 'internal', 'unauthorized'}.contains(e.code)) sent.clear();
      }
      await _update((s, _) => s.pending.removeWhere((k) => sent[k]?.updated == s.rows[k]?.updated));
    }

    final pulled = <Map<String, dynamic>>[];
    try {
      for (var offset = 0; ; offset += 1000) {
        final q = {
          'limit': '1000',
          'offset': '$offset',
          if (start.since case final since?) 'since': since.subtract(const Duration(minutes: 5)).toIso8601String(),
        };
        final rows = await api.request('GET', '$_table?${Uri(queryParameters: q).query}') as List;
        pulled.addAll(rows.cast<Map<String, dynamic>>());
        if (rows.length < 1000) break;
      }
    } on AuthException {
      return load();
    }
    return _update((s, _) {
      for (final j in pulled) {
        final updated = DateTime.parse(j['updated_at'] as String);
        if (s.since == null || updated.isAfter(s.since!)) s.since = updated;
        final remote = DayRow.fromJson(j);
        final key = '${remote.date}|${remote.device}';
        if (s.rows[key] case final local? when !remote.updated.isAfter(local.updated)) continue;
        s.rows[key] = remote;
        s.pending.remove(key);
      }
    });
  }

  Future<_State> _read() async {
    try {
      final j = jsonDecode(await _store.read(key: _key) ?? '{}') as Map<String, dynamic>;
      final rows = [for (final r in (j['rows'] ?? const []) as List) DayRow.fromJson(r as Map<String, dynamic>)];
      return _State(
        {for (final r in rows) '${r.date}|${r.device}': r},
        {...((j['pending'] ?? []) as List).cast<String>()},
        j['since'] == null ? null : DateTime.parse(j['since'] as String),
      );
    } on Object {
      return _State({}, {}, null); // corrupt: start over rather than break the page
    }
  }

  Future<void> _write(_State s) => _store.write(
    key: _key,
    value: jsonEncode({
      'rows': [for (final r in s.rows.values) r.toJson()],
      'pending': [...s.pending],
      'since': s.since?.toIso8601String(),
    }),
  );
}

class _State {
  _State(this.rows, this.pending, this.since);
  final Map<String, DayRow> rows;
  final Set<String> pending;
  DateTime? since;
}
