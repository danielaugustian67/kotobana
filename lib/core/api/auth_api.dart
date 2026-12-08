import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

/// Supabase project (Auth + PostgREST). Override with `--dart-define=SUPABASE_URL=… --dart-define=SUPABASE_KEY=…`.
String defaultApiBase() =>
    const String.fromEnvironment('SUPABASE_URL', defaultValue: 'https://lfrxpggovgwumkyavajl.supabase.co');

/// Publishable key: public by design, every table is behind RLS.
const supabaseKey = String.fromEnvironment(
  'SUPABASE_KEY',
  defaultValue: 'sb_publishable_e9Uq8PYcL27KOJchDgfHkg_Btpd_6og',
);

/// OAuth client IDs of the Kotobana Google Cloud project (public, not secrets). Google issues the
/// ID token for the web client, which Supabase's Google provider must list as a client ID.
const googleWebClientId = '554006493413-iaesh43ucl55hot3nh7mhm382gsoac2h.apps.googleusercontent.com';
const googleIosClientId = '554006493413-hudoaj15acn03p7c538dnj4b4evqljec.apps.googleusercontent.com';

class AuthUser {
  const AuthUser(this.id, this.email);
  final String id;
  final String email;
}

/// Error from Supabase, mapped to an app code, or `network` when it can't be reached.
class AuthException implements Exception {
  const AuthException(this.code, [this.detail]);
  final String code;

  /// The provider's own reason (e.g. Google's), shown under the message so a screenshot says why it failed.
  final String? detail;

  String get message => detail == null ? _text : '$_text\n($detail)';

  String get _text => switch (code) {
    'invalid_credentials' => 'Wrong email or password.',
    'email_exists' => 'An account with this email already exists.',
    'weak_password' => 'Password must be 8–128 characters.',
    'invalid_email' => 'Enter a valid email address.',
    'invalid_google_token' => 'Google sign-in failed. Please try again.',
    'google_unsupported' => 'Google sign-in is not available here. Use email instead.',
    'google_canceled' => "Google sign-in didn't finish. Check your internet and try again, or use email.",
    'invalid_code' => 'That code is wrong or has expired.',
    'confirm_email' => 'Check your email to confirm your account, then sign in.',
    'rate_limited' => 'Too many attempts. Wait a minute and try again.',
    'network' => "Can't reach the server. Check your connection.",
    _ => 'Something went wrong. Please try again.',
  };

  @override
  String toString() => 'AuthException($code)';
}

/// Talks to Supabase Auth and PostgREST over plain HTTP; keeps the session in secure storage.
class AuthApi {
  AuthApi({http.Client? client, FlutterSecureStorage? storage, String? baseUrl, String? apiKey})
    : _http = client ?? http.Client(),
      _store = storage ?? const FlutterSecureStorage(),
      _base = baseUrl ?? defaultApiBase(),
      _key = apiKey ?? supabaseKey;

  static const _tokenKey = 'auth_token';
  static const _refreshKey = 'auth_refresh';
  final http.Client _http;
  final FlutterSecureStorage _store;
  final String _base;
  final String _key;
  static Future<void>? _googleInit;
  Future<String>? _refreshing;

  Future<AuthUser> login(String email, String password) =>
      _signIn('/auth/v1/token?grant_type=password', {'email': email.trim(), 'password': password});

  /// Needs "Confirm email" off in Supabase to sign in at once; otherwise throws `confirm_email`.
  Future<AuthUser> register(String email, String password) =>
      _signIn('/auth/v1/signup', {'email': email.trim(), 'password': password});

  /// Emails a reset code (the Reset Password template shows `{{ .Token }}`). Unknown emails get no error.
  Future<void> forgotPassword(String email) => _send('POST', '/auth/v1/recover', json: {'email': email.trim()});

  /// Signs in with the emailed code, then sets the new password.
  Future<AuthUser> resetPassword(String email, String code, String password) async {
    final user = await _signIn('/auth/v1/verify', {'type': 'recovery', 'email': email.trim(), 'token': code.trim()});
    await _authed('PUT', '/auth/v1/user', json: {'password': password});
    return user;
  }

  Future<void> _initGoogle() async {
    final ios = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    try {
      await (_googleInit ??= GoogleSignIn.instance.initialize(
        clientId: kIsWeb ? googleWebClientId : (ios ? googleIosClientId : null),
        serverClientId: kIsWeb ? null : googleWebClientId,
      ));
    } catch (e) {
      // A failed init would otherwise be cached and rethrown on every tap.
      _googleInit = null;
      throw AuthException('invalid_google_token', 'initialize: $e');
    }
  }

  /// Opens Google's account picker, then signs in to Supabase. Not on the web: see [googleWebSignIns].
  Future<AuthUser> signInWithGoogle() async {
    final g = GoogleSignIn.instance;
    await _initGoogle();
    if (!g.supportsAuthenticate()) throw const AuthException('google_unsupported');
    final String? idToken;
    try {
      idToken = (await g.authenticate()).authentication.idToken;
    } on GoogleSignInException catch (e) {
      // Credential Manager also reports failures after an account is picked (e.g. "[16] Account reauth failed") as
      // canceled, so a silent return looked like a dead button: always say it didn't finish.
      final detail = '${e.code.name}: ${e.description ?? '-'}';
      throw AuthException(
        e.code == GoogleSignInExceptionCode.canceled ? 'google_canceled' : 'invalid_google_token',
        detail,
      );
    } catch (e) {
      // PlatformException etc. from the plugin: never let it escape silently.
      throw AuthException('invalid_google_token', '$e');
    }
    if (idToken == null) throw const AuthException('invalid_google_token');
    return google(idToken);
  }

  /// Web: Google's SDK signs in only from its own rendered button (googleWebButton), never from a call. Listening
  /// initializes it; each sign-in from the button then comes out as a Supabase user, each failure as an
  /// [AuthException] error event (the stream stays open for the next try).
  Stream<AuthUser> googleWebSignIns() async* {
    await _initGoogle();
    yield* GoogleSignIn.instance.authenticationEvents
        .handleError(
          (Object e) => switch (e) {
            GoogleSignInException(:final code, :final description) => throw AuthException(
              'invalid_google_token',
              '${code.name}: ${description ?? '-'}',
            ),
            _ => throw e,
          },
          test: (e) => e is GoogleSignInException,
        )
        .asyncExpand((event) async* {
          if (event is! GoogleSignInAuthenticationEventSignIn) return;
          final idToken = event.user.authentication.idToken;
          if (idToken == null) throw const AuthException('invalid_google_token');
          yield await google(idToken);
        });
  }

  /// Signs in with a Google ID token (from google_sign_in, issued for the web client ID).
  Future<AuthUser> google(String idToken) async {
    try {
      return await _signIn('/auth/v1/token?grant_type=id_token', {'provider': 'google', 'id_token': idToken});
    } on AuthException catch (e) {
      throw e.code == 'network' ? e : const AuthException('invalid_google_token');
    }
  }

  /// User of the saved session, or null when there is none or it expired.
  Future<AuthUser?> restore() async {
    if (await _store.read(key: _tokenKey) == null) return null;
    try {
      return _user((await _authed('GET', '/auth/v1/user'))! as Map<String, dynamic>);
    } on AuthException {
      // ponytail: offline start falls back to Splash; cache the user locally when offline mode matters.
      return null;
    }
  }

  Future<void> logout() async {
    final token = await _store.read(key: _tokenKey);
    await _clear();
    if (token == null) return;
    try {
      await _send('POST', '/auth/v1/logout', token: token);
    } on AuthException {
      // Tokens are already gone locally; the server session expires on its own.
    }
  }

  /// Signed-in call; the decoded JSON body, null for 204. `unauthorized` without a session.
  /// `/sync/<table>` keeps the old backend's contract: POST {rows} runs the table's push RPC, GET pages
  /// through rows newer than `since` by server updated_at.
  Future<Object?> request(String method, String path, {Object? json}) {
    final uri = Uri.parse(path);
    if (uri.pathSegments case ['sync', final table]) {
      if (method == 'POST') return _authed('POST', '/rest/v1/rpc/sync_push_$table', json: json);
      final q = uri.queryParameters;
      final rest = Uri(
        path: '/rest/v1/$table',
        queryParameters: {
          'select': '*',
          'order': 'updated_at,${_tieBreak[table] ?? 'id'}',
          'limit': q['limit'] ?? '1000',
          'offset': q['offset'] ?? '0',
          if (q['since'] case final since?) 'updated_at': 'gt.$since',
        },
      );
      return _authed(method, rest.toString());
    }
    return _authed(method, path, json: json);
  }

  /// Order after updated_at: the primary key after user_id, as in the old engine.
  static const _tieBreak = {'user_settings': 'key', 'user_daily_stats': 'date,device_id'};

  Future<AuthUser> _signIn(String path, Map<String, String> json) async {
    final body = await _send('POST', path, json: json);
    if (body['access_token'] == null) throw const AuthException('confirm_email');
    await _save(body);
    return _user(body['user'] as Map<String, dynamic>);
  }

  Future<void> _save(Map<String, dynamic> session) async {
    await _store.write(key: _tokenKey, value: session['access_token'] as String);
    await _store.write(key: _refreshKey, value: session['refresh_token'] as String);
  }

  Future<void> _clear() async {
    await _store.delete(key: _tokenKey);
    await _store.delete(key: _refreshKey);
  }

  /// With the saved access token; an expired one is refreshed once and the call retried.
  Future<Object?> _authed(String method, String path, {Object? json}) async {
    final token = await _store.read(key: _tokenKey);
    if (token == null) throw const AuthException('unauthorized');
    try {
      return await _sendAny(method, path, token: token, json: json);
    } on AuthException catch (e) {
      if (e.code != 'unauthorized') rethrow;
      return _sendAny(method, path, token: await (_refreshing ??= _refresh()), json: json);
    }
  }

  /// One refresh at a time: Supabase rotates the refresh token on use.
  Future<String> _refresh() async {
    try {
      final refresh = await _store.read(key: _refreshKey);
      final Map<String, dynamic> body;
      try {
        // No refresh token: a session from before Supabase (the Go backend's token).
        if (refresh == null) throw const AuthException('unauthorized');
        body = await _send('POST', '/auth/v1/token?grant_type=refresh_token', json: {'refresh_token': refresh});
      } on AuthException catch (e) {
        if (e.code == 'network') rethrow;
        await _clear();
        throw const AuthException('unauthorized');
      }
      await _save(body);
      return body['access_token'] as String;
    } finally {
      _refreshing = null;
    }
  }

  AuthUser _user(Map<String, dynamic> j) => AuthUser(j['id'] as String, j['email'] as String);

  Future<Map<String, dynamic>> _send(String method, String path, {String? token, Object? json}) async =>
      (await _sendAny(method, path, token: token, json: json) ?? const <String, dynamic>{}) as Map<String, dynamic>;

  Future<Object?> _sendAny(String method, String path, {String? token, Object? json}) async {
    final req = http.Request(method, Uri.parse('$_base$path'));
    req.headers['apikey'] = _key;
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    if (json != null) {
      req.headers['Content-Type'] = 'application/json';
      req.body = jsonEncode(json);
    }
    final http.Response res;
    try {
      // The whole response, body included, so a stalled download can't hang a caller forever.
      res = await _http.send(req).then(http.Response.fromStream).timeout(const Duration(seconds: 15));
    } on Exception {
      throw const AuthException('network');
    }
    if (res.statusCode == 204 || res.bodyBytes.isEmpty) return null;
    final Object? body;
    try {
      // JSON is UTF-8; without a charset header res.body would decode it as Latin-1.
      body = jsonDecode(utf8.decode(res.bodyBytes));
    } on FormatException {
      throw const AuthException('internal');
    }
    if (res.statusCode >= 400) throw AuthException(_code(res.statusCode, body));
    return body;
  }

  /// Supabase Auth names the error in `error_code` (older routes: `error`); PostgREST puts a SQLSTATE or
  /// PGRST code in `code`.
  static String _code(int status, Object? body) {
    final m = body is Map ? body : const {};
    return switch (m['error_code'] ?? m['error']) {
      'invalid_credentials' || 'invalid_grant' => 'invalid_credentials',
      'user_already_exists' || 'email_exists' => 'email_exists',
      'weak_password' => 'weak_password',
      'email_address_invalid' || 'validation_failed' => 'invalid_email',
      'otp_expired' => 'invalid_code',
      'over_email_send_rate_limit' || 'over_request_rate_limit' => 'rate_limited',
      'bad_jwt' || 'session_not_found' || 'session_expired' || 'no_authorization' => 'unauthorized',
      _ when status == 401 => 'unauthorized',
      // A row the database refused (bad data, broken constraint): retrying won't help.
      _ when m['code'] is String && (status == 400 || status == 409) => 'invalid_rows',
      _ => 'internal',
    };
  }
}
