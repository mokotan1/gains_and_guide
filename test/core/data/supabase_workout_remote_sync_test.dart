import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/bootstrap/health_foreground_sync.dart';
import 'package:gains_and_guide/core/data/supabase_workout_remote_sync.dart';
import 'package:gains_and_guide/core/data/workout_history_repository_impl.dart';
import 'package:gains_and_guide/core/data/workout_remote_sync.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/domain/health/health_cardio_sync_repository.dart';
import 'package:gains_and_guide/core/domain/health/health_cardio_sync_result.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _owner = '11111111-1111-4111-8111-111111111111';
const _set = {
  'name': '스쿼트',
  'weight': 50.5,
  'sets': 1,
  'reps': 8,
  'rpe': 7,
  'date': '2026-12-01T22:19:00',
  'is_deload': 0,
  'is_failed': 1,
};

class _FailingSync extends Fake implements WorkoutRemoteSync {
  final requests = <String>[];
  @override
  Future<void> syncPending({required String userId}) {
    requests.add(userId);
    throw const SocketException('offline');
  }
}

class _SkippedCardio extends Fake implements HealthCardioSyncRepository {
  @override
  Future<HealthCardioSyncResult> syncCardioFromHealth(
          {required String userId,
          int lookbackDays = 7,
          bool requestPermissions = false}) async =>
      HealthCardioSyncResult.skipped('no health permission');
}

void main() {
  testWidgets('시작과 앱 복귀 시 건강 권한 없이도 근력 기록을 재시도한다', (tester) async {
    final sync = _FailingSync();
    await tester.pumpWidget(ProviderScope(overrides: [
      userIdentityProvider.overrideWithValue(const TokenUserIdentity(_owner)),
      workoutRemoteSyncProvider.overrideWithValue(sync),
      healthCardioSyncRepositoryProvider.overrideWithValue(_SkippedCardio()),
    ], child: const HealthForegroundSync(child: SizedBox())));
    expect(sync.requests, [_owner]);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(sync.requests, [_owner, _owner]);
  });

  group('Supabase workout history', _syncTests);
}

void _syncTests() {
  late DatabaseHelper helper;
  late Database db;
  late SupabaseClient client;
  late SupabaseWorkoutRemoteSync sync;
  late Directory directory;
  final requests = <http.Request>[];
  final remote = <String, Map<String, dynamic>>{};
  bool offline = false;
  bool loseResponse = false;
  Future<void> Function()? duringPost;

  Future<void> open() async {
    helper = await DatabaseHelper.openForTesting('${directory.path}/sets.db');
    db = await helper.database;
    sync = SupabaseWorkoutRemoteSync(client: client, databaseHelper: helper);
  }

  Future<void> signIn() => client.auth.setInitialSession(jsonEncode({
        'access_token': 'test',
        'token_type': 'bearer',
        'user': {'id': _owner}
      }));

  Future<void> push() => sync.syncPending(userId: _owner);

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('workout_sync_');
    requests.clear();
    remote.clear();
    offline = loseResponse = false;
    duringPost = null;
    client = SupabaseClient('https://example.invalid', 'test',
        httpClient: MockClient((request) async {
      requests.add(request);
      if (offline) throw const SocketException('offline');
      final params = request.url.queryParameters;
      if (request.method == 'POST') {
        final rows = jsonDecode(utf8.decode(request.bodyBytes)) as List;
        if (rows.any((r) => r['date'] == '2026-02-31')) {
          return http.Response(
              '{"code":"22008","message":"date out of range"}', 400,
              request: request);
        }
        for (final row in rows.cast<Map<String, dynamic>>()) {
          remote[row['client_row_key'] as String] = row;
        }
        final edit = duringPost;
        duringPost = null;
        await edit?.call();
      } else if (request.method == 'DELETE') {
        remote.removeWhere((key, row) =>
            params['user_id'] == 'eq.${row['user_id']}' &&
            params['client_row_key']!.contains(key));
      }
      if (loseResponse) throw const SocketException('reply lost');
      return http.Response('', 204, request: request);
    }));
    await open();
  });
  tearDown(() async {
    await client.dispose();
    await db.close();
    await directory.delete(recursive: true);
  });

  test('기존 기록 전체를 본인 세션에서만 100행씩 한 번 백필한다', () async {
    await helper.saveWorkoutHistory([
      for (var i = 0; i < 205; i++) {..._set, 'user_id': _owner},
      {..._set, 'user_id': 'other'},
      {..._set},
    ]);
    await push();
    await signIn();
    await sync.syncPending(userId: 'other');
    expect(requests, isEmpty);
    await push();
    await push();
    expect(
        requests
            .map((r) => (jsonDecode(utf8.decode(r.bodyBytes)) as List).length),
        [100, 100, 5]);
    expect(remote.length, 205);
    expect(remote.values.every((r) => r['user_id'] == _owner), isTrue);
    expect(await db.query('workout_sync', where: 'synced_at IS NULL'),
        hasLength(2));
    expect(await db.query('workout_history'), hasLength(207));
    final first = remote.values.first;
    expect(first, containsPair('name', '스쿼트'));
    expect(first['date'], '2026-12-01');
    expect(first['sets'], 1);
    expect(first['weight'], 50.5);
    expect(first['reps'], 8);
    expect(first['rpe'], 7);
    expect(first['is_deload'], false);
    expect(first['is_failed'], true);
    expect(first['is_bodyweight'], isNull);
    expect(first.containsKey('id'), isFalse);
  });

  test('백필 이후 신규 세트와 잘못된 날짜가 섞여도 실패한 행만 재시도한다', () async {
    await signIn();
    await push();
    await helper.saveWorkoutHistory([
      {..._set, 'user_id': _owner},
      {..._set, 'user_id': _owner, 'date': '2026-02-31'},
      {..._set, 'user_id': _owner},
    ]);
    await push();
    expect(remote, hasLength(2));
    final failed =
        (await db.query('workout_sync', where: 'synced_at IS NULL')).single;
    await db.update('workout_history', {'date': '2026-02-28'},
        where: 'id = ?', whereArgs: [failed['history_id']]);
    await push();
    expect(remote, hasLength(3));
    expect(remote[failed['client_row_key']]!['date'], '2026-02-28');
  });

  test('오프라인 저장과 응답 유실 후 DB를 다시 열어도 같은 키로 upsert한다', () async {
    await signIn();
    offline = true;
    final repo = WorkoutHistoryRepositoryImpl(helper,
        userIdentity: const TokenUserIdentity(_owner), remoteSync: sync);
    await repo.saveWorkoutHistory([
      {..._set}
    ]);
    await push(); // Wait for the background attempt and one more failed pass.
    expect(requests, hasLength(2));
    expect((await helper.getAllHistory()).single['weight'], 50.5);
    final state = (await db.query('workout_sync')).single;
    expect(state['synced_at'], isNull);
    offline = false;
    loseResponse = true;
    await push();
    expect(remote, hasLength(1));
    expect((await db.query('workout_sync')).single['synced_at'], isNull);
    await db.close();
    await open();
    loseResponse = false;
    await push();
    expect(requests, hasLength(4));
    for (final request in requests) {
      expect(request.url.path, '/rest/v1/workout_history');
      expect(
          request.url.queryParameters['on_conflict'], 'user_id,client_row_key');
      expect(
          request.headers['Prefer'], contains('resolution=merge-duplicates'));
    }
    expect(remote.keys.single, state['client_row_key']);
    expect((await db.query('workout_sync')).single['synced_at'], isNotNull);
  });

  test('전송 중 수정도 같은 키에 반영하고 오프라인 삭제는 재시도한다', () async {
    await signIn();
    await helper.saveWorkoutHistory([
      {..._set, 'user_id': _owner}
    ]);
    duringPost = () async {
      await db.update('workout_history', {
        'name': '프론트 스쿼트',
        'date': '2026-12-03',
        'sets': 2,
        'weight': 45.0,
        'reps': 9,
        'rpe': null,
      });
    };
    await Future.wait([push(), push()]);
    expect(requests, hasLength(2));
    final key = remote.keys.single;
    expect(remote[key]!['name'], '프론트 스쿼트');
    expect(remote[key]!['weight'], 45.0);
    expect(remote[key]!['rpe'], isNull);
    await db.delete('workout_history');
    offline = true;
    await push();
    expect(remote, hasLength(1));
    expect((await db.query('workout_sync')).single['history_id'], isNull);
    offline = false;
    await push();
    expect(requests.last.method, 'DELETE');
    expect(requests.last.url.queryParameters['user_id'], 'eq.$_owner');
    expect(requests.last.url.queryParameters['client_row_key'], contains(key));
    expect(remote, isEmpty);
    expect(await db.query('workout_sync'), isEmpty);
  });

  test('전송 도중 삭제한 행은 성공 응답 뒤에도 삭제가 전송된다', () async {
    await signIn();
    await helper.saveWorkoutHistory([
      {..._set, 'user_id': _owner}
    ]);
    duringPost = () async {
      await db.delete('workout_history');
    };
    await push();
    expect(requests.map((r) => r.method), ['POST', 'DELETE']);
    expect(remote, isEmpty);
  });

  test('세션 커밋 뒤에만 전송하며 동기 오류도 로컬 성공에 영향을 주지 않는다', () async {
    final failing = _FailingSync();
    final repo = RoutineRepository(helper, remoteSync: failing);
    Future<bool> commit(Map<String, dynamic> row) => repo.commitWorkoutSession(
        userId: _owner,
        sessionId: 'session',
        date: '2026-12-01',
        exercises: [],
        weightHistory: [row],
        cardioRows: [],
        progressions: {},
        completeDeload: false);
    await expectLater(
        commit({'invalid_column': 1}), throwsA(isA<DatabaseException>()));
    expect(failing.requests, isEmpty);
    expect(await commit({..._set}), isTrue);
    expect(failing.requests, [_owner]);
    expect(await helper.getAllHistory(), hasLength(1));
  });
}
