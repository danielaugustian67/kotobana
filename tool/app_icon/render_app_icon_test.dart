// Renders the launcher icon sources from the splash screen's SakuraLogoPainter, so the icon is the app's own logo.
// Run: flutter test tool/app_icon/render_app_icon_test.dart  → tool/app_icon/icon.png, foreground.png
// Then: dart run flutter_launcher_icons
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kotobana/core/theme/app_colors.dart';
import 'package:kotobana/features/splash/splash_screen.dart' show SakuraLogoPainter;

const _size = 1024.0;

/// [logoWidth]: the logo's width in px; the logo is 68 × 40 units, centred.
Future<void> _render(String path, {required double logoWidth, Color? background}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  if (background != null) canvas.drawRect(const Rect.fromLTWH(0, 0, _size, _size), Paint()..color = background);
  final logo = Size(logoWidth, logoWidth * 40 / 68);
  canvas.translate((_size - logo.width) / 2, (_size - logo.height) / 2);
  const SakuraLogoPainter().paint(canvas, logo);
  final image = await recorder.endRecording().toImage(_size.toInt(), _size.toInt());
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  File(path).writeAsBytesSync(png!.buffer.asUint8List());
}

void main() {
  testWidgets('render the app icon', (tester) async {
    await tester.runAsync(() async {
      // Legacy and iOS icon: the logo on the app's mist background.
      await _render('tool/app_icon/icon.png', logoWidth: 880, background: AppColors.mistTop);
      // Android adaptive foreground: smaller, inside the 66% safe circle the launcher may crop to
      // (the logo reaches ~35 of its 68 units from the centre: 640 px wide stays within 338 px).
      await _render('tool/app_icon/foreground.png', logoWidth: 640);
    });
  });
}
