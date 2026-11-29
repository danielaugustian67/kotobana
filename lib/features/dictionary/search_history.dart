import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Words opened from search, newest first, on this device only, one list per account.
class SearchHistory {
  SearchHistory({FlutterSecureStorage? storage, String? userId})
    : _store = storage ?? const FlutterSecureStorage(),
      _key = userId == null ? 'search_history' : 'search_history:$userId';
  final FlutterSecureStorage _store;
  final String _key;
  static const _max = 50;

  Future<List<int>> load() async {
    try {
      return (jsonDecode(await _store.read(key: _key) ?? '[]') as List).cast<int>();
    } on Object {
      return []; // corrupt: start over rather than break the page
    }
  }

  Future<void> add(int wordId) async {
    final ids = [wordId, ...(await load()).where((id) => id != wordId)].take(_max).toList();
    await _store.write(key: _key, value: jsonEncode(ids));
  }

  Future<void> clear() => _store.delete(key: _key);
}
