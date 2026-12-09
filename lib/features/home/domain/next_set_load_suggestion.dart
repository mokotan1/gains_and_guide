import '../../routine/domain/exercise.dart';

final _nonWorkingSet = RegExp(
  r'워밍업|웜업|준비|회복|디로드|보조|어시스트|warm[\s-]*up|assist|deload',
  caseSensitive: false,
);

bool canSuggestSecondSetLoad(Exercise exercise, {required bool isDeload}) {
  if (isDeload ||
      exercise.calendarDetails != null ||
      exercise.isBodyweight ||
      exercise.isCardio ||
      exercise.sets < 2 ||
      _nonWorkingSet.hasMatch(exercise.name)) {
    return false;
  }

  final strength = exercise.setRpe[0];
  final firstWeight = exercise.setWeights[0];
  return (strength == 1 || strength == 2) &&
      firstWeight.isFinite &&
      firstWeight > 0 &&
      exercise.setWeights[1] == firstWeight &&
      exercise.setStatus[0] &&
      !exercise.setFailed[0] &&
      (exercise.setActualReps[0] ?? 0) >= exercise.setReps[0] &&
      !exercise.setStatus[1] &&
      !exercise.setFailed[1] &&
      exercise.setActualReps[1] == null &&
      exercise.setRpe[1] == null;
}
