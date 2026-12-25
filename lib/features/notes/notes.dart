import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/auth_api.dart';

/// One free-text note, as a row of the server's user_settings; [text] null means deleted.
class Note {
  const Note(this.key, this.text, this.updated);
  final String key;
  final String? text;
  final DateTime updated;

  Map<String, dynamic> toJson() => {'key': key, 'value': text, 'client_updated_at': updated.toUtc().toIso8601String()};

  static Note fromJson(Map<String, dynamic> j) =>
      Note(j['key'] as String, j['value'] as String?, DateTime.parse(j['client_updated_at'] as String));
}

/// The user's notes on the device, per account, synced to /sync/user_settings when signed in (last edit wins).
/// One instance is shared from Home, so its writes run one at a time.
class Notes extends ChangeNotifier {
  Notes({FlutterSecureStorage? storage, this.api, String? userId, DateTime Function()? clock})
    : _store = storage ?? const FlutterSecureStorage(),
      _key = userId == null ? 'notes' : 'notes:$userId',
      _clock = clock ?? DateTime.now;
  final FlutterSecureStorage _store;
  final AuthApi? api;
  final String _key;
  final DateTime Function() _clock;
  static const _table = '/sync/user_settings', _prefix = 'note:';

  /// The signed-in user's notes, for the floating button on lesson screens; null before Home opens.
  static Notes? current;

  /// Whether [text] fits a row: the server takes at most 8192 bytes of JSON.
  static bool fits(String text) => utf8.encode(jsonEncode(text)).length <= 8192;

  static String newKey() => '$_prefix${const Uuid().v4()}';

  Future<void> _queue = Future.value();

  Future<_State> _update(void Function(_State s) change) {
    final run = _queue.then((_) async {
      final s = await _read();
      change(s);
      await _store.write(
        key: _key,
        value: jsonEncode({
          'notes': [for (final n in s.notes.values) n.toJson()],
          'pending': [...s.pending],
          'since': s.since?.toIso8601String(),
        }),
      );
      return s;
    });
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// The notes, last edited first; after any queued write.
  Future<List<Note>> load() async {
    await _queue;
    final notes = (await _read()).notes.values.where((n) => n.text != null).toList();
    return notes..sort((a, b) => b.updated.compareTo(a.updated));
  }

  /// Saves [text] under [key]; blank text deletes the note.
  Future<void> save(String key, String text) async {
    final value = text.trim().isEmpty ? null : text;
    await _update((s) {
      if (s.notes[key]?.text == value) return;
      s.notes[key] = Note(key, value, _clock());
      s.pending.add(key);
    });
    notifyListeners();
  }

  Future<void> delete(String key) => save(key, '');

  /// Pushes pending notes, then pulls newer ones. Offline or signed out: nothing changes, pending kept.
  Future<void> sync() async {
    final api = this.api;
    if (api == null) return;
    await _queue;
    final start = await _read();

    final sent = {for (final key in start.pending) key: ?start.notes[key]};
    if (sent.isNotEmpty) {
      try {
        await api.request(
          'POST',
          _table,
          json: {
            'rows': [for (final n in sent.values) n.toJson()],
          },
        );
      } on AuthException catch (e) {
        // As in Collection.sync: retry on network/server trouble; a rejected row stops blocking later syncs.
        if (const {'network', 'internal', 'unauthorized'}.contains(e.code)) sent.clear();
      }
      await _update((s) => s.pending.removeWhere((key) => sent[key]?.updated == s.notes[key]?.updated));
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
      return;
    }
    await _update((s) {
      for (final r in pulled) {
        final updated = DateTime.parse(r['updated_at'] as String);
        if (s.since == null || updated.isAfter(s.since!)) s.since = updated;
        if (!(r['key'] as String).startsWith(_prefix)) continue; // another setting
        final remote = Note.fromJson(r);
        if (s.notes[remote.key] case final local? when !remote.updated.isAfter(local.updated)) continue;
        s.notes[remote.key] = remote;
        s.pending.remove(remote.key);
      }
    });
    notifyListeners();
  }

  Future<_State> _read() async {
    final saved = await _store.read(key: _key);
    try {
      final j = jsonDecode(saved ?? '{}') as Map<String, dynamic>;
      return _State(
        {
          for (final n in (j['notes'] ?? const []) as List)
            (n as Map<String, dynamic>)['key'] as String: Note.fromJson(n),
        },
        {...((j['pending'] ?? []) as List).cast<String>()},
        j['since'] == null ? null : DateTime.parse(j['since'] as String),
      );
    } on Object {
      return _State({}, {}, null); // corrupt: start over rather than break the page
    }
  }
}

class _State {
  _State(this.notes, this.pending, this.since);
  final Map<String, Note> notes;
  final Set<String> pending;
  DateTime? since;
}
