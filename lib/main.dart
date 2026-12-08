import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoPageTransition, CupertinoPageTransitionsBuilder;
import 'package:flutter/foundation.dart' show debugPrint, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import 'core/api/auth_api.dart';
import 'core/audio/background_music.dart';
import 'core/theme/app_colors.dart';
import 'features/auth/email_login_screen.dart';
import 'features/home/home_screen.dart';
import 'features/notes/floating_note.dart';
import 'features/notes/notes.dart';
import 'features/splash/google_web_button.dart';
import 'features/splash/splash_screen.dart';

const _noOverlay = ButtonStyle(overlayColor: WidgetStatePropertyAll(Colors.transparent));

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Before the first frame, so the saved theme never flashes Sakura first.
  await (AppTheme.load(), FloatingNotes.load()).wait;
  runApp(KotobanaApp(api: AuthApi()));
}

class KotobanaApp extends StatelessWidget {
  const KotobanaApp({super.key, required this.api});
  final AuthApi api;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kotobana',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        // iOS look on every platform: slide + swipe-back transitions, bounce scroll, centred titles.
        platform: TargetPlatform.iOS,
        // Android gesture nav already owns the left-edge swipe; with Cupertino's too, one swipe pops twice and exits.
        pageTransitionsTheme: PageTransitionsTheme(
          builders: {
            TargetPlatform.iOS: defaultTargetPlatform == TargetPlatform.iOS
                ? const CupertinoPageTransitionsBuilder()
                : const _SlideNoSwipe(),
          },
        ),
        splashFactory: NoSplash.splashFactory,
        // No Material pressed overlay; Pressable gives the iOS shrink-and-dim instead.
        textButtonTheme: const TextButtonThemeData(style: _noOverlay),
        filledButtonTheme: const FilledButtonThemeData(style: _noOverlay),
        outlinedButtonTheme: const OutlinedButtonThemeData(style: _noOverlay),
        iconButtonTheme: const IconButtonThemeData(style: _noOverlay),
        colorScheme: ColorScheme.fromSeed(seedColor: AppColors.petal),
        fontFamily: GoogleFonts.notoSansJp().fontFamily,
      ),
      navigatorKey: FloatingNotes.navigatorKey,
      navigatorObservers: [routeObserver],
      builder: FloatingNoteLayer.wrap,
      home: AuthGate(api: api),
    );
  }
}

/// iOS slide-in transition without the edge swipe-back gesture.
class _SlideNoSwipe extends PageTransitionsBuilder {
  const _SlideNoSwipe();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => CupertinoPageTransition(
    primaryRouteAnimation: animation,
    secondaryRouteAnimation: secondaryAnimation,
    linearTransition: false,
    child: child,
  );
}

/// Shows Splash until signed in, then the app. Restores a saved session on start.
class AuthGate extends StatefulWidget {
  const AuthGate({super.key, required this.api});
  final AuthApi api;

  @override
  State<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<AuthGate> {
  AuthUser? _user;
  var _restoring = true;
  var _googleBusy = false;
  final _music = BackgroundMusic();

  /// Web only: sign-ins from Google's rendered button.
  StreamSubscription<AuthUser>? _webGoogle;

  @override
  void dispose() {
    _webGoogle?.cancel();
    _music.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _webGoogle = widget.api.googleWebSignIns().listen(
        (user) => mounted ? _setUser(user) : null,
        onError: (Object e) => _toast(e is AuthException ? e.message : const AuthException('internal').message),
      );
    }
    widget.api.restore().then((u) {
      if (!mounted) return;
      setState(() => _restoring = false);
      _setUser(u);
    });
  }

  Future<void> _emailLogin() async {
    final user = await Navigator.of(context)
        .push<AuthUser>(MaterialPageRoute(builder: (_) => EmailLoginScreen(api: widget.api)));
    if (user != null && mounted) _setUser(user);
  }

  Future<void> _googleLogin() async {
    // A second tap while the picker is up would start another request and interrupt the first.
    if (_googleBusy) return;
    _googleBusy = true;
    try {
      final user = await widget.api.signInWithGoogle();
      if (mounted) _setUser(user);
    } on AuthException catch (e) {
      _toast(e.message);
    } catch (e, st) {
      // Anything unexpected must still surface, or the tap looks like it did nothing.
      debugPrint('Google login error: $e\n$st');
      _toast(const AuthException('internal').message);
    } finally {
      _googleBusy = false;
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _logout() async {
    await widget.api.logout();
    if (mounted) _setUser(null);
  }

  /// Signs the app in or out, the floating note's account included.
  void _setUser(AuthUser? user) {
    setState(() => _user = user);
    FloatingNotes.signIn(user == null ? null : Notes(api: widget.api, userId: user.id));
  }

  /// Splash zooms in and fades out while Home settles in; logout plays it backwards.
  @override
  Widget build(BuildContext context) {
    // Light backdrop so the cross-fade never dips through the black window behind it.
    return ColoredBox(
      color: AppColors.mistTop,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 700),
        reverseDuration: const Duration(milliseconds: 500),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(scale: Tween(begin: 1.12, end: 1.0).animate(animation), child: child),
        ),
        child: _page(),
      ),
    );
  }

  Widget _page() {
    if (_restoring) {
      return Scaffold(
        backgroundColor: AppColors.lavender,
        body: Center(child: CircularProgressIndicator(color: AppColors.plum)),
      );
    }
    final user = _user;
    if (user != null) {
      return HomeScreen(
        name: user.email.split('@').first,
        onLogout: _logout,
        api: widget.api,
        music: _music,
        userId: user.id,
      );
    }
    return SplashScreen(onGoogle: _googleLogin, onEmail: _emailLogin, googleButton: kIsWeb ? googleWebButton : null);
  }
}
