import 'package:sqlite3/common.dart';

// shortcut: the web build has no dictionary; package:sqlite3's wasm build could load dictionary.db (44 MB gzipped)
// into an in-memory VFS if the web app ever needs search.
CommonDatabase openReadOnly(String path) => throw UnsupportedError('The dictionary is not available on the web.');

int sqliteVersion() => throw UnsupportedError('The dictionary is not available on the web.');
