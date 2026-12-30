import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/auth_session.dart';
import 'package:gains_and_guide/core/config/app_config.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const storage = FlutterSecureStorage();
  const config = AppConfig(
    apiBaseUrl: 'https://legacy-auth.example.test',
    defaultTimeout: Duration(milliseconds: 30),
    supabaseUrl: '',
    supabaseAnonKey: '',
  );

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  for (final worker in [false, true]) {
    test('legacy opt-in skips anonymous login when worker=$worker or URL absent',
        () async {
      var requests = 0;
      final target = AppConfig(
        apiBaseUrl: worker ? 'https://api.example.test' : '',
        useWorkerApi: worker,
        defaultTimeout: const Duration(seconds: 1),
        supabaseUrl: '',
        supabaseAnonKey: '',
      );
      await http.runWithClient(
        () => AuthSession.instance.initialize(target, requestAnonymousToken: true),
        () => MockClient((_) async {
          requests++;
          return http.Response('{}', 503);
        }),
      );
      expect(requests, 0);
      expect(AuthSession.instance.subject, startsWith('local_'));
    });
  }

  test('fresh local startup makes no legacy login request', () async {
    var requests = 0;
    await http.runWithClient(() async {
      await AuthSession.instance.initialize(config);
      expect(requests, 0);
      expect(AuthSession.instance.subject, startsWith('local_'));
      expect(AuthSession.instance.authorizationHeader, isNull);
      expect(await storage.read(key: 'api_user_subject'),
          AuthSession.instance.subject);
    },
        () => MockClient((_) async {
              requests++;
              return http.Response('{}', 503);
            }));
  });

  test('saved local owner is restored without contacting a server', () async {
    FlutterSecureStorage.setMockInitialValues({
      'api_user_subject': 'local_existing-owner',
    });
    var requests = 0;
    await http.runWithClient(() async {
      await AuthSession.instance.initialize(config);
      expect(requests, 0);
      expect(AuthSession.instance.subject, 'local_existing-owner');
      expect(AuthSession.instance.hasBearer, isFalse);
    },
        () => MockClient((_) async {
              requests++;
              return http.Response('{}', 503);
            }));
  });

  test('local identity survives repeated launches while offline', () async {
    await http.runWithClient(() async {
      await AuthSession.instance.initialize(config);
      final owner = AuthSession.instance.subject;
      await AuthSession.instance.initialize(config);
      expect(AuthSession.instance.subject, owner);
      expect(await storage.read(key: 'api_user_subject'), owner);
    }, () => MockClient((_) async => http.Response('{}', 503)));
  });

  test('existing token and owner are retained without remote login', () async {
    FlutterSecureStorage.setMockInitialValues({
      'api_user_subject': 'anon_existing-owner',
      'api_bearer_token': 'existing-test-token',
    });
    var requests = 0;
    await http.runWithClient(() async {
      await AuthSession.instance.initialize(config);
      expect(requests, 0);
      expect(AuthSession.instance.subject, 'anon_existing-owner');
      expect(AuthSession.instance.authorizationHeader,
          {'Authorization': 'Bearer existing-test-token'});
    },
        () => MockClient((_) async {
              requests++;
              return http.Response('{}', 503);
            }));
  });

  test('unresponsive legacy server cannot hold up default startup', () async {
    final pending = Completer<http.Response>();
    var requests = 0;
    await http.runWithClient(() async {
      await AuthSession.instance.initialize(config);
      expect(requests, 0);
      expect(pending.isCompleted, isFalse);
      expect(AuthSession.instance.subject, startsWith('local_'));
    },
        () => MockClient((_) {
              requests++;
              return pending.future;
            }));
  });

  test('token without an owner is not reused as a different local user',
      () async {
    FlutterSecureStorage.setMockInitialValues({
      'api_bearer_token': 'orphan-test-token',
    });
    await AuthSession.instance.initialize(config);
    expect(AuthSession.instance.subject, startsWith('local_'));
    expect(AuthSession.instance.authorizationHeader, isNull);
    expect(await storage.read(key: 'api_bearer_token'), isNull);
  });

  test('explicit legacy opt-in can create a token for a fresh installation',
      () async {
    var requests = 0;
    await http.runWithClient(() async {
      await AuthSession.instance
          .initialize(config, requestAnonymousToken: true);
      expect(requests, 1);
      expect(AuthSession.instance.subject, 'anon_new-owner');
      expect(AuthSession.instance.authorizationHeader,
          {'Authorization': 'Bearer new-test-token'});
      expect(await storage.read(key: 'api_user_subject'), 'anon_new-owner');
    },
        () => MockClient((request) async {
              requests++;
              expect(request.url.path, '/auth/anonymous');
              return http.Response(
                  jsonEncode({
                    'access_token': 'new-test-token',
                    'subject': 'anon_new-owner',
                  }),
                  200);
            }));
  });

  test('legacy opt-in never replaces an existing local record owner', () async {
    FlutterSecureStorage.setMockInitialValues({
      'api_user_subject': 'local_existing-owner',
    });
    var requests = 0;
    await http.runWithClient(() async {
      await AuthSession.instance
          .initialize(config, requestAnonymousToken: true);
      expect(AuthSession.instance.subject, 'local_existing-owner');
      expect(AuthSession.instance.hasBearer, isFalse);
      expect(requests, 0);
    },
        () => MockClient((_) async {
              requests++;
              return http.Response('{}', 503);
            }));
  });
}
