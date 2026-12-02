import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart' show GoogleSignInExceptionCode;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kotobana/core/api/auth_api.dart';

const _user = '{"id":"0b5c6f4e-2a71-4f0e-9d8a-3c1e5b7a9d20","email":"rin@example.com"}';
String _session(String access, String refresh) =>
    '{"access_token":"$access","refresh_token":"$refresh","token_type":"bearer","expires_in":3600,"user":$_user}';

void main() {
  test('login saves the session, restore uses it, logout clears it', () async {
    FlutterSecureStorage.setMockInitialValues({});
    String? sentAuth;
    final keys = <String?>{};
    final api = AuthApi(
      baseUrl: 'http://api',
      apiKey: 'K',
      client: MockClient((req) async {
        keys.add(req.headers['apikey']);
        switch (req.url.path) {
          case '/auth/v1/token':
            expect(req.url.queryParameters['grant_type'], 'password');
            final b = jsonDecode(req.body) as Map;
            if (b['password'] != 'hanami123') {
              return http.Response(
                '{"code":400,"error_code":"invalid_credentials","msg":"Invalid login credentials"}',
                400,
              );
            }
            return http.Response(_session('A1', 'R1'), 200);
          case '/auth/v1/user':
            sentAuth = req.headers['Authorization'];
            return sentAuth == 'Bearer A1'
                ? http.Response(_user, 200)
                : http.Response('{"code":403,"error_code":"bad_jwt","msg":"invalid JWT"}', 403);
          case '/auth/v1/logout':
            return http.Response('', 204);
        }
        return http.Response('{"code":404}', 404);
      }),
    );

    await expectLater(
      api.login('rin@example.com', 'wrong-pass'),
      throwsA(isA<AuthException>().having((e) => e.code, 'code', 'invalid_credentials')),
    );
    expect(await api.restore(), isNull);

    final user = await api.login(' rin@example.com ', 'hanami123');
    expect(user.email, 'rin@example.com');
    expect((await api.restore())?.id, '0b5c6f4e-2a71-4f0e-9d8a-3c1e5b7a9d20');
    expect(sentAuth, 'Bearer A1');
    expect(keys, {'K'});

    await api.logout();
    expect(await api.restore(), isNull);
  });

  test('an expired access token is refreshed once and the call retried', () async {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'OLD', 'auth_refresh': 'R1'});
    var refreshes = 0;
    final api = AuthApi(
      baseUrl: 'http://api',
      client: MockClient((req) async {
        if (req.url.path == '/auth/v1/token') {
          expect(req.url.queryParameters['grant_type'], 'refresh_token');
          expect((jsonDecode(req.body) as Map)['refresh_token'], 'R1');
          refreshes++;
          return http.Response(_session('NEW', 'R2'), 200);
        }
        return req.headers['Authorization'] == 'Bearer NEW'
            ? http.Response('[]', 200)
            : http.Response('{"code":"PGRST303","message":"JWT expired"}', 401);
      }),
    );
    // Two syncs at once share one refresh: the refresh token is single use.
    await Future.wait([api.request('GET', '/sync/user_bookmarks'), api.request('GET', '/sync/user_srs_cards')]);
    expect(refreshes, 1);
  });

  test('a refused refresh signs out', () async {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'OLD', 'auth_refresh': 'R1'});
    final api = AuthApi(
      baseUrl: 'http://api',
      client: MockClient((req) async {
        if (req.url.path == '/auth/v1/token') {
          return http.Response(
            '{"code":400,"error_code":"refresh_token_not_found","msg":"Invalid Refresh Token"}',
            400,
          );
        }
        return http.Response('{"code":403,"error_code":"bad_jwt","msg":"invalid JWT"}', 403);
      }),
    );
    expect(await api.restore(), isNull);
    await expectLater(
      api.request('GET', '/sync/user_bookmarks'),
      throwsA(isA<AuthException>().having((e) => e.code, 'code', 'unauthorized')),
    );
  });

  test('sync push runs the table RPC; pull pages by updated_at; a refused row is invalid_rows', () async {
    FlutterSecureStorage.setMockInitialValues({'auth_token': 'T', 'auth_refresh': 'R'});
    final seen = <http.Request>[];
    final api = AuthApi(
      baseUrl: 'http://api',
      client: MockClient((req) async {
        seen.add(req);
        if (req.method == 'POST' && (jsonDecode(req.body) as Map)['rows'] == 'bad') {
          return http.Response('{"code":"22P02","message":"invalid input syntax"}', 400);
        }
        return http.Response(req.method == 'POST' ? '2' : '[]', 200);
      }),
    );

    expect(await api.request('POST', '/sync/user_daily_stats', json: {'rows': []}), 2);
    expect(seen.last.url.path, '/rest/v1/rpc/sync_push_user_daily_stats');
    expect(jsonDecode(seen.last.body), {'rows': []});

    await api.request('GET', '/sync/user_daily_stats?limit=1000&offset=1000&since=2026-11-29T01%3A00%3A00.000Z');
    expect(seen.last.url.path, '/rest/v1/user_daily_stats');
    expect(seen.last.url.queryParameters, {
      'select': '*',
      'order': 'updated_at,date,device_id',
      'limit': '1000',
      'offset': '1000',
      'updated_at': 'gt.2026-11-29T01:00:00.000Z',
    });
    expect(seen.last.headers['Authorization'], 'Bearer T');

    await api.request('GET', '/sync/user_bookmarks?limit=1000&offset=0');
    expect(seen.last.url.queryParameters['order'], 'updated_at,id');
    expect(seen.last.url.queryParameters.containsKey('updated_at'), isFalse);

    await expectLater(
      api.request('POST', '/sync/user_bookmarks', json: {'rows': 'bad'}),
      throwsA(isA<AuthException>().having((e) => e.code, 'code', 'invalid_rows')),
    );
  });

  test('google sends the ID token and saves the session', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = AuthApi(
      baseUrl: 'http://api',
      client: MockClient((req) async {
        if (req.url.path == '/auth/v1/user') return http.Response(_user, 200);
        expect(req.url.queryParameters['grant_type'], 'id_token');
        final b = jsonDecode(req.body) as Map;
        expect(b['provider'], 'google');
        if (b['id_token'] != 'good') {
          return http.Response('{"code":400,"error_code":"validation_failed","msg":"Bad ID token"}', 400);
        }
        return http.Response(_session('G1', 'GR'), 200);
      }),
    );

    await expectLater(
      api.google('bad'),
      throwsA(isA<AuthException>().having((e) => e.message, 'message', 'Google sign-in failed. Please try again.')),
    );
    expect((await api.google('good')).email, 'rin@example.com');
    expect(await api.restore(), isNotNull);
  });

  test('register maps taken emails, and asks to confirm when no session comes back', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = AuthApi(
      baseUrl: 'http://api',
      client: MockClient((req) async {
        final email = (jsonDecode(req.body) as Map)['email'];
        if (email == 'taken@example.com') {
          return http.Response('{"code":422,"error_code":"user_already_exists","msg":"User already registered"}', 422);
        }
        if (email == 'confirm@example.com') return http.Response(_user, 200); // "Confirm email" on: user, no session
        return http.Response(_session('A', 'R'), 200);
      }),
    );
    await expectLater(
      api.register('taken@example.com', 'hanami123'),
      throwsA(isA<AuthException>().having((e) => e.code, 'code', 'email_exists')),
    );
    await expectLater(
      api.register('confirm@example.com', 'hanami123'),
      throwsA(isA<AuthException>().having((e) => e.code, 'code', 'confirm_email')),
    );
    expect((await api.register('new@example.com', 'hanami123')).id, '0b5c6f4e-2a71-4f0e-9d8a-3c1e5b7a9d20');
  });

  test('unreachable server maps to network error', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = AuthApi(baseUrl: 'http://api', client: MockClient((_) => throw http.ClientException('down')));
    await expectLater(
      api.register('a@b.co', 'hanami123'),
      throwsA(isA<AuthException>().having((e) => e.code, 'code', 'network')),
    );
  });

  test('forgot sends the email; reset verifies the code, signs in and sets the password', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final sent = <String, Map>{};
    String? passwordAuth;
    final api = AuthApi(
      baseUrl: 'http://api',
      client: MockClient((req) async {
        final b = jsonDecode(req.body) as Map;
        sent[req.url.path] = b;
        switch (req.url.path) {
          case '/auth/v1/recover':
            return http.Response('{}', 200);
          case '/auth/v1/verify':
            if (b['token'] != '123456') {
              return http.Response(
                '{"code":403,"error_code":"otp_expired","msg":"Token has expired or is invalid"}',
                403,
              );
            }
            return http.Response(_session('V1', 'VR'), 200);
          case '/auth/v1/user':
            passwordAuth = req.headers['Authorization'];
            return http.Response(_user, 200);
        }
        return http.Response('{"code":404}', 404);
      }),
    );

    await api.forgotPassword(' rin@example.com ');
    expect(sent['/auth/v1/recover'], {'email': 'rin@example.com'});
    await expectLater(
      api.resetPassword('rin@example.com', '000000', 'sakura456'),
      throwsA(isA<AuthException>().having((e) => e.message, 'message', 'That code is wrong or has expired.')),
    );
    expect((await api.resetPassword('rin@example.com', ' 123456 ', 'sakura456')).email, 'rin@example.com');
    expect(sent['/auth/v1/verify'], {'type': 'recovery', 'email': 'rin@example.com', 'token': '123456'});
    expect(sent['/auth/v1/user'], {'password': 'sakura456'});
    expect(passwordAuth, 'Bearer V1');
  });

  test('defaults to the Supabase project', () {
    expect(defaultApiBase(), 'https://lfrxpggovgwumkyavajl.supabase.co');
  });

  test('google errors: real cancel is silent, misconfigured app is reported', () {
    String? code(GoogleSignInExceptionCode c, [String? d]) => AuthApi.googleErrorCode(c, d);
    expect(code(GoogleSignInExceptionCode.canceled, 'activity is cancelled by the user.'), isNull);
    expect(code(GoogleSignInExceptionCode.canceled), isNull);
    // Credential Manager's "cancel" for an unregistered SHA-1 / package name.
    expect(code(GoogleSignInExceptionCode.canceled, '[16] Account reauth failed.'), 'google_config');
    expect(code(GoogleSignInExceptionCode.unknownError, '[28444] Developer console is not set up correctly.'), 'google_config');
    expect(code(GoogleSignInExceptionCode.clientConfigurationError), 'google_config');
    expect(code(GoogleSignInExceptionCode.providerConfigurationError), 'google_config');
    expect(code(GoogleSignInExceptionCode.interrupted), 'invalid_google_token');
    expect(const AuthException('google_config').message, contains("isn't set up"));
  });
}
