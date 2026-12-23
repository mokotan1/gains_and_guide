import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:health/health.dart';
import 'package:sqflite/sqflite.dart' show DatabaseException;

import '../../../core/database/database_helper.dart';
import '../../../core/database/record_metrics.dart';
import '../../../core/domain/health/recorded_activity_energy.dart';
import '../../../core/providers/repository_providers.dart';
import '../data/body_composition_repository.dart';
import '../data/diary_health_repository.dart';
import '../data/local_workout_energy_repository.dart';
import '../data/nutrition_repository.dart';
import '../domain/daily_energy.dart';
import '../domain/food_entry.dart';

String nutritionDateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

final selectedDiaryDateProvider = StateProvider<DateTime>((_) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
});

final nutritionRepositoryProvider = Provider<NutritionRepository>(
  (_) => NutritionRepository(DatabaseHelper.instance),
);

final favoriteFoodsProvider = AsyncNotifierProvider.autoDispose
    .family<FavoriteFoodsNotifier, List<FoodReference>, String>(
        FavoriteFoodsNotifier.new);

class FavoriteFoodsNotifier
    extends AutoDisposeFamilyAsyncNotifier<List<FoodReference>, String> {
  @override
  Future<List<FoodReference>> build(String userId) =>
      ref.watch(nutritionRepositoryProvider).getFavoriteFoods(userId);

  Future<void> setFavorite(FoodReference food, bool favorite) async {
    final keepAlive = ref.keepAlive();
    try {
      await ref
          .read(nutritionRepositoryProvider)
          .setFavoriteFood(arg, food, favorite);
      state = AsyncData([
        if (favorite) food,
        ...state.requireValue.where((saved) => saved.id != food.id),
      ]);
    } finally {
      keepAlive.close();
    }
  }
}

/// 저장/삭제가 성공한 뒤 증가시켜 식단과 달력의 조회를 함께 갱신한다.
final nutritionRevisionProvider = StateProvider<int>((_) => 0);

final foodEntriesProvider =
    FutureProvider.family<List<FoodEntry>, String>((ref, date) {
  ref.watch(nutritionRevisionProvider);
  final userId = ref.watch(userIdentityProvider).userId;
  return ref.watch(nutritionRepositoryProvider).getEntries(userId, date);
});

final dailyCalorieTargetProvider = FutureProvider<int?>((ref) {
  ref.watch(nutritionRevisionProvider);
  final userId = ref.watch(userIdentityProvider).userId;
  return ref.watch(nutritionRepositoryProvider).getDailyCalorieTarget(userId);
});

final foodRecordDatesProvider =
    FutureProvider.family<Set<String>, (String, String)>((ref, range) {
  ref.watch(nutritionRevisionProvider);
  final userId = ref.watch(userIdentityProvider).userId;
  return ref
      .watch(nutritionRepositoryProvider)
      .getRecordedDates(userId, range.$1, range.$2);
});

final diaryHealthRepositoryProvider = Provider<DiaryHealthRepository>(
  (ref) {
    final owner = ref.watch(userIdentityProvider).userId;
    return DiaryHealthRepository(Health(),
        onReading: (window, day, observed) async {
      try {
        final db = await DatabaseHelper.instance.database;
        await RecordMetrics(db).capture(owner, window, day, observed);
      } on DatabaseException {
        // A failed local snapshot must not hide a live health reading.
      }
    });
  },
);

final diaryClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

final liveStepsProvider = StreamProvider.autoDispose((_) => watchTodaySteps());

final dayHealthProvider = FutureProvider.autoDispose
    .family<(DiaryEnergyWindow, DiaryHealthDay), String>((ref, date) async {
  ref.watch(nutritionRevisionProvider);
  final clock = ref.watch(diaryClockProvider);
  final window = DiaryEnergyWindow.forDate(DateTime.parse(date), now: clock());
  if (window.isToday) {
    final timer = Timer(const Duration(minutes: 1), ref.invalidateSelf);
    ref.onDispose(timer.cancel);
    // Re-read the shared energy sources after a change, never add sensor
    // steps to calories already counted by the device.
    Timer? pending;
    ref.listen(liveStepsProvider, (before, after) {
      final current = after.valueOrNull;
      if (current?.date != date ||
          before?.valueOrNull == null ||
          current == before?.valueOrNull) {
        return;
      }
      pending ??= Timer(const Duration(seconds: 10), ref.invalidateSelf);
    });
    ref.onDispose(() => pending?.cancel());
  }
  return (window, await ref.watch(diaryHealthRepositoryProvider).read(window));
});

final bodyCompositionRepositoryProvider = Provider<BodyCompositionRepository>(
  (_) => BodyCompositionRepository(DatabaseHelper.instance),
);

final bodyCompositionProvider = FutureProvider.autoDispose
    .family<BodyCompositionMeasurement?, String>((ref, date) {
  ref.watch(nutritionRevisionProvider);
  final owner = ref.watch(userIdentityProvider).userId;
  return ref
      .watch(bodyCompositionRepositoryProvider)
      .latestThrough(owner, date);
});

final diaryWeightProvider = FutureProvider.autoDispose
    .family<({double kg, String source})?, String>((ref, date) async {
  final body = ref.watch(bodyCompositionProvider(date).future);
  final owner = ref.watch(userIdentityProvider).userId;
  final measurements = ref.watch(bodyCompositionRepositoryProvider);
  final profile = ref.watch(bodyProfileRepositoryProvider);
  final isPast =
      date.compareTo(nutritionDateKey(ref.watch(diaryClockProvider)())) < 0;
  double? validWeight(Object? value) =>
      value is num && value.isFinite && value > 0 ? value.toDouble() : null;

  try {
    final measurement = await body;
    if (validWeight(measurement?.weightKg) case final weight?) {
      return (kg: weight, source: '체성분 기록 ${measurement!.date}');
    }
    if (measurement != null) {
      final previous = await measurements.latestWeightThrough(owner, date);
      if (validWeight(previous?.weightKg) case final weight?) {
        return (kg: weight, source: '체성분 기록 ${previous!.date}');
      }
    }
  } catch (_) {
    // A measurement read failure still allows a profile-based estimate.
  }
  try {
    final values = await profile.getProfile();
    final legacy = isPast ? (values?['legacy_weight_kg']) : null;
    final weight = validWeight(legacy ?? values?['weight']);
    if (weight == null) return null;
    return (
      kg: weight,
      source: legacy == null ? '현재 프로필 기준 추정' : '이전 프로필 기준 추정',
    );
  } catch (_) {
    return null;
  }
});

final localWorkoutEnergyRepositoryProvider =
    Provider<LocalWorkoutEnergyRepository>(
  (_) => LocalWorkoutEnergyRepository(DatabaseHelper.instance),
);

typedef RecordedDiaryEnergy = ({
  double? workoutKcal,
  double? walkingKcal,
  AppWorkoutEnergy app,
  double duplicateExcludedKcal,
  String? weightNote,
});

final recordedActivityEnergyProvider = FutureProvider.autoDispose
    .family<RecordedDiaryEnergy, String>((ref, date) async {
  ref.watch(nutritionRevisionProvider);
  final healthFuture = ref.watch(dayHealthProvider(date).future);
  final weightFuture = ref.watch(diaryWeightProvider(date).future);
  final owner = ref.watch(userIdentityProvider).userId;
  final activityRepo = ref.watch(localWorkoutEnergyRepositoryProvider);
  final healthRepo = ref.watch(diaryHealthRepositoryProvider);
  final (health, weight) = await (healthFuture, weightFuture).wait;
  final (window, deviceDay) = health;
  const empty = (
    workoutKcal: null,
    walkingKcal: null,
    app: AppWorkoutEnergy(),
    duplicateExcludedKcal: 0.0,
    weightNote: null,
  );
  if (!window.hasElapsed || owner.isEmpty) return empty;
  final mass = weight?.kg;
  final weightNote = weight == null
      ? null
      : '${weight.kg.toString().replaceFirst(RegExp(r'\.0$'), '')} kg · ${weight.source}';
  final local = await activityRepo.estimate(owner, date, mass);
  final intervals = deviceDay.deviceActiveIntervals;
  // A partial overlap only duplicates energy inside the workout window.
  // Cap each source separately so one estimate cannot consume another's kcal.
  double overlap(double? kcal, List<TimedActivity> windows) {
    if (kcal == null || kcal <= 0 || windows.isEmpty) return 0;
    return math.min(
        kcal, deviceActiveEnergyDuringWorkouts(window, intervals, windows));
  }

  final localOverlap = overlap(local.kcal, local.windows);
  if (deviceDay.deviceTotalKcal != null ||
      local.hasUntimedCardio ||
      deviceDay.status != DiaryHealthStatus.ready ||
      mass == null) {
    return (
      workoutKcal: local.kcal,
      walkingKcal: null,
      app: local.app,
      duplicateExcludedKcal: localOverlap,
      weightNote: local.kcal == null ? null : weightNote,
    );
  }
  final device = await healthRepo.estimateRecordedActivity(window, mass,
      localWorkoutWindows: local.windows);
  final workout = local.kcal == null && device.workoutKcal == null
      ? null
      : (local.kcal ?? 0) + (device.workoutKcal ?? 0);
  return (
    workoutKcal: workout,
    walkingKcal: device.walkingKcal,
    app: local.app,
    duplicateExcludedKcal:
        localOverlap + overlap(device.workoutKcal, device.workoutWindows),
    weightNote:
        workout == null && device.walkingKcal == null ? null : weightNote,
  );
});
