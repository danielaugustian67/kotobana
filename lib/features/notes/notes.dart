import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import '../../core/api/auth_api.dart';
import '../vocab/vocab_progress.dart' show appNamespace;

/// What a note is about: one note per topic.
class NoteTopic {
  const NoteTopic(this.id, this.title);

  /// A lesson, titled from its id's kind ('vocab-…', 'grammar-…', 'listening-…', 'speaking-…', 'reading-…').
  factory NoteTopic.lesson(String id, int level, int number) {
    final kind = switch (id.split('-').first) {
      'vocab' => 'Vocabulary',
      'grammar' => 'Grammar',
      'listening' => 'Listening',
      'speaking' => 'Speaking',
      'reading' => 'Reading',
      final other => other.isEmpty ? 'Lesson' : '${other[0].toUpperCase()}${other.substring(1)}',
    };
    return NoteTopic(id, '$kind N$level · Lesson $number');
  }

  factory NoteTopic.kanji(String kanji) => NoteTopic('kanji-$kanji', 'Kanji $kanji');

  /// The note used outside lessons.
  static const general = NoteTopic('general', 'General notes');

  final String id;
  final String title;

  @override
  bool operator ==(Object other) => other is NoteTopic && other.id == id && other.title == title;

  @override
  int get hashCode => Object.hash(id, title);
}

/// Most UTF-16 code units a note holds. Each is at most 3 bytes in UTF-8 (a surrogate pair is 4 for two), so a
/// note stays under the server's 40000-byte limit.
const maxNoteLength = 10000;

/// One note, as a row of the server's user_notes.
class Note {
  Note({
    required this.topic,
    required this.title,
    required this.body,
    required this.created,
    required this.updated,
    this.removed,
  });

  final String topic;
  String title;
  String body;
  final DateTime created;
  DateTime updated;
  DateTime? removed;

  bool get live => removed == null;

  Map<String, dynamic> toJson() => {
    'id': const Uuid().v5(appNamespace, 'note:$topic'),
    'topic': topic,
    'title': _clip(title, 256),
    'body': body,
    'created_at': created.toUtc().toIso8601String(),
    'client_updated_at': updated.toUtc().toIso8601String(),
    'deleted_at': removed?.toUtc().toIso8601String(),
  };

  static Note fromJson(Map<String, dynamic> j) {
    DateTime? at(String k) => j[k] == null ? null : DateTime.parse(j[k] as String);
    return Note(
      topic: j['topic'] as String,
      title: j['title'] as String,
      body: j['body'] as String,
      created: at('created_at')!,
      updated: at('client_updated_at')!,
      removed: at('deleted_at'),
    );
  }

  static String _clip(String s, int bytes) {
    while (utf8.encode(s).length > bytes) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }
}

/// Notes on the device, per account, synced to /sync/user_notes when signed in (last edit wins).
/// One instance is shared while signed in, so its writes run one at a time.
class Notes {
  Notes({FlutterSecureStorage? storage, this.api, String? userId, DateTime Function()? clock})
    : _store = storage ?? const FlutterSecureStorage(),
      _key = userId == null ? 'notes' : 'notes:$userId',
      _clock = clock ?? DateTime.now;
  final FlutterSecureStorage _store;
  final AuthApi? api;
  final String _key;
  final DateTime Function() _clock;
  static const _table = '/sync/user_notes';

  Future<void> _queue = Future.value();

  Future<Map<String, Note>> _update(void Function(_State s) change) {
    final run = _queue.then((_) async {
      final s = await _read();
      change(s);
      await _write(s);
      return s.notes;
    });
    _queue = run.then((_) {}, onError: (_) {});
    return run;
  }

  /// Every note by topic id, removed ones included; after any queued write.
  Future<Map<String, Note>> load() => _queue.then((_) => _read()).then((s) => s.notes);

  /// The note's text for [topic]; empty when there is none.
  Future<String> body(String topic) async => switch ((await load())[topic]) {
    final n? when n.live => n.body,
    _ => '',
  };

  /// Saves [body] as the note of [topic]. Blank text removes the note; unchanged text writes nothing.
  Future<void> edit(NoteTopic topic, String body) => _update((s) {
    final text = body.length > maxNoteLength ? body.substring(0, maxNoteLength) : body;
    final old = s.notes[topic.id];
    final now = _clock();
    if (text.trim().isEmpty) {
      if (old == null || !old.live) return;
      old
        ..removed = now
        ..updated = now;
    } else {
      if (old != null && old.live && old.body == text && old.title == topic.title) return;
      s.notes[topic.id] = Note(
        topic: topic.id,
        title: topic.title,
        body: text,
        created: old?.created ?? now,
        updated: now,
      );
    }
    s.pending.add(topic.id);
  });

  Future<void> remove(String topic) => _update((s) {
    final n = s.notes[topic];
    if (n == null || !n.live) return;
    n
      ..removed = _clock()
      ..updated = _clock();
    s.pending.add(topic);
  });

  /// Pushes pending notes, then pulls newer ones. Offline or signed out: the local notes, pending kept.
  Future<Map<String, Note>> sync() async {
    final start = await _read();
    final api = this.api;
    if (api == null) return start.notes;

    final sent = {for (final t in start.pending) t: ?start.notes[t]};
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
      await _update((s) => s.pending.removeWhere((t) => sent[t]?.updated == s.notes[t]?.updated));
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
        final remote = Note.fromJson(r);
        if (s.notes[remote.topic] case final local? when !remote.updated.isAfter(local.updated)) continue;
        s.notes[remote.topic] = remote;
        s.pending.remove(remote.topic);
      }
    });
  }

  Future<_State> _read() async {
    try {
      final j = jsonDecode(await _store.read(key: _key) ?? '{}') as Map<String, dynamic>;
      return _State(
        {
          for (final n in (j['notes'] ?? const []) as List)
            (n as Map<String, dynamic>)['topic'] as String: Note.fromJson(n),
        },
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
      'notes': [for (final n in s.notes.values) n.toJson()],
      'pending': [...s.pending],
      'since': s.since?.toIso8601String(),
    }),
  );
}

class _State {
  _State(this.notes, this.pending, this.since);
  final Map<String, Note> notes;
  final Set<String> pending;
  DateTime? since;
}
