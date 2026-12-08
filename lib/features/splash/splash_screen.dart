import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/pressable.dart';

/// Splash page of the Sakura UI kit (designed at 390x844).
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, this.onGoogle, this.onEmail, this.googleButton});

  final VoidCallback? onGoogle;
  final VoidCallback? onEmail;

  /// Shown instead of our Google button when given (the web, where only Google's own button can sign in); gets the
  /// button row's width.
  final Widget Function(double width)? googleButton;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.lavender,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // object-position: 62% center
          Image.asset(
            AppTheme.current.value.images.splash.$1,
            fit: BoxFit.cover,
            alignment: const Alignment(0.24, 0),
            // Pixel-art look: decode tiny, upscale with nearest-neighbour. Lower cacheWidth = bigger pixels.
            cacheWidth: 220,
            filterQuality: FilterQuality.none,
            semanticLabel: AppTheme.current.value.images.splash.$2,
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 230,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, 0.55, 1],
                  colors: [Color(0x004A3A62), Color(0x614A3A62), Color(0x9E3A2C52)],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Stack(
              children: [
                Align(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const CustomPaint(size: Size(64, 38), painter: SakuraLogoPainter()),
                      const SizedBox(height: 8),
                      Text(
                        'Kotobana',
                        style: GoogleFonts.notoSerifJp(
                          fontSize: 52,
                          height: 60 / 52,
                          fontWeight: FontWeight.w500,
                          color: AppColors.plum,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Japanese Learning',
                        style: TextStyle(fontSize: 15, letterSpacing: 0.3, color: AppColors.plumSoft),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 32,
                  right: 32,
                  bottom: 40,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 340),
                      child: Column(
                        children: [
                          if (googleButton case final button?)
                            SizedBox(
                              height: 54,
                              child: LayoutBuilder(builder: (context, box) => Center(child: button(box.maxWidth))),
                            )
                          else
                            _AuthButton(
                              filled: true,
                              icon: const CustomPaint(size: Size(20, 20), painter: _GoogleLogoPainter()),
                              label: 'Continue with Google',
                              onTap: onGoogle,
                            ),
                          const SizedBox(height: 12),
                          _AuthButton(
                            filled: false,
                            icon: const Icon(CupertinoIcons.mail, size: 22),
                            label: 'Continue with Email',
                            onTap: onEmail,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Pill button shared by the sign-in options: icon pinned left, label centred.
class _AuthButton extends StatelessWidget {
  const _AuthButton({required this.filled, required this.icon, required this.label, this.onTap});

  final bool filled;
  final Widget icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final child = Row(
      children: [
        SizedBox(width: 24, child: Center(child: icon)),
        Expanded(
          child: Text(label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
        const SizedBox(width: 24), // mirrors the icon slot so the label sits dead centre
      ],
    );
    const shape = StadiumBorder();
    const size = Size.fromHeight(54);
    const padding = EdgeInsets.symmetric(horizontal: 20);
    const text = TextStyle(fontSize: 16, fontWeight: FontWeight.w600, letterSpacing: 0.2);

    final onPressed = withHaptic(onTap ?? () {});

    return Pressable(
      child: filled
          ? FilledButton(
              onPressed: onPressed,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white.withValues(alpha: 0.95),
                foregroundColor: AppColors.plum,
                elevation: 6,
                shadowColor: const Color(0x663A2C52),
                minimumSize: size,
                padding: padding,
                shape: shape,
                textStyle: text,
              ),
              child: child,
            )
          : OutlinedButton(
              onPressed: onPressed,
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white.withValues(alpha: 0.14),
                foregroundColor: Colors.white,
                side: BorderSide(color: Colors.white.withValues(alpha: 0.7), width: 1.2),
                minimumSize: size,
                padding: padding,
                shape: shape,
                textStyle: text,
              ),
              child: child,
            ),
    );
  }
}

/// Four-colour Google "G" built from arcs plus the blue crossbar.
// shortcut: hand-drawn approximation of the Google mark; swap for the official asset from Google's sign-in branding kit before release.
class _GoogleLogoPainter extends CustomPainter {
  const _GoogleLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width, size.height);
    final stroke = s * 0.2;
    final c = size.center(Offset.zero);
    final ring = Rect.fromCircle(center: c, radius: (s - stroke) / 2);
    double rad(double deg) => deg * math.pi / 180;
    Paint arc(int color) => Paint()
      ..color = Color(color)
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;

    // Angles clockwise from 3 o'clock; the 320°–360° gap is the G's opening.
    canvas
      ..drawArc(ring, rad(215), rad(105), false, arc(0xFFEA4335)) // red, top
      ..drawArc(ring, rad(145), rad(70), false, arc(0xFFFBBC05)) // yellow, left
      ..drawArc(ring, rad(45), rad(100), false, arc(0xFF34A853)) // green, bottom
      ..drawArc(ring, rad(0), rad(45), false, arc(0xFF4285F4)) // blue, lower right
      ..drawRect(
        Rect.fromLTRB(c.dx, c.dy - stroke / 2, c.dx + s / 2, c.dy + stroke / 2),
        Paint()..color = const Color(0xFF4285F4),
      );
  }

  @override
  bool shouldRepaint(_GoogleLogoPainter oldDelegate) => false;
}

/// Five-petal sakura with two leaves; port of the kit's SVG (viewBox -34 -20 68 40).
class SakuraLogoPainter extends CustomPainter {
  const SakuraLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = AppColors.petal;
    final stroke = Paint()
      ..color = AppColors.petalStroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeJoin = StrokeJoin.round;

    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(math.min(size.width / 68, size.height / 40));

    for (final (x, deg) in [(-25.0, -20.0), (25.0, 20.0)]) {
      canvas
        ..save()
        ..translate(x, 9)
        ..rotate(deg * math.pi / 180);
      final leaf = Rect.fromCenter(center: Offset.zero, width: 16, height: 6.8);
      canvas
        ..drawOval(leaf, fill)
        ..drawOval(leaf, stroke)
        ..restore();
    }

    final petal = Path()
      ..moveTo(0, 0)
      ..cubicTo(-6, -5, -8, -12, -4.5, -17)
      ..quadraticBezierTo(-2, -18, 0, -14.5)
      ..quadraticBezierTo(2, -18, 4.5, -17)
      ..cubicTo(8, -12, 6, -5, 0, 0)
      ..close();
    for (var i = 0; i < 5; i++) {
      canvas
        ..save()
        ..rotate(i * 72 * math.pi / 180)
        ..drawPath(petal, fill)
        ..drawPath(petal, stroke)
        ..restore();
    }

    canvas.drawCircle(Offset.zero, 2.2, Paint()..color = AppColors.petalStroke);
  }

  @override
  bool shouldRepaint(SakuraLogoPainter oldDelegate) => false;
}
