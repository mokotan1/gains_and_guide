import 'package:flutter/material.dart';

import '../../routine/domain/exercise.dart';

extension ExerciseTargetUnit on Exercise {
  String get targetUnitLabel =>
      isCardio || calendarDetails?.targetUnit == 'minutes'
          ? '분'
          : calendarDetails?.targetUnit == 'seconds'
              ? '초'
              : '회';
}

/// Failed attempts with a recorded result also count toward session progress.
class WorkoutSetProgress {
  WorkoutSetProgress(List<Exercise> exercises)
      : total = exercises.fold<int>(0, (sum, e) => sum + e.sets),
        recorded =
            exercises.fold<int>(0, (sum, e) => sum + e.completedSetCount),
        nextIndex = exercises.indexWhere((e) => e.completedSetCount < e.sets);

  final int total, recorded, nextIndex;
  bool get complete => total > 0 && recorded == total;

  Widget bar(BuildContext context, {Color? color, Color? track}) {
    final scheme = Theme.of(context).colorScheme;
    return LinearProgressIndicator(
      value: total == 0 ? 0 : recorded / total,
      semanticsLabel: '세트 기록 진행률',
      semanticsValue: '$recorded / $total 세트',
      minHeight: 8,
      borderRadius: BorderRadius.circular(8),
      color: color ?? scheme.secondary,
      backgroundColor: track ?? scheme.surfaceContainerHigh,
    );
  }
}
