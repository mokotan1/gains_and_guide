import 'dart:convert';
import '../../running/domain/run_record.dart';

import '../../../core/constants/cardio_source.dart';
import '../../../core/constants/health_sync_constants.dart';
import '../../../core/data/exercise_name_ko.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/domain/health/recorded_activity_energy.dart';
import '../../../core/domain/health/workout_timing.dart';
import '../domain/daily_energy.dart';
import '../domain/food_entry.dart';

typedef LocalWorkoutEnergy = ({
  double? kcal,
  List<TimedActivity> windows,
  bool hasUntimedCardio,
  AppWorkoutEnergy app,
});

class LocalWorkoutEnergyRepository {
  const LocalWorkoutEnergyRepository(this._database);

  final DatabaseHelper _database;

  Future<LocalWorkoutEnergy> estimate(
      String owner, String date, double? bodyMassKg) async {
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
          columns: [
            'cardio_name',
            'duration_minutes',
            'rpe',
            'source',
            'workout_session_id',
            'run_json',
          ],
          where:
              'user_id = ? AND SUBSTR(date, 1, 10) = ? AND merged_into IS NULL',
          whereArgs: [owner, date],
          orderBy: 'date, id');
      // Each history row is one logged set. `sets` holds its ordinal. A failed
      // attempt still counts if reps were performed, as in the session timer.
      final strength = (await txn.rawQuery('''
        SELECT COUNT(*) AS set_count, AVG(CASE WHEN rpe > 1 THEN rpe END) AS avg_rpe
        FROM workout_history
        WHERE user_id = ? AND SUBSTR(date, 1, 10) = ? AND reps > 0
      ''', [owner, date])).single;
      final setCount = strength['set_count'] as int;
      final averageRpe = (strength['avg_rpe'] as num?)?.toDouble();

      final mass = bodyMassKg;
      final hasMass = mass != null && mass.isFinite && mass > 0;
      final coveredSessions = <String>{};
      var timerSeconds = 0;
      for (final entry in timings.entries) {
        final seconds = entry.value.strengthSeconds;
        if (seconds <= 0) continue;
        timerSeconds += seconds;
        coveredSessions.add(entry.key);
      }
      // Strength history has no session ID. Use one duration for the day to
      // avoid estimating the same sets again when a timer exists.
      // Volume × load is not a validated predictor of energy expenditure.
      final estimated = timerSeconds == 0 && setCount > 0;
      final strengthSeconds =
          estimated ? (setCount * 3).clamp(10, 120) * 60 : timerSeconds;
      final strengthMet =
          strengthSeconds > 0 ? strengthMetForAverageRpe(averageRpe) : null;

      final standalone = <TimedActivity>[];
      var hasUntimedCardio = false;
      var cardioKcal = 0.0;
      final duplicateLabels = <String>[];
      for (final row in cardio) {
        final minutes = row['duration_minutes'] as num?;
        if (minutes == null || !minutes.isFinite || minutes <= 0) continue;
        final name = (row['cardio_name'] as String).trim();
        final source = row['source'];
        final hasHealthPrefix = name.startsWith(kHealthSyncCardioPrefix);
        if (source == kCardioSourceHealth || hasHealthPrefix) {
          final activityName = hasHealthPrefix
              ? name.substring(kHealthSyncCardioPrefix.length).trim()
              : name;
          final label = ExerciseNameKo.get(activityName);
          final duration = minutes % 1 == 0 ? minutes.toInt() : minutes;
          duplicateLabels.add('$label $duration분 (삼성 헬스 기록)');
          continue;
        }
        if (source != kCardioSourceManual) continue;
        final duration = Duration(milliseconds: (minutes * 60000).round());
        final id = row['workout_session_id'] as String?;
        final met = _cardioMet(name, row['rpe'] as num?);
        final run = RunRecord.decode(row['run_json']);
        final estimate = run?.estimatedKcal(mass);
        if (met == null && run == null) continue;
        if (hasMass) {
          cardioKcal += estimate ??
              (met == null ? 0 : netActivityKcal(met, mass, duration));
        }
        if (id == null && run?.startedAt != null && run?.endedAt != null) {
          standalone.add(TimedActivity(
              start: run!.startedAt!,
              end: run.endedAt!,
              kind: TimedActivityKind.unavailable));
        } else if (id == null || !timings.containsKey(id)) {
          hasUntimedCardio = true;
        } else {
          coveredSessions.add(id);
        }
      }
      final app = AppWorkoutEnergy(
        strengthKcal: strengthMet != null && hasMass
            ? netActivityKcal(
                strengthMet, mass, Duration(seconds: strengthSeconds))
            : null,
        cardioKcal: cardioKcal > 0 && cardioKcal.isFinite ? cardioKcal : null,
        strengthMinutes: strengthSeconds > 0 ? strengthSeconds / 60 : null,
        strengthMinutesEstimated: estimated,
        strengthMet: strengthMet,
        duplicateExcludedLabels: List.unmodifiable(duplicateLabels),
      );
      return (
        kcal: app.kcal,
        windows: [
          ...standalone,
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
        app: app,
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

// Adult Compendium defaults for named activities, with a walking estimate for
// easy running or treadmill entries.
double? _cardioMet(String name, num? rpe) {
  final label = ExerciseNameKo.get(name.trim())
      .toLowerCase()
      .replaceAll(RegExp(r'\s+'), '');
  return switch (label) {
    '걷기' || '산책' || '런닝머신걷기' || '러닝머신걷기' || 'walking' => 3.0,
    '빠르게걷기' || '빠른걷기' || 'briskwalking' => 4.8,
    '실외러닝' ||
    '트레드밀' ||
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
      rpe != null && rpe.isFinite && rpe <= 4 ? 3.5 : 7.5,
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
