import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/records/data/records_api.dart';
import 'package:gains_and_guide/features/records/data/records_oauth.dart';
import 'package:gains_and_guide/features/records/data/records_sync.dart';
import 'package:gains_and_guide/features/records/presentation/records_screen.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Uri _destination(RecordsProvider provider) =>
    Uri.https(provider.host, provider.paths.first, {
      'state': 'synthetic',
      'redirect_uri': '$recordsUrl/auth/v1/callback',
      'client_id': 'sample',
      'response_type': 'code',
    });

http.Response _token(String provider) => http.Response(
    jsonEncode({
      'access_token': 'example-access',
      'token_type': 'bearer',
      'refresh_token': 'example-refresh',
      'provider_token': 'unneeded',
      'expires_in': 3600,
      'user': {
        'id': '12345678-1111-4111-8111-111111111111',
        'email': provider == 'google' ? 'sample@example.invalid' : '',
        'aud': 'authenticated',
        'created_at': '2026-12-23T00:00:00Z',
        'app_metadata': {'provider': provider},
        'user_metadata': {},
      },
    }),
    200,
    headers: {'content-type': 'application/json'});

final _owner = StateProvider((ref) => 'a');

void main() {
  testWidgets('저장된 로그인 없는 사용자는 시작할 때 인증 타이머를 만들지 않는다', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final scope = ProviderContainer(overrides: [
      userIdentityProvider.overrideWithValue(const TokenUserIdentity('local')),
    ]);
    addTearDown(scope.dispose);
    await scope.read(restoreRecordsProvider.future);
    expect(scope.exists(recordsClientProvider), isFalse);
    expect(scope.exists(recordsSyncProvider), isFalse);
  });
  test('등록한 로그인만 표시하고 잘못된 설정은 무시한다', () {
    expect(configuredProviders(null), isEmpty);
    expect(configuredProviders({}), isEmpty);
    expect(configuredProviders({'email': true, 'google': true, 'kakao': true}),
        RecordsProvider.values);
    expect(
        configuredProviders({'email': true, 'custom:naver': false}), isEmpty);
    expect(
        configuredProviders({'email': true, 'custom:naver': 'true'}), isEmpty);
    expect(
        configuredProviders({
          'google': false,
          'kakao': true,
          'custom:naver': true,
          'other': true
        }),
        [RecordsProvider.kakao, RecordsProvider.naver]);
  });
  for (final provider in RecordsProvider.values) {
    test('${provider.label} 로그인은 고정 제공자·콜백으로 PKCE를 시작하고 로그인 코드만 교환한다',
        () async {
      final links = StreamController<Uri>.broadcast();
      addTearDown(links.close);
      final requests = <http.Request>[];
      final opened = <Uri>[];
      final target = _destination(provider);
      final login = RecordsLogin(
        links: links.stream,
        client: MockClient((request) async {
          requests.add(request);
          if (request.url.path.endsWith('/authorize')) {
            if (provider == RecordsProvider.google) {
              return http.Response(jsonEncode({'url': target.toString()}), 200);
            }
            return http.Response('', 302, headers: {
              'location': provider == RecordsProvider.kakao
                  ? '$target&scope='
                  : target.toString()
            });
          }
          return _token(provider.id);
        }),
        open: (url) async {
          opened.add(url);
          links.add(Uri.parse(
              'com.gainsandguide.records://other/callback?code=wrong'));
          links.add(Uri.parse('$recordsCallback/other?code=wrong'));
          links.add(Uri.parse('$recordsCallback?code=expected'));
          links.add(Uri.parse('$recordsCallback?code=duplicate'));
          return true;
        },
      );
      final result = await login.start(provider);
      expect(requests, hasLength(2));
      final authorize = requests.first;
      expect(authorize.followRedirects, isFalse);
      expect(authorize.url.origin, recordsUrl);
      expect(authorize.headers['apikey'], recordsKey);
      expect(authorize.url.queryParameters['provider'], provider.id);
      expect(authorize.url.queryParameters['redirect_to'], recordsCallback);
      expect(authorize.url.queryParameters['code_challenge_method'], 's256');
      expect(authorize.url.queryParameters['skip_http_redirect'], 'true');
      expect(authorize.url.queryParameters['code_challenge'], isNotEmpty);
      expect(authorize.url.queryParameters['scope'],
          provider == RecordsProvider.kakao ? '' : null);
      expect(authorize.url.queryParameters['scopes'],
          provider == RecordsProvider.naver ? 'openid' : null);
      expect(authorize.url.toString(), isNot(contains('account_email')));
      expect(opened, [target]);
      final exchange = requests.last;
      expect(exchange.url.path, '/auth/v1/token');
      expect(exchange.url.queryParameters['grant_type'], 'pkce');
      final body = jsonDecode(exchange.body);
      expect(body['auth_code'], 'expected');
      expect(body['code_verifier'], isNotEmpty);
      expect(
          recordsAccountLabel(result!.user),
          provider == RecordsProvider.google
              ? 'sample@example.invalid'
              : '${provider.label} · 12345678');
      expect(links.hasListener, isFalse);
    });
  }

  test('카카오 이메일·프로필 동의와 중복 scope를 거부한다', () {
    final target = _destination(RecordsProvider.kakao);
    Uri withScope(String scope) => target
        .replace(queryParameters: {...target.queryParameters, 'scope': scope});
    expect(
        RecordsProvider.kakao
            .allows(withScope('account_email profile_nickname')),
        isFalse);
    expect(
        RecordsProvider.kakao
            .allows(withScope('profile_nickname,profile_image')),
        isFalse);
    expect(RecordsProvider.kakao.allows(withScope('')), isTrue);
    expect(RecordsProvider.kakao.allows(Uri.parse('$target&scope=&scope=')),
        isFalse);
    expect(
        RecordsProvider.kakao.allows(Uri.parse('$target&scopes=account_email')),
        isFalse);
  });
  for (final suffix in [
    '?code=x&code=y',
    '?error=server_error',
    '#error=server_error',
    '?error=access_denied',
    '?code=x#access_token=fake'
  ]) {
    test('취소 또는 잘못된 콜백은 코드를 교환하지 않는다 ($suffix)', () async {
      final links = StreamController<Uri>.broadcast();
      addTearDown(links.close);
      var requests = 0;
      final login = RecordsLogin(
          links: links.stream,
          client: MockClient((request) async {
            requests++;
            return http.Response('', 302, headers: {
              'location': _destination(RecordsProvider.naver).toString()
            });
          }),
          open: (_) async {
            links.add(Uri.parse('$recordsCallback$suffix'));
            return true;
          });
      if (suffix.contains('access_denied')) {
        expect(await login.start(RecordsProvider.naver), isNull);
      } else {
        await expectLater(login.start(RecordsProvider.naver),
            throwsA(isA<RecordsLoginIssue>()));
      }
      expect(requests, 1);
      expect(links.hasListener, isFalse);
    });
  }

  test('임의 목적지와 비활성 제공자는 외부 브라우저로 열지 않는다', () async {
    final target = _destination(RecordsProvider.google);
    final attempts = [
      http.Response('{"error_code":"validation_failed"}', 400),
      for (final invalid in [
        target.replace(host: 'accounts.google.com.invalid'),
        target.replace(scheme: 'http'),
        target.replace(userInfo: 'redirect'),
        target.replace(path: '/redirect'),
        target.replace(queryParameters: {
          ...target.queryParameters,
          'redirect_uri': 'https://example.invalid'
        }),
        _destination(RecordsProvider.kakao),
      ])
        http.Response('', 302, headers: {'location': invalid.toString()})
    ];
    final opened = <Uri>[];
    for (final result in attempts) {
      final login = RecordsLogin(
        links: const Stream.empty(),
        client: MockClient((_) async => result),
        open: (url) async {
          opened.add(url);
          return true;
        },
      );
      await expectLater(login.start(RecordsProvider.google),
          throwsA(isA<RecordsLoginIssue>()));
    }
    expect(opened, isEmpty);
  });

  testWidgets('미설정 안내, 취소 및 재시도, 계정 전환, 이메일 없는 로그인', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(360, 920);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final links = StreamController<Uri>.broadcast();
    addTearDown(links.close);
    var enabled = false;
    var exchanges = 0;
    final client = SupabaseClient('https://example.invalid', 'sample',
        authOptions: const AuthClientOptions(autoRefreshToken: false));
    final scope = ProviderContainer(overrides: [
      userIdentityProvider
          .overrideWith((ref) => TokenUserIdentity(ref.watch(_owner))),
      recordsClientProvider.overrideWith((ref) {
        ref.onDispose(client.dispose);
        return client;
      }),
      availableLogins.overrideWith((ref) async => RecordsProvider.values),
      recordsLoginFactory.overrideWithValue(() => RecordsLogin(
            links: links.stream,
            client: MockClient((req) async {
              if (!enabled) return http.Response('{}', 400);
              if (req.url.path.endsWith('/authorize')) {
                return http.Response('', 302, headers: {
                  'location': _destination(RecordsProvider.naver).toString()
                });
              }
              exchanges++;
              return _token('custom:naver');
            }),
            open: (_) async => true,
          )),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: scope, child: const MaterialApp(home: RecordsScreen())));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(tester.getBottomLeft(find.text('로그인')).dy,
        lessThan(tester.getTopLeft(find.text('Google 계정으로 로그인')).dy));
    await tap('Google 계정으로 로그인');
    expect(find.textContaining('아직 설정되지 않았어요'), findsOneWidget);
    expect(find.text('로그인'), findsOneWidget);
    enabled = true;
    await tap('네이버 로그인');
    await tap('로그인 취소');
    links.add(Uri.parse('$recordsCallback?code=cancelled'));
    await tester.pump();
    expect(exchanges, 0);
    await tap('네이버 로그인');
    scope.read(_owner.notifier).state = 'b';
    await tester.pumpAndSettle();
    links.add(Uri.parse('$recordsCallback?code=stale'));
    await tester.pumpAndSettle();
    expect(exchanges, 0);
    await tap('네이버 로그인');
    links.add(Uri.parse('$recordsCallback?code=valid'));
    await tester.pumpAndSettle();
    expect(exchanges, 1);
    expect(find.text('네이버 · 12345678'), findsOneWidget);
    expect(client.auth.currentSession!.providerToken, isNull);
    expect(find.text('기록 비교'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    scope.dispose();
    await tester.pumpAndSettle();
  });
}
