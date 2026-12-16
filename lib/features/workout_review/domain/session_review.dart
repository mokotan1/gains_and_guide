import '../../routine/domain/routine_run.dart';

class RecordedExerciseSet {
  final int? target;
  final bool plus, failed;
  final double? plannedWeight;
  final int number, actual;
  final double? weight;
  final int? intensity;

  const RecordedExerciseSet(
      this.number, this.actual, this.weight, this.intensity,
      {this.target,
      this.plus = false,
      this.failed = false,
      this.plannedWeight});

  Map<String, dynamic> toJson() => {
        'number': number,
        'actual': actual,
        'weight': weight,
        'intensity': intensity,
        if (target != null) 'target': target,
        if (plus) 'plus': true,
        if (failed) 'failed': true,
        if (plannedWeight != null) 'plannedWeight': plannedWeight,
      };

  factory RecordedExerciseSet.fromJson(Map<String, dynamic> json) =>
      RecordedExerciseSet(
        json['number'] as int,
        json['actual'] as int,
        (json['weight'] as num?)?.toDouble(),
        json['intensity'] as int?,
        target: (json['target'] as num?)?.toInt(),
        plus: json['plus'] == true,
        failed: json['failed'] == true,
        plannedWeight: (json['plannedWeight'] as num?)?.toDouble(),
      );
}

class ExerciseReview {
  final String id, name;
  final bool isCardio, isBodyweight;
  final int plannedSets, recordedSets, successfulSets, failedSets, totalReps;
  final double? externalVolume;
  final double cardioMinutes;
  final double? cardioEffortLoad;
  final double? averageRpe;
  final int rpeSampleCount;
  final String? previousDate;
  final double? previousValue, comparisonValue;
  final String? comparisonUnit;
  final String comparisonNote;
  final String? targetUnit;
  final bool perHand;
  final List<RecordedExerciseSet>? setDetails;

  const ExerciseReview(
      {required this.id,
      required this.name,
      required this.isCardio,
      required this.isBodyweight,
      required this.plannedSets,
      required this.recordedSets,
      required this.successfulSets,
      required this.failedSets,
      required this.totalReps,
      required this.externalVolume,
      required this.cardioMinutes,
      this.cardioEffortLoad,
      this.targetUnit,
      this.perHand = false,
      this.setDetails,
      required this.averageRpe,
      required this.rpeSampleCount,
      this.previousDate,
      this.previousValue,
      this.comparisonValue,
      this.comparisonUnit,
      required this.comparisonNote});

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'isCardio': isCardio,
        'isBodyweight': isBodyweight,
        'plannedSets': plannedSets,
        'recordedSets': recordedSets,
        'successfulSets': successfulSets,
        'failedSets': failedSets,
        'totalReps': totalReps,
        'externalVolume': externalVolume,
        'cardioMinutes': cardioMinutes,
        'cardioEffortLoad': cardioEffortLoad,
        'averageRpe': averageRpe,
        'rpeSampleCount': rpeSampleCount,
        'previousDate': previousDate,
        'previousValue': previousValue,
        'comparisonValue': comparisonValue,
        'comparisonUnit': comparisonUnit,
        'comparisonNote': comparisonNote,
        if (targetUnit != null) 'targetUnit': targetUnit,
        if (perHand) 'perHand': true,
        if (setDetails != null)
          'setDetails': setDetails!.map((set) => set.toJson()).toList(),
      };
  factory ExerciseReview.fromJson(Map<String, dynamic> json) => ExerciseReview(
        id: json['id'] as String,
        name: json['name'] as String,
        isCardio: json['isCardio'] as bool,
        isBodyweight: json['isBodyweight'] as bool,
        plannedSets: (json['plannedSets'] as num).toInt(),
        recordedSets: (json['recordedSets'] as num).toInt(),
        successfulSets: (json['successfulSets'] as num).toInt(),
        failedSets: (json['failedSets'] as num).toInt(),
        totalReps: (json['totalReps'] as num).toInt(),
        externalVolume: (json['externalVolume'] as num?)?.toDouble(),
        cardioMinutes: (json['cardioMinutes'] as num).toDouble(),
        cardioEffortLoad: (json['cardioEffortLoad'] as num?)?.toDouble(),
        averageRpe: (json['averageRpe'] as num?)?.toDouble(),
        rpeSampleCount: (json['rpeSampleCount'] as num).toInt(),
        previousDate: json['previousDate'] as String?,
        previousValue: (json['previousValue'] as num?)?.toDouble(),
        comparisonValue: (json['comparisonValue'] as num?)?.toDouble(),
        comparisonUnit: json['comparisonUnit'] as String?,
        comparisonNote: json['comparisonNote'] as String,
        targetUnit: json['targetUnit'] as String?,
        perHand: json['perHand'] == true,
        setDetails: (json['setDetails'] as List<dynamic>?)
            ?.map((row) => RecordedExerciseSet.fromJson(
                Map<String, dynamic>.from(row as Map)))
            .toList(growable: false),
      );
}

class SessionReview {
  final RoutineRun? run;
  final String date, goalLabel;
  final int plannedStrengthSets,
      recordedStrengthSets,
      successfulStrengthSets,
      failedStrengthSets;
  final double cardioMinutes, plannedCardioMinutes;
  final double? averageRpe, fatigueScore;
  final int rpeSampleCount;
  final bool isDeloadSession, hasTrainingData;
  final List<ExerciseReview> exercises;

  SessionReview(
      {required this.date,
      this.run,
      required this.goalLabel,
      required this.plannedStrengthSets,
      required this.recordedStrengthSets,
      required this.successfulStrengthSets,
      required this.failedStrengthSets,
      required this.cardioMinutes,
      required this.plannedCardioMinutes,
      required this.averageRpe,
      required this.rpeSampleCount,
      required this.fatigueScore,
      required this.hasTrainingData,
      required this.isDeloadSession,
      required List<ExerciseReview> exercises})
      : exercises = List.unmodifiable(exercises);

  ({int samples, double? average}) effortFor({required bool cardio}) {
    var samples = 0;
    var total = 0.0;
    for (final exercise in exercises) {
      final average = exercise.averageRpe;
      if (exercise.isCardio != cardio || average == null) continue;
      samples += exercise.rpeSampleCount;
      total += average * exercise.rpeSampleCount;
    }
    return (samples: samples, average: samples == 0 ? null : total / samples);
  }

  int get recordedCardioSegments => exercises
      .where((exercise) => exercise.isCardio)
      .fold(0, (count, exercise) => count + exercise.recordedSets);

  double? get cardioEffortLoad {
    final scoredSegments = exercises
        .where((exercise) => exercise.isCardio && exercise.rpeSampleCount > 0);
    if (scoredSegments.isEmpty ||
        scoredSegments.any((exercise) => exercise.cardioEffortLoad == null)) {
      return null;
    }
    return scoredSegments.fold<double>(
        0.0, (load, exercise) => load + exercise.cardioEffortLoad!);
  }

  /// 기록된 수행 사실만 요약한다. 다음 운동에 대한 판단은 포함하지 않는다.
  String get performanceSummary {
    final recorded = exercises.fold(0, (sum, item) => sum + item.recordedSets);
    if (recorded == 0) return '저장된 수행 기록이 없습니다.';
    final partial =
        exercises.any((item) => item.recordedSets < item.plannedSets);
    final failures = exercises.fold(0, (sum, item) => sum + item.failedSets);
    if (plannedStrengthSets == 0) {
      final minutes = cardioMinutes == cardioMinutes.roundToDouble()
          ? cardioMinutes.toInt().toString()
          : cardioMinutes.toStringAsFixed(1);
      return '유산소 $minutes분을 기록했습니다.${partial ? ' 일부 세트는 미기록입니다.' : ''}';
    }
    if (failures > 0) {
      return '미달 $failures세트를 포함해 기록했습니다.${partial ? ' 일부 세트는 미기록입니다.' : ''}';
    }
    if (partial) return '일부 세트가 미기록 상태입니다.';
    return '계획한 모든 세트를 기록하고 성공했습니다.';
  }

  Map<String, dynamic> toJson() => {
        'date': date,
        if (run != null) 'routineRun': run!.encode(),
        'goalLabel': goalLabel,
        'plannedStrengthSets': plannedStrengthSets,
        'recordedStrengthSets': recordedStrengthSets,
        'successfulStrengthSets': successfulStrengthSets,
        'failedStrengthSets': failedStrengthSets,
        'cardioMinutes': cardioMinutes,
        'plannedCardioMinutes': plannedCardioMinutes,
        'averageRpe': averageRpe,
        'rpeSampleCount': rpeSampleCount,
        'fatigueScore': fatigueScore,
        'hasTrainingData': hasTrainingData,
        'isDeloadSession': isDeloadSession,
        'exercises': exercises.map((item) => item.toJson()).toList(),
      };
  factory SessionReview.fromJson(Map<String, dynamic> json) => SessionReview(
        date: json['date'] as String,
        run: RoutineRun.decode(json['routineRun']),
        goalLabel: json['goalLabel'] as String,
        plannedStrengthSets: (json['plannedStrengthSets'] as num).toInt(),
        recordedStrengthSets: (json['recordedStrengthSets'] as num).toInt(),
        successfulStrengthSets: (json['successfulStrengthSets'] as num).toInt(),
        failedStrengthSets: (json['failedStrengthSets'] as num).toInt(),
        cardioMinutes: (json['cardioMinutes'] as num).toDouble(),
        plannedCardioMinutes: (json['plannedCardioMinutes'] as num).toDouble(),
        averageRpe: (json['averageRpe'] as num?)?.toDouble(),
        rpeSampleCount: (json['rpeSampleCount'] as num).toInt(),
        fatigueScore: (json['fatigueScore'] as num?)?.toDouble(),
        hasTrainingData: json['hasTrainingData'] as bool,
        isDeloadSession: json['isDeloadSession'] as bool,
        exercises: (json['exercises'] as List)
            .map((item) =>
                ExerciseReview.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList(),
      );
}
