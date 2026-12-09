import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/exercise_name_ko.dart';
import '../../../core/providers/repository_providers.dart';
import '../../../core/workout_provider.dart';
import '../../home/data/workout_log_repository.dart';
import '../../nutrition/application/nutrition_providers.dart';
import '../../routine/application/workout_service.dart';
import '../../routine/data/routine_repository.dart';
import '../../routine/domain/exercise.dart';

class CalendarDay {
  const CalendarDay(
      {required this.planned,
      required this.recorded,
      this.fromSnapshot = false,
      this.fromLiveSession = false});

  final List<Exercise> planned;
  final WorkoutDayDetails recorded;
  final bool fromSnapshot;
  final bool fromLiveSession;

  bool canIdentifyResult(Exercise exercise) =>
      fromSnapshot ||
      fromLiveSession ||
      planned
              .where((item) =>
                  item.isCardio == exercise.isCardio &&
                  ExerciseNameKo.canonicalProgressionName(item.name) ==
                      ExerciseNameKo.canonicalProgressionName(exercise.name))
              .length ==
          1;

  int plannedMinutes(Exercise exercise) =>
      exercise.setReps.fold(0, (sum, minutes) => sum + minutes);

  bool cardioCompleted(Exercise exercise) => fromSnapshot || fromLiveSession
      ? exercise.setStatus.every((done) => done) &&
          cardioMinutes(exercise) >= plannedMinutes(exercise)
      : canIdentifyResult(exercise) &&
          cardioMinutes(exercise) >= plannedMinutes(exercise);

  int successfulSets(Exercise exercise) {
    if (fromSnapshot || fromLiveSession) {
      return [
        for (var i = 0; i < exercise.sets; i++)
          if (exercise.setStatus[i] && !exercise.setFailed[i]) i
      ].length;
    }
    if (!canIdentifyResult(exercise)) return 0;
    final name = ExerciseNameKo.canonicalProgressionName(exercise.name);
    final recordedSets = recorded.strength
        .where((row) =>
            ExerciseNameKo.canonicalProgressionName(
                    row['name'] as String? ?? '') ==
                name &&
            row['is_failed'] == 0)
        .length;
    return recordedSets.clamp(0, exercise.sets);
  }

  double cardioMinutes(Exercise exercise) {
    if (fromSnapshot || fromLiveSession) {
      return [
        for (var i = 0; i < exercise.sets; i++)
          if (exercise.setStatus[i])
            exercise.setActualReps[i] ?? exercise.setReps[i]
      ].fold(0.0, (sum, minutes) => sum + minutes);
    }
    if (!canIdentifyResult(exercise)) return 0;
    return recorded.cardio
        .where((row) => row['cardio_name'] == exercise.name)
        .fold(0.0,
            (sum, row) => sum + (row['duration_minutes'] as num).toDouble());
  }
}

final calendarDayProvider =
    FutureProvider.autoDispose.family<CalendarDay, String>((ref, date) async {
  // Workout changes include history settlement and weekly program replacement.
  final current = ref.watch(workoutProvider);
  ref.watch(nutritionRevisionProvider);
  final uid = ref.watch(userIdentityProvider).userId;
  final routineRepo = ref.watch(routineRepositoryProvider);
  final logRepo = ref.watch(workoutLogRepositoryProvider);
  final active = ref.read(workoutProvider.notifier);
  await active.ready;
  final weekly = await routineRepo.getWeeklyProgram();
  final records = await logRepo.getDay(uid, date);
  final savedPlan = await routineRepo.loadDayPlan(uid, date);
  // Today's working session includes A/B selection and accepted recovery loads.
  final useLive =
      date == active.sessionDate && current.isNotEmpty && !active.isFinished;
  final stored = !useLive ? savedPlan : null;
  return CalendarDay(
      planned: useLive
          ? current
          : stored ?? weekly[DateTime.parse(date).weekday] ?? <Exercise>[],
      recorded: records,
      fromSnapshot: stored != null,
      fromLiveSession: useLive);
});

final calendarImportedDatesProvider = FutureProvider.autoDispose
    .family<Set<String>, (String, String)>((ref, range) {
  ref.watch(workoutProvider);
  final uid = ref.watch(userIdentityProvider).userId;
  return ref
      .watch(routineRepositoryProvider)
      .getImportedPlanDates(uid, range.$1, range.$2);
});

final calendarMarksProvider = FutureProvider.autoDispose
    .family<({Set<String> workouts, Set<String> meals}), (String, String)>(
        (ref, range) async {
  ref.watch(workoutProvider);
  ref.watch(nutritionRevisionProvider);
  final uid = ref.watch(userIdentityProvider).userId;
  final daysFuture = ref.watch(workoutLogRepositoryProvider).getDays(uid);
  final mealsFuture = ref.watch(foodRecordDatesProvider(range).future);
  final days = await daysFuture;
  final meals = await mealsFuture;
  return (workouts: days.map((day) => day.date).toSet(), meals: meals);
});

final calendarScheduleProvider =
    FutureProvider.autoDispose<Map<int, List<Exercise>>>((ref) {
  ref.watch(workoutProvider);
  return ref.watch(workoutServiceProvider).loadWeeklyProgram();
});
