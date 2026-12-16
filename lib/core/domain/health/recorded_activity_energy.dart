/// Standard estimates are limited to recorded, timed activity.
enum TimedActivityKind { walking, strength, unavailable }

class TimedActivity {
  const TimedActivity({
    required this.start,
    required this.end,
    required this.kind,
    this.distanceKm,
  });

  final DateTime start;
  final DateTime end;
  final TimedActivityKind kind;
  final double? distanceKm;

  Duration get duration => end.difference(start);
  bool overlaps(TimedActivity other) =>
      start.isBefore(other.end) && other.start.isBefore(end);
}

typedef ActivityEnergy = ({
  double? workoutKcal,
  double? walkingKcal,
  List<TimedActivity> workoutWindows,
});

const noActivityEnergy = (
  workoutKcal: null,
  walkingKcal: null,
  workoutWindows: <TimedActivity>[],
);

// 2024 Adult Compendium 02054, varied-resistance training.
const standardStrengthMet = 3.5;

double strengthMetForAverageRpe(double? averageRpe) =>
    switch (averageRpe ?? 0) {
      >= 8.5 => 6.0,
      >= 7 => 5.0,
      _ => standardStrengthMet,
    };

/// MET includes resting energy, which is already counted in daily BMR.
double netActivityKcal(double met, double bodyMassKg, Duration duration) =>
    (met - 1) *
    bodyMassKg *
    duration.inMilliseconds /
    Duration.millisecondsPerHour;

ActivityEnergy recordedActivityEnergy({
  required DateTime start,
  required DateTime end,
  required double bodyMassKg,
  required List<TimedActivity> workouts,
  required List<TimedActivity> stepMatchedWalks,
  List<TimedActivity> localWorkoutWindows = const [],
}) {
  if (!bodyMassKg.isFinite || bodyMassKg <= 0 || !start.isBefore(end)) {
    return noActivityEnergy;
  }

  double? sum(List<TimedActivity> activities, {List<TimedActivity>? counted}) {
    var kcal = 0.0;
    var found = false;
    for (final activity in _unambiguousActivities(activities)) {
      if (activity.start.isBefore(start) ||
          activity.end.isAfter(end) ||
          activity.duration <= Duration.zero) {
        continue;
      }
      final met = switch (activity.kind) {
        TimedActivityKind.walking => _walkingMet(activity),
        TimedActivityKind.strength => standardStrengthMet,
        TimedActivityKind.unavailable => null,
      };
      if (met == null) continue;
      counted?.add(activity);
      kcal += netActivityKcal(met, bodyMassKg, activity.duration);
      found = true;
    }
    return found && kcal.isFinite ? kcal : null;
  }

  // Only windows that contributed to workoutKcal can duplicate active energy.
  final counted = <TimedActivity>[];
  final workoutKcal = sum([
    for (final workout in workouts)
      if (!localWorkoutWindows.any(workout.overlaps)) workout,
  ], counted: counted);
  return (
    workoutKcal: workoutKcal,
    workoutWindows: List<TimedActivity>.unmodifiable(counted),
    walkingKcal: sum([
      for (final walk in stepMatchedWalks)
        if (!workouts.any(walk.overlaps) &&
            !localWorkoutWindows.any(walk.overlaps))
          walk,
    ]),
  );
}

Iterable<TimedActivity> _unambiguousActivities(List<TimedActivity> values) {
  final distinct = <(int, int, TimedActivityKind, double?), TimedActivity>{
    for (final value in values)
      if (value.duration > Duration.zero)
        (
          value.start.microsecondsSinceEpoch,
          value.end.microsecondsSinceEpoch,
          value.kind,
          value.distanceKm,
        ): value,
  }.values;
  return distinct.where((value) => !distinct
      .any((other) => !identical(value, other) && value.overlaps(other)));
}

// 2024 Adult Compendium, level walking (17152, 17170, 17190, 17200, 17220).
// Resistance training uses the general varied-resistance entry (02054).
double? _walkingMet(TimedActivity activity) {
  final distance = activity.distanceKm;
  if (distance == null || !distance.isFinite || distance <= 0) return null;
  final hours = activity.duration.inMilliseconds / Duration.millisecondsPerHour;
  if (hours <= 0) return null;
  final speed = distance / hours / 1.609344 * 10;
  if (!speed.isFinite) return null;
  final speedTenthsMph = speed.round();
  return switch (speedTenthsMph) {
    >= 20 && <= 24 => 2.8,
    >= 25 && <= 27 => 3.0,
    >= 28 && <= 34 => 3.8,
    >= 35 && <= 39 => 4.8,
    >= 40 && <= 44 => 5.5,
    _ => null,
  };
}
