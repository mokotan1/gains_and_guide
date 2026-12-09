import 'package:flutter/material.dart';

import '../../routine/domain/exercise.dart';

String calendarNumber(num value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toString();

String calendarSetUnit(Exercise exercise) =>
    exercise.calendarDetails?.targetUnit == 'seconds'
        ? '초'
        : exercise.isCardio
            ? '분'
            : '회';

String calendarWeightLabel(Exercise exercise, int index) {
  if (exercise.isBodyweight) return '맨몸';
  final weight = exercise.setWeights[index];
  return '${exercise.calendarDetails?.perHand == true ? '한 손 ' : ''}'
      '${weight}kg${weight == 0 ? ' (직접 설정)' : ''}';
}

/// Keep each source set intact, grouping only adjacent sets with equal values.
class CalendarExerciseNumbers extends StatelessWidget {
  const CalendarExerciseNumbers({super.key, required this.exercise});
  final Exercise exercise;

  bool _recorded(int index) =>
      exercise.setStatus[index] ||
      exercise.setFailed[index] ||
      exercise.calendarDetails?.section == 'performed';

  List<(String, String)> _values(int index) {
    final details = exercise.calendarDetails;
    final unit = calendarSetUnit(exercise);
    final min = details != null && index < details.minWeights.length
        ? details.minWeights[index]
        : null;
    final max = details != null && index < details.maxWeights.length
        ? details.maxWeights[index]
        : null;
    return [
      if (!exercise.isCardio) ('중량', calendarWeightLabel(exercise, index)),
      if (_recorded(index))
        (
          '실제',
          exercise.setActualReps[index] == null
              ? '미확인'
              : '${exercise.setActualReps[index]}$unit'
        ),
      ('목표', '${exercise.targetRepsLabel(index)}$unit'),
      if (min != null && max != null) ('목표 중량', '$min~${max}kg'),
      if (exercise.setFailed[index]) ('수행', '실패 기록'),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final groups = <({int first, int last, List<(String, String)> values})>[];
    for (var i = 0; i < exercise.sets; i++) {
      final values = _values(i);
      if (groups.isNotEmpty &&
          groups.last.values.length == values.length &&
          List.generate(values.length, (j) => j)
              .every((j) => groups.last.values[j] == values[j])) {
        final previous = groups.removeLast();
        groups.add((first: previous.first, last: i, values: values));
      } else {
        groups.add((first: i, last: i, values: values));
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < groups.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          Text(
              groups[i].first == groups[i].last
                  ? '${groups[i].first + 1}세트'
                  : '${groups[i].first + 1}–${groups[i].last + 1}세트',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          for (final (label, value) in groups[i].values)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                      flex: 2,
                      child: Text(label,
                          style: Theme.of(context).textTheme.bodySmall)),
                  const SizedBox(width: 12),
                  Expanded(flex: 5, child: Text(value)),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

String calendarSetLabel(Exercise exercise, int index) {
  final details = exercise.calendarDetails;
  final target = exercise.targetRepsLabel(index);
  final unit = details?.targetUnit == 'seconds'
      ? '초'
      : exercise.isCardio
          ? '분'
          : '회';
  final recorded = exercise.setStatus[index] ||
      exercise.setFailed[index] ||
      details?.section == 'performed';
  final actual = exercise.setActualReps[index];
  final repetitions = recorded
      ? '${actual == null ? '실제 미확인' : '실제 $actual$unit'} · 목표 $target$unit'
      : '$target$unit';
  if (exercise.isCardio) return '${index + 1}세트 · $repetitions';
  final weight = exercise.setWeights[index];
  final min = details != null && index < details.minWeights.length
      ? details.minWeights[index]
      : null;
  final max = details != null && index < details.maxWeights.length
      ? details.maxWeights[index]
      : null;
  final range = min != null && max != null ? ' · 목표 $min~${max}kg' : '';
  final load = exercise.isBodyweight
      ? '맨몸'
      : '${weight}kg${weight == 0 ? ' (직접 설정)' : ''}';
  return '${index + 1}세트 · ${details?.perHand == true ? '한 손 ' : ''}'
      '$load × $repetitions$range';
}
