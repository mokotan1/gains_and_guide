import 'dart:convert';

import '../../../core/constants/cardio_source.dart';
import '../../../core/data/exercise_name_ko.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/domain/health/recorded_activity_energy.dart';
import '../../../core/domain/health/workout_timing.dart';
import '../domain/food_entry.dart';

typedef LocalWorkoutEnergy = ({
  double? kcal,
  List<TimedActivity> windows,
  bool hasUntimedCardio,
});

class LocalWorkoutEnergyRepository {
  const LocalWorkoutEnergyRepository(this._database);

  final DatabaseHelper _database;

  Future<LocalWorkoutEnergy> estimate(
      String owner, String date, double bodyMassKg) async {
    validateNutritionDate(date);
    final db = await _database.database;
    return db.transaction((txn) async {
      final commits = await txn.query('workout_session_commits',
          columns: ['session_id', 'activity_timing_json'],
          where:
              'user_id = ? AND date = ? AND activity_timing_json IS NOT NULL',
          whereArgs: [owner, date]);
      final timings = <String, WorkoutTiming>{
        for (final row in commits)
          if (_decodeTiming(row['activity_timing_json'] as String)
              case final WorkoutTiming timing)
            row['session_id'] as String: timing,
      };
      final cardio = await txn.query('cardio_history',
          columns: ['cardio_name', 'duration_minutes', 'workout_session_id'],
          where: 'user_id = ? AND SUBSTR(date, 1, 10) = ? AND source = ?',
          whereArgs: [owner, date, kCardioSourceManual]);

      var kcal = 0.0;
      final coveredSessions = <String>{};
      for (final entry in timings.entries) {
        final strength = entry.value.strengthSeconds;
        if (strength <= 0) continue;
        kcal += netActivityKcal(
            standardStrengthMet, bodyMassKg, Duration(seconds: strength));
        coveredSessions.add(entry.key);
      }
      var hasUntimedCardio = false;
      for (final row in cardio) {
        final minutes = row['duration_minutes'] as num?;
        if (minutes == null || !minutes.isFinite || minutes <= 0) continue;
        final duration = Duration(milliseconds: (minutes * 60000).round());
        final id = row['workout_session_id'] as String?;
        final met = _cardioMet(row['cardio_name'] as String);
        if (met == null) continue;
        kcal += netActivityKcal(met, bodyMassKg, duration);
        if (id == null || !timings.containsKey(id)) {
          hasUntimedCardio = true;
        } else {
          coveredSessions.add(id);
        }
      }
      return (
        kcal: kcal > 0 && kcal.isFinite ? kcal : null,
        windows: [
          for (final id in coveredSessions)
            for (final interval in timings[id]!.intervals)
              TimedActivity(
                start: interval.start,
                end: interval.end,
                kind: TimedActivityKind.unavailable,
              ),
        ],
        hasUntimedCardio: hasUntimedCardio ||
            coveredSessions.any((id) => timings[id]!.hasUntimedCardio),
      );
    }, exclusive: false);
  }

  WorkoutTiming? _decodeTiming(String json) {
    try {
      return WorkoutTiming.fromJson(jsonDecode(json));
    } on FormatException {
      return null;
    }
  }
}

// Adult Compendium defaults for named activities. Device speed/power and
// self-reported effort are different inputs, so this does not convert RPE to MET.
double? _cardioMet(String name) {
  final label = ExerciseNameKo.get(name.trim())
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), '');
  return switch (label) {
    '걷기' || '산책' || '런닝머신걷기' || '러닝머신걷기' || 'walking' => 3.0,
    '빠르게걷기' || '빠른걷기' || 'briskwalking' => 4.8,
    '러닝' ||
    '런닝' ||
    '달리기' ||
    '조깅' ||
    '러닝머신' ||
    '런닝머신' ||
    '런닝머신조깅' ||
    '러닝머신러닝' ||
    'running' ||
    'jogging' =>
      7.5,
    '사이클' || '자전거' || '자전거타기' || '사이클링' || 'bicycling' => 7.0,
    '실내자전거' ||
    '실내사이클' ||
    '고정식자전거' ||
    '에어바이크' ||
    '싸이클' ||
    'stationarybike' =>
      6.8,
    '일립티컬' || '일립티컬트레이너' || '실내로잉머신' || '로잉머신' || '로잉' || 'elliptical' => 5.0,
    '스텝밀' || '스텝밀(천국의계단)' || '천국의계단' || '계단머신' => 9.3,
    '스키에르고미터' || '스키에르그' || 'skierg' => 6.8,
    '수영' || '수영운동' || 'swimming' => 6.0,
    '등산' || '하이킹' || '트레킹' || '산행' || 'hiking' => 5.3,
    _ => null,
  };
}
