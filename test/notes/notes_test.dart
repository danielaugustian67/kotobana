import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kotobana/core/api/auth_api.dart';
import 'package:kotobana/features/notes/notes.dart';

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({'auth_token': 'T'}));
  var now = DateTime.utc(2026, 12, 25, 10);

  final pushed = <Map<String, dynamic>>[];
  var pull = <Map<String, dynamic>>[];
  var online = true;
  final api = AuthApi(
    baseUrl: 'http://api',
    client: MockClient((req) async {
      if (!online) throw http.ClientException('offline');
      if (req.method == 'POST') {
        expect(req.url.path, '/rest/v1/rpc/sync_push_user_settings');
        pushed.addAll(((jsonDecode(req.body) as Map)['rows'] as List).cast());
        return http.Response('1', 200);
      }
      expect(req.url.path, '/rest/v1/user_settings');
      return http.Response.bytes(utf8.encode(jsonEncode(pull)), 200);
    }),
  );
  Notes store() => Notes(api: api, clock: () => now);
  Map<String, dynamic> row(String key, Object? value, DateTime at) => {
    'key': key,
    'value': value,
    'client_updated_at': at.toIso8601String(),
    'updated_at': at.toIso8601String(),
  };
  setUp(() {
    pushed.clear();
    pull = [];
    online = true;
    now = DateTime.utc(2026, 12, 25, 10);
  });

  Future<List<String?>> texts(Notes n) async => [for (final x in await n.load()) x.text];

  test('create, edit and delete; last edited first', () async {
    final n = store();
    await n.save('note:a', '食べる = eat');
    now = now.add(const Duration(minutes: 1));
    await n.save('note:b', 'second');
    expect(await texts(n), ['second', '食べる = eat']);
    now = now.add(const Duration(minutes: 1));
    await n.save('note:a', 'edited');
    expect(await texts(n), ['edited', 'second']);
    await n.delete('note:b');
    await n.save('note:a', '  \n');
    expect(await texts(n), isEmpty);
  });

  test('offline edits are kept and sent later; a delete is sent as null', () async {
    final n = store();
    online = false;
    await n.save('note:a', 'one');
    await n.save('note:b', 'two');
    await n.delete('note:b');
    await n.sync();
    expect(await texts(n), ['one']);
    online = true;
    await n.sync();
    expect({for (final r in pushed) r['key']: r['value']}, {'note:a': 'one', 'note:b': null});
    pushed.clear();
    await n.sync();
    expect(pushed, isEmpty, reason: 'nothing pending');
  });

  test('pull takes the later edit, applies deletes and ignores other settings', () async {
    final n = store();
    await n.save('note:a', 'mine');
    await n.save('note:b', 'mine');
    await n.save('note:c', 'mine');
    final later = now.add(const Duration(hours: 1)), earlier = now.subtract(const Duration(hours: 1));
    pull = [
      row('note:a', 'theirs', later),
      row('note:b', null, later),
      row('note:c', 'old', earlier),
      row('theme', {'name': 'matcha'}, later),
    ];
    await n.sync();
    expect(await texts(n), ['theirs', 'mine']);
  });

  test('accounts on one device keep their own notes', () async {
    await Notes(userId: 'a').save('note:x', 'private');
    expect(await Notes(userId: 'b').load(), isEmpty);
  });

  test('fits stops at the server limit, counted in bytes', () {
    expect(Notes.fits('a' * 8190), isTrue);
    expect(Notes.fits('a' * 8191), isFalse);
    expect(Notes.fits('あ' * 2731), isFalse);
  });
}
