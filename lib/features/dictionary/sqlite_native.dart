import 'package:sqlite3/common.dart';
import 'package:sqlite3/sqlite3.dart';

/// SQLite bundled by `package:sqlite3` through FFI: Android, iOS and desktop.
CommonDatabase openReadOnly(String path) => sqlite3.open(path, mode: OpenMode.readOnly);

int sqliteVersion() => sqlite3.version.versionNumber;
