import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:health/health.dart';

import '../../../core/data/health_recorded_activity_energy.dart';
import '../../../core/domain/health/recorded_activity_energy.dart';
import '../domain/daily_energy.dart';

const _stepChannel = MethodChannel('gains_and_guide/step_notification');

typedef StepReading = ({int? steps, int? samsung, bool failed});

/// Read-only comparison with the old midnight-to-now query. Omitting 'today'
/// keeps this partial result out of the notification and the persisted counter.
Future<int?> readPartialSamsungSteps(DiaryEnergyWindow window) async {
  if (!window.isToday || !window.hasElapsed) return null;
  try {
    final result =
        await _stepChannel.invokeMapMethod<String, dynamic>('dailySteps', {
      'start': window.start.millisecondsSinceEpoch,
      'end': window.end.millisecondsSinceEpoch,
    });
    return result?['samsung'] as int?;
  } on PlatformException {
    return null;
  } on MissingPluginException {
    return null;
  }
}

/// The same day and source chosen by the notification, including corrections.
Future<StepReading> resolveDailySteps(
    DiaryEnergyWindow window, int? aggregate) async {
  try {
    final result =
        await _stepChannel.invokeMapMethod<String, dynamic>('dailySteps', {
      'start': window.start.millisecondsSinceEpoch,
      'end': window.stepEndExclusive.millisecondsSinceEpoch,
      'through': window.end.millisecondsSinceEpoch,
      if (window.isToday)
        'today': window.start.toIso8601String().split('T').first,
      'steps': aggregate,
    });
    if (result != null) {
      final samsung = result['samsung'] as int?;
      return (
        steps: samsung ?? (result['steps'] as int?) ?? aggregate,
        samsung: samsung,
        failed: result['failed'] == true
      );
    }
  } on MissingPluginException {
    // Older Android runners do not have the live counter.
  } on PlatformException {
    // A counter failure must not hide the Health Connect reading.
  }
  return (steps: aggregate, samsung: null, failed: true);
}

Stream<({String date, int? steps, int? samsung})> watchTodaySteps() {
  if (kIsWeb || !Platform.isAndroid) return const Stream.empty();
  return const EventChannel('gains_and_guide/live_steps')
      .receiveBroadcastStream()
      .map((event) => (
            date: event['date'] as String,
            steps: event['steps'] as int?,
            samsung: event['samsung'] as int?
          ));
}

class DiaryHealthRepository {
  DiaryHealthRepository(this._health, {this.onReading});
  final Future<void> Function(DiaryEnergyWindow, DiaryHealthDay, DateTime)?
      onReading;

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
      final missing = <HealthDataType>[];
      for (final type in _requestedTypes) {
        if (!await _hasPermission(type)) missing.add(type);
      }
      if (missing.isNotEmpty) await _health.requestAuthorization(missing);
    }
  }

  Future<bool> requestHistoryPermission() async {
    if (await _status() == DiaryHealthStatus.ready &&
        await _health.isHealthDataHistoryAvailable()) {
      if (await _health.isHealthDataHistoryAuthorized()) return true;
      return _health.requestHealthDataHistoryAuthorization();
    }
    return false;
  }

  Future<void> openInstallPage() => _health.installHealthConnect();

  Future<ActivityEnergy> estimateRecordedActivity(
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
    final observed = DateTime.now();
    if (!window.hasElapsed) return const DiaryHealthDay();
    final status = await _status();
    if (status != DiaryHealthStatus.ready) {
      return DiaryHealthDay(status: status);
    }
    await _health.configure();
    final stepsAllowed = await _hasPermission(_steps);
    final totalAllowed = await _hasPermission(_total);
    final activeAllowed = await _hasPermission(_active);
    StepReading? reading;
    int? healthConnectSteps;
    var stepsReadFailed = false;
    if (stepsAllowed) {
      // An unfiltered aggregate applies Health Connect's source priorities.
      // Filtering by recording method switches this plugin to raw summation.
      try {
        final aggregate = await _health.getTotalStepsInInterval(
            window.start, window.stepEndExclusive);
        stepsReadFailed = aggregate == null;
        if (aggregate != null &&
            (aggregate > 0 || (await _readPoints(_steps, window)).isNotEmpty)) {
          healthConnectSteps = aggregate;
        }
      } on PlatformException {
        stepsReadFailed = true;
      }
      reading = await resolveDailySteps(window, healthConnectSteps);
      if (reading.samsung != null) stepsReadFailed = false;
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
    final day = DiaryHealthDay(
      steps: reading?.steps,
      samsungSteps: reading?.samsung,
      samsungReadFailed: reading?.failed ?? false,
      healthConnectSteps: healthConnectSteps,
      usingLocalSteps:
          reading?.samsung == null && reading?.steps != healthConnectSteps,
      stepsPermission: stepsAllowed,
      energyPermission: totalAllowed || activeAllowed,
      activeEnergyPermission: activeAllowed,
      stepsReadFailed: stepsReadFailed,
      needsHistoryPermission: stepsReadFailed &&
          window.start
              .isBefore(DateTime.now().subtract(const Duration(days: 30))) &&
          await _health.isHealthDataHistoryAvailable() &&
          !await _health.isHealthDataHistoryAuthorized(),
      deviceTotalKcal: total,
      deviceActiveKcal: active?.kcal,
      deviceActiveIntervals: active?.intervals ?? const [],
    );
    if (day.steps != null ||
        day.deviceActiveKcal != null ||
        day.deviceTotalKcal != null) {
      await onReading?.call(window, day, observed);
    }
    return day;
  }

  Future<List<HealthDataPoint>> _readPoints(
    HealthDataType type,
    DiaryEnergyWindow window,
  ) =>
      _health.getHealthDataFromTypes(
        types: [type],
        startTime: window.start,
        endTime: type == _steps ? window.stepEndExclusive : window.end,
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
