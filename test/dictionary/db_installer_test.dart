import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/features/dictionary/db_installer.dart';

class _Bundle extends CachingAssetBundle {
  _Bundle(this.files);
  final Map<String, List<int>> files;
  final loaded = <String>[];

  @override
  Future<ByteData> load(String key) async {
    loaded.add(key);
    return ByteData.sublistView(Uint8List.fromList(files[key]!));
  }
}

void main() {
  final content = utf8.encode('pretend sqlite');
  const sha = 'abc123';
  late Directory dir;
  late _Bundle bundle;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('dbinst');
    bundle = _Bundle({
      'assets/db/manifest.json': utf8.encode(
        jsonEncode({
          'x.db': {'asset': 'assets/db/x.db.gz', 'sha256': sha, 'size': content.length, 'version': '1'},
        }),
      ),
      'assets/db/x.db.gz': gzip.encode(content),
    });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('a half-written install is replaced', () async {
    File('${dir.path}/x.db').writeAsStringSync('half');
    File('${dir.path}/x.db.sha256').writeAsStringSync('other');
    File('${dir.path}/x.db.tmp').writeAsStringSync('junk');
    final path = await DbInstaller(targetDir: dir, bundle: bundle).ensureInstalled('x.db');
    expect(File(path).readAsBytesSync(), content);
    expect(File('${dir.path}/x.db.tmp').existsSync(), isFalse);
  });

  test('a finished install is kept without unpacking again', () async {
    final installer = DbInstaller(targetDir: dir, bundle: bundle);
    await installer.ensureInstalled('x.db');
    bundle.loaded.clear();
    await installer.ensureInstalled('x.db');
    expect(bundle.loaded, isNot(contains('assets/db/x.db.gz')));
  });
}
