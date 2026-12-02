import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// One theme's colours. Field names come from the first (Sakura) palette; each theme fills the same roles.
class Palette {
  const Palette({
    required this.lavender,
    required this.ink,
    required this.plum,
    required this.plumSoft,
    required this.petal,
    required this.petalStroke,
    required this.blush,
    required this.plumMid,
    required this.muted,
    required this.navIdle,
    required this.rose,
    required this.roseDeep,
    required this.mistTop,
    required this.mistBottom,
    required this.lilacCard,
    required this.line,
  });

  final Color lavender, ink, plum, plumSoft, petal, petalStroke, blush;
  final Color plumMid, muted, navIdle, rose, roseDeep, mistTop, mistBottom, lilacCard, line;
}

/// The themes a user can pick on Profile: colours plus the pictures on Splash and Home.
enum AppTheme {
  sakura(
    label: 'Sakura',
    palette: Palette(
      lavender: Color(0xFFCFC2E0), // page background
      ink: Color(0xFF2E2742), // body text
      plum: Color(0xFF3A3052), // titles, primary button text
      plumSoft: Color(0xFF4F4470), // secondary text
      petal: Color(0xFFA794CF), // accent fill
      petalStroke: Color(0xFF5A4885), // accent outline, shadows
      blush: Color(0xFFF7DCE8), // pressed / selected background
      plumMid: Color(0xFF4A4262), // card labels
      muted: Color(0xFF6F6588), // captions, links
      navIdle: Color(0xFF8A80A2), // inactive tab icons
      rose: Color(0xFFD2689C), // active accent
      roseDeep: Color(0xFFB9507F), // active label
      mistTop: Color(0xFFF8F3F9), // page gradient
      mistBottom: Color(0xFFF3EDF6),
      lilacCard: Color(0xE6EFE7F5), // recommended cards
      line: Color(0xB3D6C6E2), // card borders
    ),
    images: (
      splash: ('assets/images/splash_bg.jpg', 'Mount Fuji at dusk with a pagoda and cherry blossoms'),
      torii: ('assets/images/home_torii.jpg', 'Torii gate in a lake with cherry blossoms'),
      heroes: [
        ('assets/images/home_hero.png', 'Girl in a kimono under cherry blossoms with Mount Fuji and a pagoda'),
        ('assets/images/home_hero2.png', 'Boy and a cat on a temple balcony under cherry blossoms'),
        ('assets/images/home_hero3.png', 'Lake with a red bridge, a pagoda and Mount Fuji under cherry blossoms'),
      ],
    ),
  ),
  matcha(
    label: 'Matcha',
    palette: Palette(
      lavender: Color(0xFFC9DCC0),
      ink: Color(0xFF22301F),
      plum: Color(0xFF2F4A2C),
      plumSoft: Color(0xFF45603F),
      petal: Color(0xFF8DB87A),
      petalStroke: Color(0xFF4A7A3C),
      blush: Color(0xFFE3F0D6),
      plumMid: Color(0xFF3E523A),
      muted: Color(0xFF66785F),
      navIdle: Color(0xFF8A9B82),
      rose: Color(0xFF5E9A48),
      roseDeep: Color(0xFF3F7A2E),
      mistTop: Color(0xFFF5F8F1),
      mistBottom: Color(0xFFEEF3E8),
      lilacCard: Color(0xE6E6F0DD),
      line: Color(0xB3C6D8BC),
    ),
    images: (
      splash: ('assets/images/matcha/splash_bg.jpg', 'Pagoda among green tea fields with Mount Fuji behind'),
      torii: ('assets/images/matcha/home_torii.jpg', 'Pagoda above green tea fields'),
      heroes: [
        ('assets/images/matcha/home_hero.png', 'Mount Fuji above a bamboo grove and green tea fields'),
        ('assets/images/matcha/home_hero2.png', 'Boy and a cat walking a stone path through a bamboo forest'),
      ],
    ),
  ),
  momiji(
    label: 'Momiji',
    palette: Palette(
      lavender: Color(0xFFEBCFB8),
      ink: Color(0xFF3A2620),
      plum: Color(0xFF4A2A22),
      plumSoft: Color(0xFF6A4236),
      petal: Color(0xFFE39A6B),
      petalStroke: Color(0xFF9E4A2A),
      blush: Color(0xFFFBE0D0),
      plumMid: Color(0xFF5A3A30),
      muted: Color(0xFF8A6A5C),
      navIdle: Color(0xFFA88E82),
      rose: Color(0xFFD2603A),
      roseDeep: Color(0xFFB0442A),
      mistTop: Color(0xFFFBF5F0),
      mistBottom: Color(0xFFF6EDE5),
      lilacCard: Color(0xE6F7E6DA),
      line: Color(0xB3E6CDBB),
    ),
    // shortcut: autumn-tinted copies of the Sakura pictures (blossoms, not maple leaves); swap in real Momiji art when there is some.
    images: (
      splash: ('assets/images/momiji/splash_bg.jpg', 'Mount Fuji at dusk with a pagoda and golden blossoms'),
      torii: ('assets/images/momiji/home_torii.jpg', 'Torii gate in a lake with golden trees'),
      heroes: [
        ('assets/images/momiji/home_hero.png', 'Girl in a kimono under golden blossoms with Mount Fuji and a pagoda'),
        ('assets/images/momiji/home_hero2.png', 'Boy and a cat on a temple balcony under golden blossoms'),
        ('assets/images/momiji/home_hero3.png', 'Lake with a red bridge, a pagoda and Mount Fuji under golden trees'),
      ],
    ),
  );

  const AppTheme({required this.label, required this.palette, required this.images});
  final String label;
  final Palette palette;

  /// Each picture is (asset path, description for screen readers).
  final ({(String, String) splash, (String, String) torii, List<(String, String)> heroes}) images;

  static const _key = 'app_theme';

  /// The theme in use. Set it with [AppTheme.select].
  static final current = ValueNotifier(AppTheme.sakura);

  /// Reads the saved theme; Sakura when none is saved or storage fails.
  static Future<void> load({FlutterSecureStorage? storage}) async {
    try {
      final name = await (storage ?? const FlutterSecureStorage()).read(key: _key);
      current.value = values.asNameMap()[name] ?? sakura;
    } catch (e) {
      debugPrint('Theme not loaded: $e');
    }
  }

  /// Switches to [theme], saves it and repaints every screen in place (no navigation or state is lost).
  static Future<void> select(AppTheme theme, {FlutterSecureStorage? storage}) async {
    if (current.value == theme) return;
    current.value = theme;
    // Colours are read straight from AppColors, so const widgets would keep the old ones without a full rebuild.
    void rebuild(Element e) {
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }

    WidgetsBinding.instance.rootElement?.visitChildren(rebuild);
    await (storage ?? const FlutterSecureStorage()).write(key: _key, value: theme.name);
  }
}

/// Colours of the current theme. Getters, so widgets built after a theme change pick up the new palette.
abstract final class AppColors {
  static Palette get _p => AppTheme.current.value.palette;
  static Color get lavender => _p.lavender;
  static Color get ink => _p.ink;
  static Color get plum => _p.plum;
  static Color get plumSoft => _p.plumSoft;
  static Color get petal => _p.petal;
  static Color get petalStroke => _p.petalStroke;
  static Color get blush => _p.blush;
  static Color get plumMid => _p.plumMid;
  static Color get muted => _p.muted;
  static Color get navIdle => _p.navIdle;
  static Color get rose => _p.rose;
  static Color get roseDeep => _p.roseDeep;
  static Color get mistTop => _p.mistTop;
  static Color get mistBottom => _p.mistBottom;
  static Color get lilacCard => _p.lilacCard;
  static Color get line => _p.line;
}
