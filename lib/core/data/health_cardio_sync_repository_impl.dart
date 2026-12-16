import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:health/health.dart';

import '../constants/cardio_source.dart';
import '../constants/health_sync_constants.dart';
import '../domain/health/health_cardio_sync_repository.dart';
import '../domain/health/health_cardio_sync_result.dart';
import '../domain/health/health_distance_energy.dart';
import '../domain/health/health_workout_labels.dart';
import '../domain/health/heart_rate_stats.dart';
import '../domain/health/cardio_remote_sync.dart';
import '../domain/repositories/cardio_history_repository.dart';

/// 건강 동기화 중 [MissingPluginException](네이티브 플러그인 미등록 등) 시 사용자에게 보여줄 문구.
const String kHealthPluginMissingUserMessage =
    '건강 기록에 연결하지 못했어요. 앱을 다시 열어 주세요.';

/// [syncCardioFromHealth]의 예외를 결과로 변환한다. 단위 테스트용.
@visibleForTesting
HealthCardioSyncResult healthCardioSyncFailureFromError(
    Object e, StackTrace st) {
  if (e is MissingPluginException) {
    debugPrint(
        'HealthCardioSyncRepositoryImpl (MissingPluginException): $e\n$st');
    return HealthCardioSyncResult.failure(kHealthPluginMissingUserMessage);
  }
  debugPrint('HealthCardioSyncRepositoryImpl: $e\n$st');
  return HealthCardioSyncResult.failure('동기화에 실패했습니다. 잠시 후 다시 시도해 주세요.');
}

/// [Health] 패키지를 사용하는 [HealthCardioSyncRepository] 구현.
class HealthCardioSyncRepositoryImpl implements HealthCardioSyncRepository {
  HealthCardioSyncRepositoryImpl({
    required Health health,
    required CardioHistoryRepository cardioHistoryRepository,
    CardioRemoteSync? remoteSync,
  })  : _health = health,
        _cardioHistoryRepository = cardioHistoryRepository,
        _remoteSync = remoteSync;

  final Health _health;
  final CardioHistoryRepository _cardioHistoryRepository;
  final CardioRemoteSync? _remoteSync;

  @override
  Future<HealthCardioSyncResult> syncCardioFromHealth({
    required String userId,
    int lookbackDays = 7,
    bool requestPermissions = false,
  }) async {
    if (kIsWeb) {
      return HealthCardioSyncResult.skipped('웹에서는 건강 데이터 연동을 지원하지 않습니다.');
    }
    if (defaultTargetPlatform != TargetPlatform.iOS &&
        defaultTargetPlatform != TargetPlatform.android) {
      return HealthCardioSyncResult.skipped('이 기기에서는 건강 데이터 연동을 지원하지 않습니다.');
    }

    try {
      await _health.configure();

      if (defaultTargetPlatform == TargetPlatform.android) {
        final sdkStatus = await _health.getHealthConnectSdkStatus();
        if (sdkStatus ==
            HealthConnectSdkStatus.sdkUnavailableProviderUpdateRequired) {
          return HealthCardioSyncResult.failure(
            '이 기기의 Health Connect(헬스 커넥트)가 업데이트가 필요합니다. '
            '설정에서 시스템 업데이트를 확인하거나 Play 스토어에서 시스템 구성 요소·헬스 커넥트를 업데이트한 뒤 다시 시도해 주세요.',
          );
        }
        if (sdkStatus != HealthConnectSdkStatus.sdkAvailable) {
          return HealthCardioSyncResult.failure(
            'Health Connect를 사용할 수 없습니다. Play 스토어에서 설치한 뒤 다시 시도해 주세요.',
          );
        }
      }

      final android = defaultTargetPlatform == TargetPlatform.android;
      // health 13.3.1 reads all three related record types for each Android
      // workout. A missing permission can turn the entire query into [].
      final requiredTypes = [
        HealthDataType.WORKOUT,
        if (android) ...[
          HealthDataType.DISTANCE_DELTA,
          HealthDataType.TOTAL_CALORIES_BURNED,
          HealthDataType.STEPS,
        ],
      ];
      const heartRate = [HealthDataType.HEART_RATE];
      if (android) {
        if (requestPermissions) {
          final missing = <HealthDataType>[];
          for (final type in [
            ...requiredTypes,
            HealthDataType.ACTIVE_ENERGY_BURNED,
            ...heartRate
          ]) {
            if (await _health.hasPermissions([type]) != true) missing.add(type);
          }
          if (missing.isNotEmpty) await _health.requestAuthorization(missing);
        }
        if (await _health.hasPermissions(requiredTypes) != true) {
          if (!requestPermissions) {
            return HealthCardioSyncResult.skipped('건강 기록 미연결');
          }
          return HealthCardioSyncResult.failure(
              '헬스 커넥트에서 운동, 거리, 총 소모 칼로리, 걸음 수 읽기를 허용해 주세요.');
        }
      } else if (requestPermissions &&
          !await _health
              .requestAuthorization([...requiredTypes, ...heartRate])) {
        return HealthCardioSyncResult.failure('건강 데이터 읽기 권한이 필요합니다.');
      }
      final readHeartRate =
          !android || await _health.hasPermissions(heartRate) == true;

      // Local replacement uses whole dates, so read the entire first day.
      final end = DateTime.now();
      final start = DateTime(end.year, end.month, end.day - lookbackDays);
      final startStr = _dateOnly(start);
      final endStr = _dateOnly(end);

      final workoutPoints = await _health.getHealthDataFromTypes(
        types: const [HealthDataType.WORKOUT],
        startTime: start,
        endTime: end,
      );

      // Android also reports read errors as an empty list. Do not propagate
      // an ambiguous empty snapshot as a deletion locally or remotely.
      if (workoutPoints.isEmpty) {
        final existing = await _cardioHistoryRepository.getHistoryForDateRange(
            startStr, endStr);
        if (existing.any((row) => row['source'] == kCardioSourceHealth)) {
          return HealthCardioSyncResult.failure(
              '건강 운동을 읽지 못했거나 기록이 없어 기존 기록을 유지했습니다.');
        }
        return HealthCardioSyncResult.ok(0);
      }

      final rows = <Map<String, dynamic>>[];
      final seenIds = <String>{};

      for (final point in workoutPoints) {
        if (point.type != HealthDataType.WORKOUT) continue;
        final raw = point.value;
        if (raw is! WorkoutHealthValue) continue;
        if (!isAerobicCardioWorkout(raw.workoutActivityType)) continue;

        if (point.dateFrom.isBefore(start) || point.dateFrom.isAfter(end)) {
          continue;
        }
        final durationMinutes =
            point.dateTo.difference(point.dateFrom).inMilliseconds /
                Duration.millisecondsPerMinute;
        if (durationMinutes <= 0) continue;
        final id = point.uuid.trim();
        if (id.isNotEmpty && !seenIds.add(id)) continue;

        final hrSamples = readHeartRate
            ? await _health.getHealthDataFromTypes(
                types: heartRate,
                startTime: point.dateFrom,
                endTime: point.dateTo,
              )
            : <HealthDataPoint>[];
        final hr = averageAndMaxHeartRateBpm(hrSamples);

        final dateStr = _dateOnly(point.dateFrom);
        final label = koreanLabelForWorkoutType(raw.workoutActivityType);
        final name = '$kHealthSyncCardioPrefix$label';

        rows.add({
          'user_id': userId,
          'cardio_name': name,
          'duration_minutes': durationMinutes,
          'distance_km': workoutDistanceKm(raw),
          'calories': workoutEnergyKcal(raw),
          'rpe': null,
          'date': dateStr,
          'started_ms': point.dateFrom.millisecondsSinceEpoch,
          'ended_ms': point.dateTo.millisecondsSinceEpoch,
          'avg_heart_rate': hr.avg,
          'max_heart_rate': hr.max,
          'source': kCardioSourceHealth,
          'external_id': id.isEmpty ? null : id,
          'synced_at': null,
        });
      }

      await _cardioHistoryRepository.replaceCardioBySourceInDateRange(
        userId,
        startStr,
        endStr,
        kCardioSourceHealth,
        rows,
      );

      await _remoteSync?.pushHealthCardioWindow(
        userId: userId,
        startDate: startStr,
        endDate: endStr,
        rows: rows,
      );

      return HealthCardioSyncResult.ok(rows.length);
    } catch (e, st) {
      return healthCardioSyncFailureFromError(e, st);
    }
  }

  static String _dateOnly(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
