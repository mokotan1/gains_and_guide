import 'dart:convert';

import 'session_review.dart';

enum StrengthVolumeKind { external, bodyweight, assisted, timed }

final _assisted = RegExp(r'어시스트|어시스티드|보조|assist', caseSensitive: false);
final _timed = RegExp(r'플랭크|벽 ?앉기|버티기|plank|wall[ -]?sit|static hold',
    caseSensitive: false);

StrengthVolumeKind strengthVolumeKind(String name,
    {required bool isBodyweight, String? unit}) {
  if (_assisted.hasMatch(name)) return StrengthVolumeKind.assisted;
  if (unit == 'seconds' || unit == 'minutes' || _timed.hasMatch(name)) {
    return StrengthVolumeKind.timed;
  }
  return isBodyweight
      ? StrengthVolumeKind.bodyweight
      : StrengthVolumeKind.external;
}

class ExerciseVolume {
  const ExerciseVolume({
    required this.id,
    required this.name,
    required this.kind,
    required this.recorded,
    required this.actual,
    required this.volume,
    required this.sets,
    this.unit = 'reps',
    this.perHand = false,
  });

  final String id, name, unit;
  final StrengthVolumeKind kind;
  final int recorded, actual;
  final double? volume;
  final List<RecordedExerciseSet> sets;
  final bool perHand;
}

class SessionVolume {
  SessionVolume._({
    required this.date,
    required this.exercises,
    this.routineKey,
    this.configuration,
    this.routineName,
    this.partial = false,
    this.recovery = false,
    this.fatigue,
  });

  final String date;
  final List<ExerciseVolume> exercises;
  final String? routineKey, configuration, routineName;
  final bool partial, recovery;
  final double? fatigue;

  double get total =>
      exercises.fold(0.0, (total, exercise) => total + (exercise.volume ?? 0));
  int get recorded =>
      exercises.fold(0, (sum, exercise) => sum + exercise.recorded);
  int get repetitions => exercises
      .where((exercise) => exercise.kind != StrengthVolumeKind.timed)
      .fold(0, (sum, exercise) => sum + exercise.actual);
  bool get isComparable => configuration != null && !partial && !recovery;

  factory SessionVolume.fromReview(SessionReview review) {
    final strength = review.exercises.where((exercise) => !exercise.isCardio);
    final exercises = [
      for (final exercise in strength)
        ExerciseVolume(
          id: _routineSlot(exercise.id),
          name: exercise.name,
          kind: strengthVolumeKind(exercise.name,
              isBodyweight: exercise.isBodyweight, unit: exercise.targetUnit),
          recorded: exercise.recordedSets,
          actual: exercise.totalReps,
          sets: exercise.setDetails ?? const [],
          volume: _externalVolume(exercise),
          unit: exercise.targetUnit ?? 'reps',
          perHand: exercise.perHand,
        ),
    ]..sort((a, b) => (b.volume ?? 0).compareTo(a.volume ?? 0));
    final ids = exercises.map((exercise) => _routineSlot(exercise.id)).toList()
      ..sort();
    // Old archives record what was performed, but not the units and loading
    // convention needed to claim that two configurations match.
    final identified = ids.isNotEmpty &&
        ids.toSet().length == ids.length &&
        ids.every((id) => id.isNotEmpty) &&
        strength.every((exercise) => exercise.setDetails != null);
    final conditions = [
      for (final exercise in exercises)
        jsonEncode([
          _routineSlot(exercise.id),
          exercise.name.trim().toLowerCase(),
          exercise.kind.name,
          exercise.unit,
          exercise.perHand,
        ]),
    ]..sort();
    return SessionVolume._(
      date: review.date,
      exercises: List.unmodifiable(exercises),
      partial: review.recordedStrengthSets < review.plannedStrengthSets,
      recovery: review.isDeloadSession,
      fatigue: review.fatigueScore,
      routineKey: identified ? jsonEncode([review.run?.id, ...ids]) : null,
      configuration: identified ? jsonEncode(conditions) : null,
      routineName: ids.contains('s2_a')
          ? '스트롱리프트 A'
          : ids.contains('s4_b')
              ? '스트롱리프트 B'
              : null,
    );
  }

  factory SessionVolume.fromHistory(
      String date, List<Map<String, dynamic>> rows) {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final row in rows) {
      final name = row['name'];
      if (name is! String || name.trim().isEmpty) continue;
      (groups[name] ??= []).add(row);
    }
    final exercises = <ExerciseVolume>[];
    for (final entry in groups.entries) {
      final exerciseRows = entry.value;
      final kind = strengthVolumeKind(entry.key,
          isBodyweight: exerciseRows.any((row) => row['is_bodyweight'] == 1));
      final sets = [
        for (final row in exerciseRows)
          if (row['reps'] case final num reps when reps.isFinite && reps >= 0)
            RecordedExerciseSet((row['sets'] as num?)?.toInt() ?? 0,
                reps.toInt(), _positiveWeight(row['weight']), null),
      ];
      exercises.add(ExerciseVolume(
        id: entry.key,
        name: entry.key,
        kind: kind,
        recorded: exerciseRows.length,
        actual: sets.fold(0, (total, set) => total + set.actual),
        volume: kind != StrengthVolumeKind.external ||
                sets.every((set) => set.weight == null)
            ? null
            : sets.fold<double>(
                0.0, (sum, set) => sum + (set.weight ?? 0) * set.actual),
        sets: sets,
        unit: kind == StrengthVolumeKind.timed ? 'seconds' : 'reps',
      ));
    }
    exercises.sort((a, b) => (b.volume ?? 0).compareTo(a.volume ?? 0));
    return SessionVolume._(
      date: date,
      exercises: List.unmodifiable(exercises),
      recovery: rows.any((row) => row['is_deload'] == 1),
    );
  }

  /// Different routines can occur between two matching sessions. A change in a
  /// known routine's configuration breaks its series even if the old setup returns.
  List<SessionVolume> comparableSeries(Iterable<SessionVolume> history) {
    if (!isComparable) return const [];
    final series = [this];
    for (final earlier in _earlierSameRoutine(history)) {
      if (earlier.configuration != configuration) break;
      if (earlier.isComparable) series.add(earlier);
      if (series.length == 6) break;
    }
    return series.reversed.toList(growable: false);
  }

  bool configurationChanged(Iterable<SessionVolume> history) {
    final previous = _earlierSameRoutine(history);
    return previous.isNotEmpty && previous.first.configuration != configuration;
  }

  List<SessionVolume> _earlierSameRoutine(Iterable<SessionVolume> history) {
    if (routineKey == null) return const [];
    return history
        .where((item) =>
            item.date.compareTo(date) < 0 && item.routineKey == routineKey)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  }

  static String _routineSlot(String id) => switch (id) {
        's1_c' => 's1_a',
        's2_c' => 's2_a',
        's3_c' => 's3_a',
        _ => id,
      };

  static double? _positiveWeight(Object? value) =>
      value is num && value.isFinite && value > 0 ? value.toDouble() : null;

  static double? _externalVolume(ExerciseReview exercise) {
    final kind = strengthVolumeKind(exercise.name,
        isBodyweight: exercise.isBodyweight, unit: exercise.targetUnit);
    if (kind != StrengthVolumeKind.external) return null;
    final value = exercise.externalVolume;
    return value != null && value.isFinite && value >= 0 ? value : null;
  }
}
