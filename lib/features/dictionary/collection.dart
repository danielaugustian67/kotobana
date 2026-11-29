import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/auth_api.dart';
import '../vocab/vocab_progress.dart' show appNamespace;
import 'dictionary_db.dart';

/// One word in (or once in) the Collection, as a row of the server's user_bookmarks.
class SavedWord {
  SavedWord({
    required this.wordId,
    required this.headword,
    required this.kana,
    required this.gloss,
    required this.created,
    required this.updated,
    this.removed,
  });

  /// JMdict entry id.
  final int wordId;

  /// Kept with the row (label_snapshot) so the list reads without the dictionary.
  final String headword, kana, gloss;
  final DateTime created;
  DateTime updated;
  DateTime? removed;

  bool get saved => removed == null;

  Map<String, dynamic> toJson() => {
    'id': const Uuid().v5(appNamespace, 'bookmark:$wordId'),
    'word_id': wordId,
    'label_snapshot': _clip('$headword|$kana|$gloss'),
    'created_at': created.toUtc().toIso8601String(),
    'client_updated_at': updated.toUtc().toIso8601String(),
    'deleted_at': removed?.toUtc().toIso8601String(),
  };

  static SavedWord fromJson(Map<String, dynamic> j) {
    DateTime? at(String k) => j[k] == null ? null : DateTime.parse(j[k] as String);
    final label = j['label_snapshot'] as String;
    final a = label.indexOf('|');
    final b = a < 0 ? -1 : label.indexOf('|', a + 1);
    return SavedWord(
      wordId: j['word_id'] as int,
      headword: a < 0 ? label : label.substring(0, a),
      kana: b < 0 ? '' : label.substring(a + 1, b),
      gloss: b < 0 ? '' : label.substring(b + 1),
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

/// The ☆ Collection on the device, per account, synced to /sync/user_bookmarks when signed in (last edit wins).
/// One instance is shared from Home, so its writes run one at a time.
class Collection {
  Collection({FlutterSecureStorage? storage, this.api, String? userId, DateTime Function()? clock})
    : _store = storage ?? const FlutterSecureStorage(),
      _key = userId == null ? 'collection' : 'collection:$userId',
      _clock = clock ?? DateTime.now;
  final FlutterSecureStorage _store;
  final AuthApi? api;
  final String _key;
  final DateTime Function() _clock;
  static const _table = '/sync/user_bookmarks';

  Future<void> _queue = Future.value();

  Future<Map<int, SavedWord>> _update(void Function(_State s) change) {
    final run = _queue.then((_) async {
      final s = await _read();
      change(s);
      await _write(s);
      return s.words;
    });
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// Every word, removed ones included; after any queued write.
  Future<Map<int, SavedWord>> load() => _queue.then((_) => _read()).then((s) => s.words);

  Future<void> save(WordBrief w) => _update((s) {
    final now = _clock();
    final old = s.words[w.id];
    if (old != null && old.saved) return;
    s.words[w.id] = SavedWord(
      wordId: w.id,
      headword: w.headword,
      kana: w.kana,
      gloss: w.gloss,
      created: old?.created ?? now,
      updated: now,
    );
    s.pending.add(w.id);
  });

  Future<void> remove(int wordId) => _update((s) {
    final w = s.words[wordId];
    if (w == null || !w.saved) return;
    w
      ..removed = _clock()
      ..updated = _clock();
    s.pending.add(wordId);
  });

  /// Pushes pending words, then pulls newer ones. Offline or signed out: the local list, pending kept.
  Future<Map<int, SavedWord>> sync() async {
    final start = await _read();
    final api = this.api;
    if (api == null) return start.words;

    final sent = {for (final id in start.pending) id: ?start.words[id]};
    if (sent.isNotEmpty) {
      try {
        await api.request(
          'POST',
          _table,
          json: {
            'rows': [for (final w in sent.values) w.toJson()],
          },
        );
      } on AuthException catch (e) {
        // As in ForgottenWords.sync: retry on network/server trouble; a rejected row stops blocking later syncs.
        if (const {'network', 'internal', 'unauthorized'}.contains(e.code)) sent.clear();
      }
      await _update((s) => s.pending.removeWhere((id) => sent[id]?.updated == s.words[id]?.updated));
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
        final remote = SavedWord.fromJson(r);
        if (s.words[remote.wordId] case final local? when !remote.updated.isAfter(local.updated)) continue;
        s.words[remote.wordId] = remote;
        s.pending.remove(remote.wordId);
      }
    });
  }

  Future<_State> _read() async {
    try {
      final j = jsonDecode(await _store.read(key: _key) ?? '{}') as Map<String, dynamic>;
      return _State(
        {
          for (final w in (j['words'] ?? const []) as List)
            (w as Map<String, dynamic>)['word_id'] as int: SavedWord.fromJson(w),
        },
        {...((j['pending'] ?? []) as List).cast<int>()},
        j['since'] == null ? null : DateTime.parse(j['since'] as String),
      );
    } on Object {
      return _State({}, {}, null); // corrupt: start over rather than break the page
    }
  }

  Future<void> _write(_State s) => _store.write(
    key: _key,
    value: jsonEncode({
      'words': [for (final w in s.words.values) w.toJson()],
      'pending': [...s.pending],
      'since': s.since?.toIso8601String(),
    }),
  );
}

class _State {
  _State(this.words, this.pending, this.since);
  final Map<int, SavedWord> words;
  final Set<int> pending;
  DateTime? since;
}
