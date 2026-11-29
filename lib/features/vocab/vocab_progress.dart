import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/auth_api.dart';
import '../profile/daily_stats.dart';

/// Namespace of the old app's UUIDv5 ids (Previous-app/lib/core/ids.dart); never change it.
const appNamespace = '6f1c2b8e-4a7d-5c3e-9b21-0d4e8f7a6c51';

/// Same id for a lesson on every device, so `unique (user_id, lesson_id)` never clashes on the server.
String lessonRowId(String lessonId) => const Uuid().v5(appNamespace, 'lesson:$lessonId');

class LessonResult {
  const LessonResult(this.status, this.score, this.completedAt, this.updatedAt);
  final String status;

  /// Correct answers / questions, 0–1.
  final double? score;
  final DateTime? completedAt;

  /// client_updated_at.
  final DateTime updatedAt;

  static int _rank(String s) => switch (s) {
    'done' => 2,
    'in_progress' => 1,
    _ => 0,
  };

  /// The backend's conflict rule: status, then score, then client_updated_at.
  bool beats(LessonResult o) {
    final c = [
      _rank(status) - _rank(o.status),
      (score ?? -1).compareTo(o.score ?? -1),
      updatedAt.compareTo(o.updatedAt),
    ];
    return c.firstWhere((x) => x != 0, orElse: () => 0) > 0;
  }

  Map<String, Object?> toJson() => {
    'status': status,
    'score': score,
    'completed_at': completedAt?.toIso8601String(),
    'client_updated_at': updatedAt.toIso8601String(),
  };

  static LessonResult fromJson(Map<String, dynamic> j) => LessonResult(
    j['status'] as String,
    (j['score'] as num?)?.toDouble(),
    j['completed_at'] == null ? null : DateTime.parse(j['completed_at'] as String),
    DateTime.parse(j['client_updated_at'] as String),
  );
}

/// Lesson results of one [kind] ('vocab', 'grammar') on the device, per account, synced to
/// /sync/user_lesson_progress when signed in. Each kind has its own storage and pulls only its own lesson ids.
class VocabProgress {
  VocabProgress({FlutterSecureStorage? storage, this.api, String? userId, this.kind = 'vocab', this.stats})
    : _store = storage ?? const FlutterSecureStorage(),
      _key = userId == null ? '${kind}_progress' : '${kind}_progress:$userId';
  final FlutterSecureStorage _store;
  final AuthApi? api;
  final String kind;

  /// Gets every finished lesson, for XP and the streak.
  final DailyStats? stats;
  final String _key;
  static const _table = '/sync/user_lesson_progress';

  /// Shared by every instance, so read-modify-writes of the stored state never overlap.
  static Future<void> _queue = Future.value();

  Future<Map<String, LessonResult>> _update(void Function(_State s) change) {
    final run = _queue.then((_) async {
      final s = await _read();
      change(s);
      await _write(s);
      return s.lessons;
    });
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }

  Future<Map<String, LessonResult>> load() async => (await _read()).lessons;

  /// Records a finished lesson; a lower score than the best one changes nothing.
  Future<Map<String, LessonResult>> complete(String lessonId, double score) async {
    final now = DateTime.now().toUtc();
    final result = LessonResult('done', score, now, now);
    final lessons = await _update((s) {
      final old = s.lessons[lessonId];
      if (old == null || result.beats(old)) {
        s.lessons[lessonId] = result;
        s.pending.add(lessonId);
      }
    });
    await stats?.lesson(); // a lesson done again counts too: it is still study
    return lessons;
  }

  /// Pushes pending results, then pulls newer ones. Offline or signed out: local results, pending kept.
  /// Network calls run outside [_update], so a lesson finished meanwhile is never written over.
  Future<Map<String, LessonResult>> sync() async {
    final start = await _read();
    final api = this.api;
    if (api == null) return start.lessons;

    final sent = {for (final id in start.pending) id: ?start.lessons[id]};
    if (sent.isNotEmpty) {
      try {
        await api.request(
          'POST',
          _table,
          json: {
            'rows': [
              for (final MapEntry(key: id, value: r) in sent.entries)
                {'id': lessonRowId(id), 'lesson_id': id, ...r.toJson()},
            ],
          },
        );
      } on AuthException catch (e) {
        // Offline, signed out or a server error: retry next time. Any other code is the server rejecting the
        // rows (e.g. a wrong phone clock); they stay on the device but stop blocking every later sync.
        if (const {'network', 'internal', 'unauthorized'}.contains(e.code)) sent.clear();
      }
      // Only ids still holding the sent result; a better one finished meanwhile stays pending.
      await _update((s) => s.pending.removeWhere((id) => sent[id]?.updatedAt == s.lessons[id]?.updatedAt));
    }

    final pulled = <Map<String, dynamic>>[];
    try {
      for (var offset = 0; ; offset += 1000) {
        final q = {
          'limit': '1000',
          'offset': '$offset',
          // The old engine's 5-minute overlap: rows committed late with an older updated_at are not missed.
          if (start.since case final since?) 'since': since.subtract(const Duration(minutes: 5)).toIso8601String(),
        };
        final rows = await api.request('GET', '$_table?${Uri(queryParameters: q).query}') as List;
        pulled.addAll(rows.cast<Map<String, dynamic>>());
        if (rows.length < 1000) break;
      }
    } on AuthException {
      return load(); // network, unauthorized or server error: keep what we have, retry on the next open.
    }
    return _update((s) {
      for (final r in pulled) {
        final updated = DateTime.parse(r['updated_at'] as String);
        if (s.since == null || updated.isAfter(s.since!)) s.since = updated;
        final id = r['lesson_id'] as String;
        if (!id.startsWith('$kind-') || r['deleted_at'] != null) continue;
        final remote = LessonResult.fromJson(r);
        if (s.lessons[id] case final local? when !remote.beats(local)) continue;
        s.lessons[id] = remote;
      }
    });
  }

  Future<_State> _read() async {
    try {
      final j = jsonDecode(await _store.read(key: _key) ?? '{}') as Map<String, dynamic>;
      return _State(
        {
          for (final MapEntry(:key, :value) in ((j['lessons'] ?? {}) as Map<String, dynamic>).entries)
            key: LessonResult.fromJson(value as Map<String, dynamic>),
        },
        {...((j['pending'] ?? []) as List).cast<String>()},
        j['since'] == null ? null : DateTime.parse(j['since'] as String),
      );
    } on Object {
      return _State({}, {}, null); // corrupt or old format: start over rather than break the page
    }
  }

  Future<void> _write(_State s) => _store.write(
    key: _key,
    value: jsonEncode({
      'lessons': {for (final e in s.lessons.entries) e.key: e.value.toJson()},
      'pending': [...s.pending],
      'since': s.since?.toIso8601String(),
    }),
  );
}

class _State {
  _State(this.lessons, this.pending, this.since);
  final Map<String, LessonResult> lessons;
  final Set<String> pending;
  DateTime? since;
}
