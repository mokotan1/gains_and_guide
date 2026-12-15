import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:health/health.dart';
import 'package:gains_and_guide/core/domain/health/cardio_remote_sync.dart';
import 'package:gains_and_guide/core/domain/repositories/cardio_history_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/data/health_cardio_sync_repository_impl.dart';

class _Health extends Fake implements Health {
  List<HealthDataType> requested = [];
  bool fullAccess = true;
  bool optionalAccess = false;
  List<HealthDataPoint> workouts = [];
  DateTime? start;

  @override
  Future<void> configure() async {}

  @override
  Future<HealthConnectSdkStatus> getHealthConnectSdkStatus() async =>
      HealthConnectSdkStatus.sdkAvailable;

  @override
  Future<bool> requestAuthorization(List<HealthDataType> types,
      {List<HealthDataAccess>? permissions}) async {
    requested = types;
    return true;
  }

  @override
  Future<bool> hasPermissions(List<HealthDataType> types,
          {List<HealthDataAccess>? permissions}) async =>
      fullAccess &&
      (optionalAccess ||
          (!types.contains(HealthDataType.HEART_RATE) &&
              !types.contains(HealthDataType.ACTIVE_ENERGY_BURNED)));

  @override
  Future<List<HealthDataPoint>> getHealthDataFromTypes({
    required List<HealthDataType> types,
    Map<HealthDataType, HealthDataUnit>? preferredUnits,
    required DateTime startTime,
    required DateTime endTime,
    List<RecordingMethod> recordingMethodsToFilter = const [],
  }) async {
    expect(types, [HealthDataType.WORKOUT]);
    start = startTime;
    return workouts;
  }
}

class _History extends Fake
    implements CardioHistoryRepository, CardioRemoteSync {
  List<Map<String, dynamic>> saved = [
    {'source': 'health'}
  ];
  int pushes = 0;
  @override
  Future<List<Map<String, dynamic>>> getHistoryForDateRange(
          String startDate, String endDate) async =>
      saved;

  @override
  Future<void> replaceCardioBySourceInDateRange(String userId, String startDate,
      String endDate, String source, List<Map<String, dynamic>> rows) async {
    expect(source, 'health');
    saved = rows;
  }

  @override
  Future<void> pushHealthCardioWindow(
      {required String userId,
      required String startDate,
      required String endDate,
      required List<Map<String, dynamic>> rows}) async {
    expect(saved, rows);
    pushes++;
  }
}

HealthDataPoint _session(String id, HealthWorkoutActivityType kind,
    {int seconds = 2400, int? meters, int? kcal}) {
  final time = DateTime.now().subtract(const Duration(hours: 2));
  return HealthDataPoint(
      uuid: id,
      value: WorkoutHealthValue(
          workoutActivityType: kind,
          totalDistance: meters,
          totalDistanceUnit: HealthDataUnit.METER,
          totalEnergyBurned: kcal,
          totalEnergyBurnedUnit: HealthDataUnit.KILOCALORIE),
      type: HealthDataType.WORKOUT,
      unit: HealthDataUnit.MINUTE,
      dateFrom: time,
      dateTo: time.add(Duration(seconds: seconds)),
      sourcePlatform: HealthPlatformType.googleHealthConnect,
      sourceDeviceId: 'device',
      sourceId: 'source',
      sourceName: 'test');
}

void main() {
  group('Android 운동 동기화', () {
    late _Health health;
    late _History history;
    late HealthCardioSyncRepositoryImpl sync;
    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      health = _Health();
      history = _History();
      sync = HealthCardioSyncRepositoryImpl(
          health: health,
          cardioHistoryRepository: history,
          remoteSync: history);
    });
    tearDown(() => debugDefaultTargetPlatformOverride = null);

    test('심박 없이도 겹친 걷기와 러닝을 구분하고 UUID 중복만 제거한다', () async {
      health.workouts = [
        _session('walk', HealthWorkoutActivityType.WALKING),
        _session('run', HealthWorkoutActivityType.RUNNING_TREADMILL,
            meters: 5102, kcal: 341),
        _session('run', HealthWorkoutActivityType.RUNNING_TREADMILL,
            meters: 5102, kcal: 341),
        _session('short', HealthWorkoutActivityType.RUNNING, seconds: 30),
        _session('walk2', HealthWorkoutActivityType.WALKING_TREADMILL,
            seconds: 90),
      ];
      final result = await sync.syncCardioFromHealth(userId: 'a');
      expect(result.sessionsImported, 4);
      expect(health.requested, isEmpty);
      expect(health.start,
          DateTime(health.start!.year, health.start!.month, health.start!.day));
      expect(history.saved.map((r) => r['cardio_name']), [
        'HealthSync|걷기',
        'HealthSync|런닝머신',
        'HealthSync|달리기',
        'HealthSync|걷기'
      ]);
      expect(
          history.saved.map((r) => r['duration_minutes']), [40, 40, 0.5, 1.5]);
      expect(history.saved.first['distance_km'], isNull);
      expect(history.saved[1]['distance_km'], 5.102);
      expect(history.saved[1]['calories'], 341);
      expect(history.pushes, 1);
    });

    test('수동 동기화는 아직 없는 권한만 요청한다', () async {
      await sync.syncCardioFromHealth(userId: 'a', requestPermissions: true);
      expect(health.requested,
          [HealthDataType.ACTIVE_ENERGY_BURNED, HealthDataType.HEART_RATE]);
      health.requested = [];
      health.optionalAccess = true;
      await sync.syncCardioFromHealth(userId: 'a', requestPermissions: true);
      expect(health.requested, isEmpty);
    });

    test('권한 일부만 승인한 경우 기존 구간을 건드리지 않는다', () async {
      health.fullAccess = false;
      final result = await sync.syncCardioFromHealth(userId: 'a');
      expect(result.success, isFalse);
      expect(health.requested, isEmpty);
      expect(health.start, isNull);
      expect(history.saved, hasLength(1));
      expect(history.pushes, 0);
    });

    test('기존 기록이 있는데 조회 결과가 비면 로컬·원격 기록을 보존한다', () async {
      final result = await sync.syncCardioFromHealth(userId: 'a');
      expect(result.success, isFalse);
      expect(health.start, isNotNull);
      expect(history.saved, hasLength(1));
      expect(history.pushes, 0);
    });
  });

  group('healthCardioSyncFailureFromError', () {
    test(
        'MissingPluginException maps to friendly message without raw exception',
        () {
      final result = healthCardioSyncFailureFromError(
        MissingPluginException('getDeviceInfo'),
        StackTrace.empty,
      );
      expect(result.success, false);
      expect(result.sessionsImported, 0);
      expect(result.message, kHealthPluginMissingUserMessage);
      expect(result.message, isNot(contains('MissingPluginException')));
    });

    test('technical errors stay out of the UI', () {
      final result = healthCardioSyncFailureFromError(
        StateError('bad'),
        StackTrace.empty,
      );
      expect(result.success, false);
      expect(result.message, contains('동기화에 실패했습니다'));
      expect(result.message, isNot(contains('Bad state')));
    });
  });
}
