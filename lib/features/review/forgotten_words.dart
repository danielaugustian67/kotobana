import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/auth_api.dart';
import '../vocab/vocab_data.dart';
import '../vocab/vocab_progress.dart' show appNamespace;

/// A word's id on the forgotten list; a word listed under two levels is the same word.
String wordKey(VocabWord w) => '${w.word}|${w.reading}';

/// One word on (or once on) the forgotten list, as a row of the server's user_srs_cards.
class ForgottenCard {
  ForgottenCard({
    required this.key,
    required this.meaning,
    required this.created,
    required this.updated,
    this.reps = 0,
    this.lapses = 0,
    this.streak = 0,
    this.lastRight,
    this.removed,
  });

  final String key;

  /// The meaning when it was marked (label_snapshot), so the list still reads after the data changes.
  String meaning;

  /// Right answers in Review, ever; it never goes down, so a newer row always carries at least as many.
  int reps;

  /// Times it went (back) on the list.
  int lapses;

  /// Right answers in Review on different days since it was last missed; 2 takes it off the list.
  int streak;

  /// When the last streak-counted right answer was.
  DateTime? lastRight;
  final DateTime created;
  DateTime updated;

  /// When it left the list (mastered or removed); null while on it.
  DateTime? removed;

  bool get onList => removed == null;

  /// Server merge order: more reps wins, then the later edit.
  bool beats(ForgottenCard other) => reps != other.reps ? reps > other.reps : updated.isAfter(other.updated);

  Map<String, dynamic> toJson() => {
    'id': const Uuid().v5(appNamespace, 'card:word:$key'),
    'card_type': 'word',
    'item_id': key,
    'direction': 'jp_to_meaning',
    'label_snapshot': _clip(meaning),
    'state': 'relearning',
    'due_at': lastRight?.toUtc().toIso8601String(),
    'interval_days': streak,
    'ease': 2.5,
    'reps': reps,
    'lapses': lapses,
    'is_orphan': false,
    'created_at': created.toUtc().toIso8601String(),
    'client_updated_at': updated.toUtc().toIso8601String(),
    'deleted_at': removed?.toUtc().toIso8601String(),
  };

  static ForgottenCard fromJson(Map<String, dynamic> j) {
    DateTime? at(String k) => j[k] == null ? null : DateTime.parse(j[k] as String);
    return ForgottenCard(
      key: j['item_id'] as String,
      meaning: j['label_snapshot'] as String,
      reps: j['reps'] as int,
      lapses: j['lapses'] as int,
      streak: (j['interval_days'] as num).round(),
      lastRight: at('due_at'),
      created: at('created_at')!,
      updated: at('client_updated_at')!,
      removed: at('deleted_at'),
    );
  }

  /// label_snapshot holds at most 1024 bytes on the server.
  static String _clip(String s) {
    while (utf8.encode(s).length > 1024) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }
}

/// The forgotten words list on the device, per account, synced to /sync/user_srs_cards when signed in.
/// One instance is shared from Home, so its writes run one at a time.
class ForgottenWords {
  ForgottenWords({FlutterSecureStorage? storage, this.api, String? userId, DateTime Function()? clock})
    : _store = storage ?? const FlutterSecureStorage(),
      _key = userId == null ? 'forgotten_words' : 'forgotten_words:$userId',
      _clock = clock ?? DateTime.now;
  final FlutterSecureStorage _store;
  final AuthApi? api;
  final String _key;
  final DateTime Function() _clock;
  static const _table = '/sync/user_srs_cards';

  Future<void> _queue = Future.value();

  Future<Map<String, ForgottenCard>> _update(void Function(_State s) change) {
    final run = _queue.then((_) async {
      final s = await _read();
      change(s);
      await _write(s);
      return s.cards;
    });
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// Every card, including ones off the list.
  /// After any queued write, so a mark made a moment ago is seen.
  Future<Map<String, ForgottenCard>> load() => _queue.then((_) => _read()).then((s) => s.cards);

  /// Puts [w] on the list (a wrong answer or the 🔖): its streak starts over.
  Future<void> mark(VocabWord w) => _update((s) {
    final now = _clock();
    final key = wordKey(w);
    final c = s.cards[key] ??= ForgottenCard(key: key, meaning: w.meaning, created: now, updated: now);
    if (!c.onList || c.lapses == 0) c.lapses++;
    c
      ..removed = null
      ..streak = 0
      ..meaning = w.meaning
      ..updated = now;
    s.pending.add(key);
  });

  /// Takes [key] off the list.
  Future<void> unmark(String key) => _update((s) {
    final c = s.cards[key];
    if (c == null || !c.onList) return;
    c
      ..removed = _clock()
      ..updated = _clock();
    s.pending.add(key);
  });

  /// A right answer in Review: counts toward the streak once per local day; the second day takes it off the list.
  Future<void> right(String key) => _update((s) {
    final c = s.cards[key];
    if (c == null || !c.onList) return;
    final now = _clock();
    c
      ..reps += 1
      ..updated = now;
    final last = c.lastRight?.toLocal();
    if (last == null || DateTime(last.year, last.month, last.day).isBefore(DateTime(now.year, now.month, now.day))) {
      c
        ..streak += 1
        ..lastRight = now;
      if (c.streak >= 2) c.removed = now;
    }
    s.pending.add(key);
  });

  /// Pushes pending cards, then pulls newer ones. Offline or signed out: the local list, pending kept.
  Future<Map<String, ForgottenCard>> sync() async {
    final start = await _read();
    final api = this.api;
    if (api == null) return start.cards;

    final sent = {for (final k in start.pending) k: ?start.cards[k]};
    if (sent.isNotEmpty) {
      try {
        await api.request(
          'POST',
          _table,
          json: {
            'rows': [for (final c in sent.values) c.toJson()],
          },
        );
      } on AuthException catch (e) {
        // As in VocabProgress.sync: retry on network/server trouble; a rejected row stops blocking later syncs.
        if (const {'network', 'internal', 'unauthorized'}.contains(e.code)) sent.clear();
      }
      // Only keys still holding the sent edit; one made meanwhile stays pending.
      await _update((s) => s.pending.removeWhere((k) => sent[k]?.updated == s.cards[k]?.updated));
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
    return _update((s) {
      for (final r in pulled) {
        final updated = DateTime.parse(r['updated_at'] as String);
        if (s.since == null || updated.isAfter(s.since!)) s.since = updated;
        if (r['card_type'] != 'word') continue;
        final remote = ForgottenCard.fromJson(r); // removals apply too: they take the word off this device's list
        if (s.cards[remote.key] case final local? when !remote.beats(local)) continue;
        s.cards[remote.key] = remote;
        s.pending.remove(remote.key);
      }
    });
  }

  Future<_State> _read() async {
    try {
      final j = jsonDecode(await _store.read(key: _key) ?? '{}') as Map<String, dynamic>;
      return _State(
        {
          for (final c in (j['cards'] ?? const []) as List)
            (c as Map<String, dynamic>)['item_id'] as String: ForgottenCard.fromJson(c),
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
      'cards': [for (final c in s.cards.values) c.toJson()],
      'pending': [...s.pending],
      'since': s.since?.toIso8601String(),
    }),
  );
}

class _State {
  _State(this.cards, this.pending, this.since);
  final Map<String, ForgottenCard> cards;
  final Set<String> pending;
  DateTime? since;
}
