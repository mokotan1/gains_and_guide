import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/records/data/records_api.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('인증 메일 요청과 로그인 후 사용자 지정 필드 없이 두 REST RPC를 사용한다', () async {
    const user = {
      'id': '11111111-1111-4111-8111-111111111111',
      'email': 'example@example.invalid',
      'aud': 'authenticated',
      'created_at': '2026-12-23T00:00:00Z',
      'app_metadata': {},
      'user_metadata': {}
    };
    const record = {
      'kind': 'goal',
      'id': 'goal',
      'date': '1970-01-01',
      'data': {'mode': 'fixed', 'fixed': 1800, 'factor': 1.3, 'deficit': 300}
    };
    final paths = <String>[];
    final transport = MockClient((request) async {
      final uri = request.url;
      paths.add(uri.path);
      final input = jsonDecode(request.body) as Map;
      http.Response ok(Object data) => http.Response(jsonEncode(data), 200,
          request: request, headers: {'content-type': 'application/json'});
      if (uri.path == '/auth/v1/signup') {
        expect(input['code_challenge'], isNotEmpty);
        return ok(user);
      }
      if (uri.path == '/auth/v1/token') {
        expect(uri.queryParameters['grant_type'], 'password');
        return ok({
          'access_token': 'example-access',
          'token_type': 'bearer',
          'refresh_token': 'example-refresh',
          'expires_in': 3600,
          'user': user
        });
      }
      expect(request.headers['Authorization'], 'Bearer example-access');
      final payload = input['p_input'] as Map;
      expect(payload.containsKey('user_id'), isFalse);
      if (uri.path == '/rest/v1/rpc/save_record_v1') {
        expect(payload['expected_version'], 0);
        expect(payload['data'], record['data']);
        expect(payload['request_id'], isNotEmpty);
        return ok({'version': 1});
      }
      expect(uri.path, '/rest/v1/rpc/read_records_v1');
      expect(payload, {'date': '2026-12-23'});
      return ok({
        'records': [
          {...record, 'version': 1}
        ]
      });
    });
    final client = SupabaseClient('https://example.invalid', 'test-publishable',
        httpClient: transport,
        authOptions: AuthClientOptions(
            autoRefreshToken: false, pkceAsyncStorage: RecordsAuthStorage()));
    addTearDown(client.dispose);
    await client.auth
        .signUp(email: 'example@example.invalid', password: 'example-only');
    await client.auth.signInWithPassword(
        email: 'example@example.invalid', password: 'example-only');
    await sendRecord(client, record, 0);
    final rows = await readRecords(client, '2026-12-23');
    expect(rows.single['version'], 1);
    expect(paths, hasLength(4));
  });
}
