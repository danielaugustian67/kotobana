import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'db_installer.dart';
import 'dictionary_db.dart';

Future<DictionaryDb>? _dictionary;

/// The bundled dictionary: unpacked once (first launch, or a new dataset), then opened read-only. One shared future;
/// a failed attempt is retried on the next call.
Future<DictionaryDb> openDictionary() => _dictionary ??= _open().catchError((Object e) {
  _dictionary = null;
  throw e;
});

Future<DictionaryDb> _open() async {
  if (kIsWeb) throw UnsupportedError('The dictionary is not available on the web.');
  final support = await getApplicationSupportDirectory();
  final path = await DbInstaller(targetDir: Directory(p.join(support.path, 'db'))).ensureInstalled('dictionary.db');
  return DictionaryDb.open(path);
}
