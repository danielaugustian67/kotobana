import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/core/theme/app_colors.dart';

class _Swatch extends StatelessWidget {
  const _Swatch();

  @override
  Widget build(BuildContext context) => ColoredBox(color: AppColors.rose);
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  tearDown(() => AppTheme.current.value = AppTheme.sakura);

  testWidgets('picking a theme recolours const widgets in place and is saved', (tester) async {
    Color swatch() => tester.widget<ColoredBox>(find.byType(ColoredBox)).color;
    await tester.pumpWidget(const _Swatch());
    expect(swatch(), AppTheme.sakura.palette.rose);

    await AppTheme.select(AppTheme.matcha);
    await tester.pump();
    expect(swatch(), AppTheme.matcha.palette.rose);

    AppTheme.current.value = AppTheme.sakura;
    await AppTheme.load();
    expect(AppTheme.current.value, AppTheme.matcha);
  });

  test('every theme picture exists and its folder is bundled', () {
    final assetLines = File('pubspec.yaml').readAsLinesSync().map((l) => l.trim()).toSet();
    for (final t in AppTheme.values) {
      final i = t.images;
      for (final (path, _) in [i.splash, i.torii, ...i.heroes]) {
        expect(File(path).existsSync(), isTrue, reason: path);
        // Flutter bundles only the files directly in a listed folder, not its subfolders.
        expect(assetLines, contains('- ${path.substring(0, path.lastIndexOf('/') + 1)}'), reason: path);
      }
    }
  });

  test('an unknown saved theme falls back to Sakura', () async {
    FlutterSecureStorage.setMockInitialValues({'app_theme': 'gone'});
    AppTheme.current.value = AppTheme.momiji;
    await AppTheme.load();
    expect(AppTheme.current.value, AppTheme.sakura);
  });
}
