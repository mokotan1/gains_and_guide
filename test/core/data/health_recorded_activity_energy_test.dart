import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/data/health_recorded_activity_energy.dart';
import 'package:health/health.dart';

class _Health extends Fake implements Health {
  final records = <HealthDataType, List<HealthDataPoint>>{};

  @override
  Future<bool> hasPermissions(List<HealthDataType> types,
          {List<HealthDataAccess>? permissions}) async =>
      true;

  @override
  Future<List<HealthDataPoint>> getHealthDataFromTypes({
    required List<HealthDataType> types,
    Map<HealthDataType, HealthDataUnit>? preferredUnits,
    required DateTime startTime,
    required DateTime endTime,
    List<RecordingMethod> recordingMethodsToFilter = const [],
  }) async =>
      records[types.single] ?? [];
}

void main() {
  test('같은 기기의 걸음 구간이 거리를 모두 덮을 때만 걷기로 계산한다', () async {
    final health = _Health();
    final start = DateTime(2026, 12, 14, 8);
    HealthDataPoint record(HealthDataType type, int from, int to,
            {String source = 'watch'}) =>
        HealthDataPoint(
          uuid: '$type-$source-$from',
          value: NumericHealthValue(numericValue: 2400),
          type: type,
          unit: type == HealthDataType.STEPS
              ? HealthDataUnit.COUNT
              : HealthDataUnit.METER,
          dateFrom: start.add(Duration(minutes: from)),
          dateTo: start.add(Duration(minutes: to)),
          sourcePlatform: HealthPlatformType.googleHealthConnect,
          sourceDeviceId: source,
          sourceId: source,
          sourceName: source,
        );
    health.records[HealthDataType.DISTANCE_DELTA] = [
      record(HealthDataType.DISTANCE_DELTA, 0, 30)
    ];
    Future<double?> walking(HealthDataPoint second) async {
      health.records[HealthDataType.STEPS] = [
        record(HealthDataType.STEPS, 0, 15),
        second
      ];
      final result = await estimateHealthActivityKcal(
          health: health,
          start: start,
          end: start.add(const Duration(hours: 1)),
          bodyMassKg: 75);
      return result.walkingKcal;
    }

    expect(
        await walking(record(HealthDataType.STEPS, 15, 30)), closeTo(105, .01));
    expect(await walking(record(HealthDataType.STEPS, 16, 30)), isNull);
    expect(await walking(record(HealthDataType.STEPS, 15, 30, source: 'phone')),
        isNull);
  });
}
