import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:health/health.dart';

import '../../../core/data/health_recorded_activity_energy.dart';
import '../../../core/domain/health/recorded_activity_energy.dart';
import '../domain/daily_energy.dart';

class DiaryHealthRepository {
  DiaryHealthRepository(this._health);

  final Health _health;
  static const _steps = HealthDataType.STEPS;
  static const _total = HealthDataType.TOTAL_CALORIES_BURNED;
  static const _active = HealthDataType.ACTIVE_ENERGY_BURNED;
  static const _requestedTypes = [
    _steps,
    _total,
    _active,
    HealthDataType.WORKOUT,
    HealthDataType.DISTANCE_DELTA,
  ];

  Future<DiaryHealthStatus> _status() async {
    if (kIsWeb || !Platform.isAndroid) {
      return DiaryHealthStatus.unsupported;
    }
    return switch (await _health.getHealthConnectSdkStatus()) {
      HealthConnectSdkStatus.sdkAvailable => DiaryHealthStatus.ready,
      HealthConnectSdkStatus.sdkUnavailableProviderUpdateRequired =>
        DiaryHealthStatus.updateRequired,
      _ => DiaryHealthStatus.unavailable,
    };
  }

  Future<void> requestPermissions() async {
    if (await _status() == DiaryHealthStatus.ready) {
      await _health.requestAuthorization(_requestedTypes);
    }
  }

  Future<bool> requestHistoryPermission() async {
    if (await _status() == DiaryHealthStatus.ready &&
        await _health.isHealthDataHistoryAvailable()) {
      return _health.requestHealthDataHistoryAuthorization();
    }
    return false;
  }

  Future<void> openInstallPage() => _health.installHealthConnect();

  Future<({double? workoutKcal, double? walkingKcal})> estimateRecordedActivity(
    DiaryEnergyWindow window,
    double bodyMassKg, {
    List<TimedActivity> localWorkoutWindows = const [],
  }) =>
      estimateHealthActivityKcal(
        health: _health,
        start: window.start,
        end: window.end,
        bodyMassKg: bodyMassKg,
        localWorkoutWindows: localWorkoutWindows,
      );

  Future<bool> _hasPermission(HealthDataType type) async =>
      await _health.hasPermissions([type]) == true;

  Future<DiaryHealthDay> read(DiaryEnergyWindow window) async {
    if (!window.hasElapsed) return const DiaryHealthDay();
    final status = await _status();
    if (status != DiaryHealthStatus.ready) {
      return DiaryHealthDay(status: status);
    }
    await _health.configure();
    final stepsAllowed = await _hasPermission(_steps);
    final totalAllowed = await _hasPermission(_total);
    final activeAllowed = await _hasPermission(_active);
    int? steps;
    var stepsReadFailed = false;
    if (stepsAllowed) {
      // An unfiltered aggregate applies Health Connect's source priorities.
      // Filtering by recording method switches this plugin to raw summation.
      final aggregate =
          await _health.getTotalStepsInInterval(window.start, window.end);
      stepsReadFailed = aggregate == null;
      if (aggregate != null &&
          (aggregate > 0 || (await _readPoints(_steps, window)).isNotEmpty)) {
        steps = aggregate;
      }
    }
    final total = totalAllowed
        ? trustedTotalEnergyForWindow(
            window, await _energyRecords(_total, window))
        : null;
    ({double kcal, List<DiaryEnergyRecord> intervals})? active;
    if (activeAllowed) {
      try {
        active = activeEnergyWithIntervals(
            window, await _energyRecords(_active, window));
      } on Exception {
        if (total == null) rethrow;
        // The total remains usable if the optional overlap data cannot be read.
      }
    }
    return DiaryHealthDay(
      steps: steps,
      stepsPermission: stepsAllowed,
      energyPermission: totalAllowed || activeAllowed,
      stepsReadFailed: stepsReadFailed,
      deviceTotalKcal: total,
      deviceActiveKcal: active?.kcal,
      deviceActiveIntervals: active?.intervals ?? const [],
    );
  }

  Future<List<HealthDataPoint>> _readPoints(
    HealthDataType type,
    DiaryEnergyWindow window,
  ) =>
      _health.getHealthDataFromTypes(
        types: [type],
        startTime: window.start,
        endTime: window.end,
      );

  Future<List<DiaryEnergyRecord>> _energyRecords(
    HealthDataType type,
    DiaryEnergyWindow window,
  ) async {
    final points = await _readPoints(type, window);
    return [
      for (final point in points)
        if (point.recordingMethod != RecordingMethod.manual &&
            point.value is NumericHealthValue)
          DiaryEnergyRecord(
            point.sourceId.isNotEmpty ? point.sourceId : point.sourceName,
            point.dateFrom,
            point.dateTo,
            (point.value as NumericHealthValue).numericValue.toDouble(),
          ),
    ];
  }
}
