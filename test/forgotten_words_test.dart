import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kotobana/core/api/auth_api.dart';
import 'package:kotobana/features/review/forgotten_words.dart';
import 'package:kotobana/features/vocab/vocab_data.dart';
import 'package:kotobana/features/vocab/vocab_progress.dart';
import 'package:uuid/uuid.dart';

/// Backend stand-in for /sync/user_srs_cards.
class FakeSync {
  final pushed = <Map<String, dynamic>>[];
  List<Map<String, dynamic>> pull = [];

  late final api = AuthApi(
    baseUrl: 'http://api',
    client: MockClient((req) async {
      expect(req.url.path, req.method == 'POST' ? '/rest/v1/rpc/sync_push_user_srs_cards' : '/rest/v1/user_srs_cards');
      if (req.method == 'POST') {
        pushed.addAll([for (final r in (jsonDecode(req.body) as Map)['rows'] as List) r as Map<String, dynamic>]);
        return http.Response('1', 200);
      }
      final offset = int.parse(req.url.queryParameters['offset'] ?? '0');
      return http.Response.bytes(utf8.encode(jsonEncode(pull.skip(offset).take(1000).toList())), 200);
    }),
  );
}

const w = VocabWord('会う', 'あう', 5, 'to meet; to encounter');
final key = wordKey(w);

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({'auth_token': 'T'}));

  var now = DateTime(2026, 11, 29, 23, 58);
  ForgottenWords store({AuthApi? api}) => ForgottenWords(api: api, clock: () => now);

  test('wordKey is word|reading', () => expect(key, '会う|あう'));

  test('mark adds a word once', () async {
    final f = store();
    await f.mark(w);
    await f.mark(w);
    final cards = await f.load();
    expect(cards.length, 1);
    expect(cards[key]!.onList, isTrue);
    expect(cards[key]!.lapses, 1);
    expect(cards[key]!.meaning, w.meaning);
  });

  test('right twice on the same day counts once, on two days removes it', () async {
    final f = store();
    now = DateTime(2026, 11, 29, 23, 58);
    await f.mark(w);
    await f.right(key);
    expect((await f.load())[key]!.streak, 1);
    now = DateTime(2026, 11, 29, 23, 59);
    await f.right(key);
    final c = (await f.load())[key]!;
    expect((c.streak, c.reps, c.onList), (1, 2, true));
    now = DateTime(2026, 11, 30, 0, 1);
    await f.right(key);
    expect((await f.load())[key]!.onList, isFalse);
  });

  test('a wrong answer resets the streak', () async {
    final f = store();
    await f.mark(w);
    await f.right(key);
    await f.mark(w);
    final c = (await f.load())[key]!;
    expect((c.streak, c.onList), (0, true));
  });

  test('right on a word not on the list does nothing', () async {
    final f = store();
    await f.right(key);
    expect(await f.load(), isEmpty);
  });

  test('re-marking a removed word brings it back', () async {
    final f = store();
    await f.mark(w);
    await f.right(key);
    await f.unmark(key);
    expect((await f.load())[key]!.onList, isFalse);
    await f.mark(w);
    final c = (await f.load())[key]!;
    expect((c.onList, c.lapses, c.reps), (true, 2, 1));
  });

  test('sync pushes the server row shape', () async {
    final server = FakeSync();
    final f = store(api: server.api);
    await f.mark(w);
    await f.sync();
    final r = server.pushed.single;
    expect(r['id'], const Uuid().v5(appNamespace, 'card:word:$key'));
    expect(r['card_type'], 'word');
    expect(r['item_id'], key);
    expect(r['state'], 'relearning');
    expect(r['direction'], 'jp_to_meaning');
    expect(r['label_snapshot'], w.meaning);
    expect(r['interval_days'], 0);
    expect(r['deleted_at'], isNull);
    // Pushed once: a second sync sends nothing new.
    await f.sync();
    expect(server.pushed.length, 1);
  });

  test('sync applies a pulled removal with more reps and keeps a local card with more', () async {
    final server = FakeSync();
    final f = store(api: server.api);
    await f.mark(w);
    await f.mark(const VocabWord('青', 'あお', 5, 'blue'));
    await f.right('青|あお'); // local reps 1
    Map<String, dynamic> row(String item, int reps, String? deleted) => {
      'id': const Uuid().v5(appNamespace, 'card:word:$item'),
      'card_type': 'word',
      'item_id': item,
      'direction': 'jp_to_meaning',
      'label_snapshot': 'x',
      'state': 'relearning',
      'due_at': null,
      'interval_days': 0,
      'ease': 2.5,
      'reps': reps,
      'lapses': 1,
      'is_orphan': false,
      'created_at': '2026-11-20T10:00:00Z',
      'client_updated_at': '2026-11-20T10:00:00Z',
      'updated_at': '2026-11-20T10:00:00Z',
      'deleted_at': deleted,
    };
    server.pull = [
      row(key, 3, '2026-11-20T10:00:00Z'), // more reps, removed elsewhere
      row('青|あお', 0, null), // fewer reps: local stays
      {...row('x|x', 9, null), 'card_type': 'kanji'}, // other card types are ignored
    ];
    final cards = await f.sync();
    expect(cards[key]!.onList, isFalse);
    expect(cards['青|あお']!.reps, 1);
    expect(cards.containsKey('x|x'), isFalse);
  });

  test('a corrupt store starts empty', () async {
    FlutterSecureStorage.setMockInitialValues({'forgotten_words': '{oops'});
    expect(await store().load(), isEmpty);
  });
}
