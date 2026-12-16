import '../../../core/data/exercise_name_ko.dart';
import '../../../core/domain/models/deload_recommendation.dart';
import '../../../core/domain/models/user_profile.dart';
import '../../routine/domain/exercise.dart';
import 'session_review.dart';
import 'session_volume.dart';

/// 저장한 사실만 요약한다. 향후 회차 추천이나 성장 점수를 만들지 않는다.
class SessionReviewGenerator {
  static SessionReview generate(
      {required String date,
      required List<Exercise> exercises,
      TrainingGoal? goal,
      DeloadRecommendation? fatigue,
      bool isDeloadSession = false,
      List<Map<String, dynamic>> previousHistory = const []}) {
    final recovery = isDeloadSession ||
        exercises.any(
            (exercise) => exercise.calendarDetails?.isScheduledDeload == true);
    final parsed = DateTime.tryParse(date);
    if (parsed == null || date.length != 10 || _day(parsed) != date) {
      throw ArgumentError.value(date, 'date', 'YYYY-MM-DD 실제 날짜여야 합니다');
    }
    final names = <String, int>{};
    for (final exercise in exercises) {
      names.update(_catalogKey(exercise.name), (n) => n + 1, ifAbsent: () => 1);
    }
    final reviews = <ExerciseReview>[];
    final allRpes = <int>[];
    double plannedMinutes = 0;
    for (final exercise in exercises) {
      final indices = [
        for (int i = 0; i < exercise.sets; i++)
          if (_at(exercise.setStatus, i, false)) i
      ];
      final failed =
          indices.where((i) => _at(exercise.setFailed, i, false)).length;
      final rpes = [
        for (final i in indices)
          if (_at(exercise.setRpe, i, null) case final int rpe)
            if (rpe >= 1 && rpe <= 10) rpe
      ];
      allRpes.addAll(rpes);
      final reps = indices.map((i) => _actualReps(exercise, i)).toList();
      final kind = strengthVolumeKind(
        exercise.name,
        isBodyweight: exercise.isBodyweight,
        unit: exercise.calendarDetails?.targetUnit,
      );
      final setDetails = [
        for (final i in indices)
          RecordedExerciseSet(
            i + 1,
            _actualReps(exercise, i),
            exercise.isCardio
                ? null
                : _at(exercise.setWeights, i, exercise.weight),
            _validIntensity(_at(exercise.setRpe, i, null)),
            target: _at(exercise.setReps, i, exercise.reps),
            failed: _at(exercise.setFailed, i, false),
            plus: _at(exercise.calendarDetails?.amrap ?? const [], i, false),
            plannedWeight: _at<double?>(
                exercise.calendarDetails?.plannedWeights ?? const [], i, null),
          ),
      ];
      final cardioLoad = exercise.isCardio && rpes.isNotEmpty
          ? indices.fold(0.0, (load, i) {
              final rpe = _at(exercise.setRpe, i, null);
              if (rpe == null || rpe < 1 || rpe > 10) return load;
              return load +
                  (exercise.runRecords[i] == null
                          ? _actualReps(exercise, i)
                          : exercise.runRecords[i]!.seconds / 60) *
                      rpe;
            })
          : null;
      final volume = exercise.isCardio || kind != StrengthVolumeKind.external
          ? null
          : setDetails.fold(
              0.0, (sum, set) => sum + (set.weight ?? 0) * set.actual);
      final minutes = exercise.isCardio
          ? indices.fold<double>(
              0,
              (a, i) =>
                  a +
                  (exercise.runRecords[i] == null
                      ? _actualReps(exercise, i)
                      : exercise.runRecords[i]!.seconds / 60))
          : 0.0;
      if (exercise.isCardio) {
        plannedMinutes += exercise.setReps.fold(0, (a, b) => a + b);
      }
      String? previousDate, unit;
      double? previousValue, comparisonValue;
      String note = '비교할 이전 기록이 없습니다.';
      if (recovery) {
        note = '회복 운동은 일반 운동 기록과 성장 비교하지 않습니다.';
      } else if ((names[_catalogKey(exercise.name)] ?? 0) > 1) {
        note = '같은 이름의 운동이 여러 개여서 이전 기록을 구분할 수 없습니다.';
      } else if (!exercise.isCardio &&
          (kind == StrengthVolumeKind.assisted ||
              kind == StrengthVolumeKind.timed)) {
        note = '기록한 보조 또는 시간 조건을 확인합니다.';
      } else if (indices.length != exercise.sets ||
          failed > 0 ||
          indices.isEmpty) {
        note = '세트 미기록 또는 미달이 있어 동일 기준 비교를 보류합니다.';
      } else {
        final candidates = previousHistory.where((row) {
          final name = row['name'] ?? row['cardio_name'];
          final rawDate = row['date'];
          final previous =
              rawDate is String ? DateTime.tryParse(rawDate) : null;
          return name is String &&
              _catalogKey(name) == _catalogKey(exercise.name) &&
              previous != null &&
              _day(previous).compareTo(date) < 0;
        }).toList();
        final dates = candidates
            .map((row) => _day(DateTime.parse(row['date'] as String)))
            .toList()
          ..sort();
        if (dates.isNotEmpty) {
          previousDate = dates.last;
          final rows = candidates
              .where((row) =>
                  _day(DateTime.parse(row['date'] as String)) == previousDate)
              .toList();
          // 직전 날짜의 일부 기록을 건너뛰어 오래된 기록과 비교하지 않는다.
          final ordinary = rows.every((row) => row['is_deload'] == 0);
          final aliases =
              rows.map((row) => row['name'] ?? row['cardio_name']).toSet();
          if (aliases.length > 1) {
            note = '이전 날짜에 같은 종목의 여러 이름이 있어 비교 기준을 구분할 수 없습니다.';
          } else if (!ordinary) {
            note = exercise.isCardio
                ? '이전 유산소 기록의 회복 운동 여부가 없어 이번 기록 시간만 확인합니다.'
                : '이전 기록의 일반 운동 여부가 확인되지 않아 비교를 보류합니다.';
          } else if (rows.length != indices.length) {
            note = '이전 기록과 세트 수가 달라 숫자 비교를 보류합니다.';
          } else if (exercise.isCardio) {
            final values = rows.map((row) => row['duration_minutes']).toList();
            if (values.every(
                (value) => value is num && value.isFinite && value >= 0)) {
              previousValue = values.fold<double>(
                  0.0, (sum, value) => sum + (value as num));
              comparisonValue = minutes;
              unit = '분';
              note = '같은 종목·세트 수의 기록 시간 비교';
            } else {
              note = '이전 기록의 시간 단위가 확인되지 않습니다.';
            }
          } else {
            rows.sort((a, b) =>
                ((a['sets'] as num?) ?? 0).compareTo((b['sets'] as num?) ?? 0));
            final knownSuccess = rows.every((row) => row['is_failed'] == 0);
            final matchingReps =
                List.generate(reps.length, (i) => rows[i]['reps'] == reps[i])
                    .every((value) => value);
            final bodyweightKnown = exercise.isBodyweight
                ? rows.every((row) => row['is_bodyweight'] == 1)
                : rows.every((row) =>
                    row['is_bodyweight'] != 1 &&
                    row['is_cardio'] != 1 &&
                    row['duration_minutes'] == null);
            final weightKnown = rows.every((row) =>
                row['weight'] is num &&
                (row['weight'] as num).isFinite &&
                (row['weight'] as num) >= 0);
            if (!knownSuccess ||
                !matchingReps ||
                !bodyweightKnown ||
                !weightKnown) {
              note = '성공 여부·세트별 반복·운동 기준이 달라 숫자 비교를 보류합니다.';
            } else if (exercise.isBodyweight) {
              previousValue = rows.fold<double>(
                  0.0, (sum, row) => sum + (row['reps'] as num));
              comparisonValue =
                  reps.fold(0, (sum, value) => sum + value).toDouble();
              unit = '회';
              note = '동일 세트·반복 기준의 맨몸 수행 기록';
            } else {
              previousValue = rows.fold<double>(
                  0.0,
                  (sum, row) =>
                      sum + (row['weight'] as num) * (row['reps'] as num));
              comparisonValue = volume;
              unit = 'kg·회';
              note = '동일 성공 세트·반복 기준의 외부중량 합계';
            }
          }
        }
      }
      reviews.add(ExerciseReview(
          id: exercise.id,
          name: exercise.name,
          isCardio: exercise.isCardio,
          isBodyweight: exercise.isBodyweight,
          plannedSets: exercise.sets,
          recordedSets: indices.length,
          successfulSets: indices.length - failed,
          failedSets: failed,
          totalReps: exercise.isCardio ? 0 : reps.fold(0, (a, b) => a + b),
          externalVolume: volume,
          cardioMinutes: minutes,
          cardioEffortLoad: cardioLoad,
          setDetails: setDetails,
          targetUnit: exercise.isCardio
              ? 'minutes'
              : exercise.calendarDetails?.targetUnit ??
                  (kind == StrengthVolumeKind.timed ? 'seconds' : 'reps'),
          perHand: exercise.calendarDetails?.perHand ?? false,
          averageRpe:
              rpes.isEmpty ? null : rpes.reduce((a, b) => a + b) / rpes.length,
          rpeSampleCount: rpes.length,
          previousDate: previousDate,
          previousValue: previousValue,
          comparisonValue: comparisonValue,
          comparisonUnit: unit,
          comparisonNote: note));
    }
    final strength = reviews.where((item) => !item.isCardio);
    return SessionReview(
        date: date,
        run: exercises.map((e) => e.run).nonNulls.firstOrNull,
        goalLabel: goal?.label ?? '목표 미설정',
        plannedStrengthSets:
            strength.fold(0, (sum, item) => sum + item.plannedSets),
        recordedStrengthSets:
            strength.fold(0, (sum, item) => sum + item.recordedSets),
        successfulStrengthSets:
            strength.fold(0, (sum, item) => sum + item.successfulSets),
        failedStrengthSets:
            strength.fold(0, (sum, item) => sum + item.failedSets),
        cardioMinutes: reviews.fold(0, (sum, item) => sum + item.cardioMinutes),
        plannedCardioMinutes: plannedMinutes,
        averageRpe: allRpes.isEmpty
            ? null
            : allRpes.reduce((a, b) => a + b) / allRpes.length,
        rpeSampleCount: allRpes.length,
        fatigueScore: !recovery && fatigue?.hasTrainingData == true
            ? fatigue!.totalScore
            : null,
        hasTrainingData: !recovery && (fatigue?.hasTrainingData ?? false),
        isDeloadSession: recovery,
        exercises: reviews);
  }

  static String _catalogKey(String name) => ExerciseNameKo.reverse(
      ExerciseNameKo.canonicalProgressionName(name.trim()));

  static T _at<T>(List<T> values, int index, T fallback) =>
      index < values.length ? values[index] : fallback;
  static int? _validIntensity(int? rpe) =>
      rpe != null && rpe >= 1 && rpe <= 10 ? rpe : null;
  static int _actualReps(Exercise exercise, int index) =>
      _at(exercise.setActualReps, index, null) ??
      _at(exercise.setReps, index, exercise.reps);
  static String _day(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}
