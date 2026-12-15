import 'package:health/health.dart';

import '../domain/health/health_distance_energy.dart';
import '../domain/health/recorded_activity_energy.dart';
import '../domain/health/workout_timing.dart';

/// Estimates only time intervals that can be matched to Health Connect records.
/// The pedometer's aggregate remains independent of this optional calculation.
Future<ActivityEnergy> estimateHealthActivityKcal({
  required Health health,
  required DateTime start,
  required DateTime end,
  required double bodyMassKg,
  List<TimedActivity> localWorkoutWindows = const [],
}) async {
  if (!await _hasReadPermission(health, HealthDataType.WORKOUT)) {
    return (workoutKcal: null, walkingKcal: null);
  }

  // Read the preceding day as well so a workout spanning midnight can exclude
  // overlapping steps even if its energy cannot be assigned to today's range.
  final workoutPoints = await _read(health, HealthDataType.WORKOUT,
      DateTime(start.year, start.month, start.day - 1), end);
  if (workoutPoints == null) {
    return (workoutKcal: null, walkingKcal: null);
  }
  final workouts = workoutPoints
      .where((point) =>
          point.dateFrom.isBefore(end) && start.isBefore(point.dateTo))
      .map(_workout)
      .toList();

  final walks = <TimedActivity>[];
  if (await _hasReadPermission(health, HealthDataType.STEPS) &&
      await _hasReadPermission(health, HealthDataType.DISTANCE_DELTA)) {
    final samples = await Future.wait([
      _read(health, HealthDataType.STEPS, start, end),
      _read(health, HealthDataType.DISTANCE_DELTA, start, end),
    ]);
    final steps = samples[0];
    final distances = samples[1];
    if (steps != null && distances != null) {
      walks.addAll(_matchedWalkingIntervals(steps, distances));
    }
  }
  return recordedActivityEnergy(
    start: start,
    end: end,
    bodyMassKg: bodyMassKg,
    workouts: workouts,
    stepMatchedWalks: walks,
    localWorkoutWindows: localWorkoutWindows,
  );
}

Future<bool> _hasReadPermission(Health health, HealthDataType type) async {
  try {
    return await health.hasPermissions([type]) == true;
  } catch (_) {
    return false;
  }
}

Future<List<HealthDataPoint>?> _read(
    Health health, HealthDataType type, DateTime start, DateTime end) async {
  try {
    return await health.getHealthDataFromTypes(
      types: [type],
      startTime: start,
      endTime: end,
    );
  } catch (_) {
    return null;
  }
}

TimedActivity _workout(HealthDataPoint point) {
  final value = point.value;
  final kind = value is WorkoutHealthValue
      ? switch (value.workoutActivityType) {
          HealthWorkoutActivityType.WALKING ||
          HealthWorkoutActivityType.WALKING_TREADMILL =>
            TimedActivityKind.walking,
          HealthWorkoutActivityType.STRENGTH_TRAINING ||
          HealthWorkoutActivityType.TRADITIONAL_STRENGTH_TRAINING =>
            TimedActivityKind.strength,
          _ => TimedActivityKind.unavailable,
        }
      : TimedActivityKind.unavailable;
  return TimedActivity(
    start: point.dateFrom,
    end: point.dateTo,
    kind: kind,
    distanceKm: value is WorkoutHealthValue ? workoutDistanceKm(value) : null,
  );
}

Iterable<TimedActivity> _matchedWalkingIntervals(
    List<HealthDataPoint> steps, List<HealthDataPoint> distance) {
  // A device can batch distance and steps with different interval lengths.
  // Require full step coverage from that device, not identical timestamps.
  final stepIntervals = <String, List<WorkoutInterval>>{};
  for (final point in steps) {
    if (point.sourceId.isEmpty ||
        _number(point) <= 0 ||
        !point.dateFrom.isBefore(point.dateTo)) {
      continue;
    }
    stepIntervals
        .putIfAbsent(point.sourceId, () => [])
        .add(WorkoutInterval(point.dateFrom, point.dateTo));
  }
  final coverage = stepIntervals.map((source, intervals) =>
      MapEntry(source, WorkoutInterval.merge(intervals)));
  final bySource = <String, List<TimedActivity>>{};
  for (final point in distance) {
    final elapsed = point.dateTo.difference(point.dateFrom);
    if (point.unit != HealthDataUnit.METER ||
        _number(point) <= 0 ||
        elapsed <= Duration.zero ||
        elapsed > const Duration(minutes: 60) ||
        coverage[point.sourceId]?.any((range) =>
                !range.start.isAfter(point.dateFrom) &&
                !range.end.isBefore(point.dateTo)) !=
            true) {
      continue;
    }
    bySource.putIfAbsent(point.sourceId, () => []).add(TimedActivity(
          start: point.dateFrom,
          end: point.dateTo,
          kind: TimedActivityKind.walking,
          distanceKm: _number(point) / 1000,
        ));
  }
  if (bySource.isEmpty) return const [];
  // Use one source instead of merging duplicate phone and wearable estimates.
  // Prefer the source with the most distinct recorded intervals.
  final sources = bySource.values.toList()
    ..sort((a, b) => _intervalCount(b).compareTo(_intervalCount(a)));
  return sources.first;
}

int _intervalCount(List<TimedActivity> values) =>
    values.map((value) => (value.start, value.end)).toSet().length;

double _number(HealthDataPoint point) {
  final value = point.value;
  if (value is! NumericHealthValue) return 0;
  final number = value.numericValue.toDouble();
  return number.isFinite ? number : 0;
}
