import 'dart:math' as math;

import '../../../core/domain/health/recorded_activity_energy.dart';
import '../../../core/domain/health/workout_timing.dart';

enum BodyCompositionKind {
  heightWeight('키·체중으로 추정'),
  measuredBmr('기초대사량', 'kcal/일'),
  fatFreeMass('제지방량', 'kg'),
  bodyFatPercent('체지방률', '%');

  const BodyCompositionKind(this.label, [this.unit]);

  final String label;
  final String? unit;
}

enum RestingEnergyEquationSex {
  male('남성 기준', 5),
  female('여성 기준', -161);

  const RestingEnergyEquationSex(this.label, this.adjustment);

  final String label;
  final int adjustment;
}

class BodyCompositionMeasurement {
  const BodyCompositionMeasurement({
    required this.date,
    this.weightKg,
    this.muscleKg,
    this.kind,
    this.value,
    this.heightCm,
    this.ageYears,
    this.equationSex,
  });

  final String date;
  final double? weightKg;
  final double? muscleKg;
  final BodyCompositionKind? kind;
  final double? value;
  final double? heightCm;
  final int? ageYears;
  final RestingEnergyEquationSex? equationSex;

  bool get isValid {
    if (!_validOptional(weightKg) || !_validOptional(muscleKg)) return false;
    if (weightKg != null && muscleKg != null && muscleKg! > weightKg!) {
      return false;
    }
    final amount = value;
    if (!_validOptional(amount)) return false;
    return switch (kind) {
      null => amount == null,
      BodyCompositionKind.heightWeight =>
        amount == null && _estimatedRestingKcal != null,
      BodyCompositionKind.measuredBmr => amount != null,
      BodyCompositionKind.fatFreeMass =>
        amount != null && (weightKg == null || amount <= weightKg!),
      BodyCompositionKind.bodyFatPercent =>
        amount != null && weightKg != null && amount < 100,
    };
  }

  double? get leanMassKg {
    if (!isValid) return null;
    return switch (kind) {
      BodyCompositionKind.fatFreeMass => value,
      BodyCompositionKind.bodyFatPercent => weightKg! * (1 - value! / 100),
      _ => null,
    };
  }

  double? get dailyBmr {
    if (!isValid) return null;
    if (kind == BodyCompositionKind.measuredBmr) return value;
    if (kind == BodyCompositionKind.heightWeight) return _estimatedRestingKcal;
    final lean = leanMassKg;
    return lean == null ? null : 500 + 22 * lean;
  }

  // Mifflin–St Jeor, doi:10.1093/ajcn/51.2.241.
  double? get _estimatedRestingKcal {
    final weight = weightKg;
    final height = heightCm;
    final age = ageYears;
    final sex = equationSex;
    if (weight == null ||
        height == null ||
        !_validOptional(height) ||
        age == null ||
        age < 19 ||
        sex == null) {
      return null;
    }
    final kcal = 10 * weight + 6.25 * height - 5 * age + sex.adjustment;
    return kcal.isFinite && kcal > 0 ? kcal : null;
  }

  static bool _validOptional(double? amount) =>
      amount == null || (amount.isFinite && amount > 0);
}

class DiaryEnergyWindow {
  const DiaryEnergyWindow._(this.start, this.end, this.isToday, this.isFuture);

  factory DiaryEnergyWindow.forDate(DateTime date, {required DateTime now}) {
    final start = DateTime(date.year, date.month, date.day);
    final nextDay = DateTime(date.year, date.month, date.day + 1);
    final localNow = now.toLocal();
    if (localNow.isBefore(start)) {
      return DiaryEnergyWindow._(start, start, false, true);
    }
    if (localNow.isBefore(nextDay)) {
      return DiaryEnergyWindow._(start, localNow, true, false);
    }
    return DiaryEnergyWindow._(start, nextDay, false, false);
  }

  final DateTime start;
  final DateTime end;
  final bool isToday;
  final bool isFuture;

  bool get hasElapsed => end.isAfter(start);
  // A daily step record can span the full calendar day even at noon.
  // Keep energy and workout windows bounded by the actual observation time.
  DateTime get stepEndExclusive =>
      isToday ? DateTime(start.year, start.month, start.day + 1) : end;
  Duration get elapsed => end.difference(start);

  double get elapsedDayFraction {
    if (isFuture) return 0;
    if (!isToday) return 1;
    final nextDay = DateTime(start.year, start.month, start.day + 1);
    return elapsed.inMicroseconds / nextDay.difference(start).inMicroseconds;
  }
}

enum DiaryHealthStatus { ready, unsupported, unavailable, updateRequired }

class DiaryHealthDay {
  const DiaryHealthDay({
    this.status = DiaryHealthStatus.ready,
    this.steps,
    this.healthConnectSteps,
    this.samsungSteps,
    this.samsungReadFailed = false,
    this.usingLocalSteps = false,
    this.stepsPermission = false,
    this.energyPermission = false,
    this.activeEnergyPermission = false,
    this.stepsReadFailed = false,
    this.needsHistoryPermission = false,
    this.deviceTotalKcal,
    this.deviceActiveKcal,
    this.deviceActiveIntervals = const [],
  });

  final DiaryHealthStatus status;
  final int? steps;
  final int? healthConnectSteps;
  final int? samsungSteps;
  final bool samsungReadFailed;
  final bool usingLocalSteps;
  final bool stepsPermission;
  final bool energyPermission;
  final bool activeEnergyPermission;
  final bool stepsReadFailed;
  final bool needsHistoryPermission;
  final double? deviceTotalKcal;
  final double? deviceActiveKcal;
  final List<DiaryEnergyRecord> deviceActiveIntervals;
}

class DiaryEnergyRecord {
  const DiaryEnergyRecord(this.source, this.start, this.end, this.kcal);

  final String source;
  final DateTime start;
  final DateTime end;
  final double kcal;
}

class AppWorkoutEnergy {
  const AppWorkoutEnergy({
    this.strengthKcal,
    this.cardioKcal,
    this.cardioKcalById = const {},
    this.strengthMinutes,
    this.strengthMinutesEstimated = false,
    this.strengthMet,
    this.duplicateExcludedLabels = const [],
  });

  final double? strengthKcal;
  final double? cardioKcal;
  final Map<int, double> cardioKcalById;
  final double? strengthMinutes;
  final bool strengthMinutesEstimated;
  final double? strengthMet;
  final List<String> duplicateExcludedLabels;

  double? get kcal => strengthKcal == null && cardioKcal == null
      ? null
      : (strengthKcal ?? 0) + (cardioKcal ?? 0);
}

/// Prorates device records over the union of recorded app workout intervals.
double deviceActiveEnergyDuringWorkouts(
  DiaryEnergyWindow window,
  Iterable<DiaryEnergyRecord> records,
  Iterable<TimedActivity> workouts,
) {
  if (!window.hasElapsed) return 0;
  final ranges = WorkoutInterval.merge([
    for (final workout in workouts)
      if (workout.start.isBefore(workout.end))
        WorkoutInterval(workout.start, workout.end),
  ]);
  var kcal = 0.0;
  for (final record in records) {
    if (!record.start.isBefore(record.end) ||
        !record.kcal.isFinite ||
        record.kcal <= 0) {
      continue;
    }
    for (final range in ranges) {
      final start = _later(record.start, _later(range.start, window.start));
      final end = _earlier(record.end, _earlier(range.end, window.end));
      if (start.isBefore(end)) kcal += _proratedKcal(record, start, end);
    }
  }
  return kcal;
}

Map<String, List<DiaryEnergyRecord>> _recordsBySource(
  DiaryEnergyWindow window,
  Iterable<DiaryEnergyRecord> records,
) {
  final bySource = <String, List<DiaryEnergyRecord>>{};
  for (final record in records) {
    if (record.source.isEmpty ||
        !record.kcal.isFinite ||
        record.kcal < 0 ||
        !record.start.isBefore(window.end) ||
        !record.end.isAfter(window.start) ||
        !record.start.isBefore(record.end)) {
      continue;
    }
    bySource.putIfAbsent(record.source, () => []).add(record);
  }
  return bySource;
}

bool _sameInterval(DiaryEnergyRecord a, DiaryEnergyRecord b) =>
    a.start.isAtSameMomentAs(b.start) &&
    a.end.isAtSameMomentAs(b.end) &&
    a.kcal == b.kcal;

List<DiaryEnergyRecord> _sortedRecords(List<DiaryEnergyRecord> records) =>
    records
      ..sort((a, b) {
        final startOrder = a.start.compareTo(b.start);
        if (startOrder != 0) return startOrder;
        final endOrder = b.end.compareTo(a.end);
        return endOrder == 0 ? a.kcal.compareTo(b.kcal) : endOrder;
      });

/// A trusted total comes from one source that covers the full elapsed window.
double? trustedTotalEnergyForWindow(
  DiaryEnergyWindow window,
  Iterable<DiaryEnergyRecord> records,
) {
  if (!window.hasElapsed) return null;
  final bySource = _recordsBySource(window, records);
  for (final source in bySource.keys.toList()..sort()) {
    var cursor = window.start;
    var sum = 0.0;
    DiaryEnergyRecord? previous;
    for (final record in _sortedRecords(bySource[source]!)) {
      if (previous != null && _sameInterval(previous, record)) continue;
      final start = _later(record.start, window.start);
      // Use only reported intervals fully elapsed at the query time.
      if (!start.isAtSameMomentAs(cursor) || record.end.isAfter(window.end)) {
        break;
      }
      sum += _proratedKcal(record, start, record.end);
      cursor = record.end;
      previous = record;
    }
    if (cursor.isAtSameMomentAs(window.end) && sum.isFinite && sum > 0) {
      return sum;
    }
  }
  return null;
}

/// Selects the source with the longest usable coverage without summing devices.
double? activeEnergyForWindow(
  DiaryEnergyWindow window,
  Iterable<DiaryEnergyRecord> records,
) =>
    activeEnergyWithIntervals(window, records)?.kcal;

({double kcal, List<DiaryEnergyRecord> intervals})? activeEnergyWithIntervals(
  DiaryEnergyWindow window,
  Iterable<DiaryEnergyRecord> records,
) {
  if (!window.hasElapsed) return null;
  final bySource = _recordsBySource(window, records);
  ({double kcal, List<DiaryEnergyRecord> intervals})? best;
  var bestCoverage = 0;
  for (final source in bySource.keys.toList()..sort()) {
    var sum = 0.0;
    var coverage = 0;
    var cursor = window.start;
    final intervals = <DiaryEnergyRecord>[];
    for (final record in _sortedRecords(bySource[source]!)) {
      final start = _later(record.start, window.start);
      final end = _earlier(record.end, window.end);
      if (start.isBefore(cursor)) continue;
      final kcal = _proratedKcal(record, start, end);
      sum += kcal;
      intervals.add(DiaryEnergyRecord(source, start, end, kcal));
      coverage += end.difference(start).inMilliseconds;
      cursor = end;
    }
    if (coverage > bestCoverage && sum.isFinite) {
      best = (kcal: sum, intervals: intervals);
      bestCoverage = coverage;
    }
  }
  return best;
}

DateTime _later(DateTime a, DateTime b) => a.isAfter(b) ? a : b;
DateTime _earlier(DateTime a, DateTime b) => a.isBefore(b) ? a : b;

double _proratedKcal(DiaryEnergyRecord record, DateTime start, DateTime end) =>
    record.kcal *
    (end.difference(start).inMicroseconds /
        record.end.difference(record.start).inMicroseconds);

enum DailyEnergySource {
  deviceTotal,
  deviceActive,
  recordedActivity,
  restingOnly,
  unavailable
}

class DailyEnergyComparison {
  const DailyEnergyComparison({
    required this.window,
    this.recordedIntakeKcal,
    this.body,
    this.health = const DiaryHealthDay(),
    this.workoutKcal,
    this.walkingKcal,
    this.localWorkoutKcal,
    this.addLocalWorkoutToDeviceActive = false,
  });

  final DiaryEnergyWindow window;
  final int? recordedIntakeKcal;
  final BodyCompositionMeasurement? body;
  final DiaryHealthDay health;
  final double? workoutKcal;
  final double? walkingKcal;
  final double? localWorkoutKcal;
  final bool addLocalWorkoutToDeviceActive;

  double? get restingKcal {
    final bmr = body?.dailyBmr;
    if (!window.hasElapsed || bmr == null) return null;
    return bmr * (window.elapsed.inMilliseconds / Duration.millisecondsPerDay);
  }

  DailyEnergySource get source {
    if (!window.hasElapsed) return DailyEnergySource.unavailable;
    if (health.deviceTotalKcal != null) return DailyEnergySource.deviceTotal;
    if (restingKcal == null) return DailyEnergySource.unavailable;
    if (health.deviceActiveKcal != null) return DailyEnergySource.deviceActive;
    if (workoutKcal != null || walkingKcal != null) {
      return DailyEnergySource.recordedActivity;
    }
    return DailyEnergySource.restingOnly;
  }

  int? get expenditureKcal => switch (source) {
        DailyEnergySource.deviceTotal => health.deviceTotalKcal!.round(),
        DailyEnergySource.deviceActive => (restingKcal! +
                health.deviceActiveKcal! +
                (addLocalWorkoutToDeviceActive ? localWorkoutKcal ?? 0 : 0))
            .round(),
        DailyEnergySource.recordedActivity =>
          (restingKcal! + (workoutKcal ?? 0) + (walkingKcal ?? 0)).round(),
        DailyEnergySource.restingOnly => restingKcal!.round(),
        DailyEnergySource.unavailable => null,
      };

  bool get isPartial => source != DailyEnergySource.deviceTotal;

  int? get differenceKcal {
    final intake = recordedIntakeKcal;
    final expenditure = expenditureKcal;
    if (intake == null ||
        expenditure == null ||
        source == DailyEnergySource.restingOnly ||
        (source == DailyEnergySource.recordedActivity &&
            (workoutKcal == null || walkingKcal == null))) {
      return null;
    }
    return intake - expenditure;
  }

  int get comparisonScale => math.max(
      2500,
      ((math.max(recordedIntakeKcal ?? 0, expenditureKcal ?? 0) + 499) ~/ 500) *
          500);
}
