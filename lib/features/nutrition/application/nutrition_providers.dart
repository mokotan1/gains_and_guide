import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:health/health.dart';

import '../../../core/database/database_helper.dart';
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
  (_) => DiaryHealthRepository(Health()),
);

final diaryClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

final dayHealthProvider = FutureProvider.autoDispose
    .family<(DiaryEnergyWindow, DiaryHealthDay), String>((ref, date) async {
  ref.watch(nutritionRevisionProvider);
  final clock = ref.watch(diaryClockProvider);
  final window = DiaryEnergyWindow.forDate(DateTime.parse(date), now: clock());
  return (window, await ref.watch(diaryHealthRepositoryProvider).read(window));
});

final bodyCompositionRepositoryProvider = Provider<BodyCompositionRepository>(
  (_) => BodyCompositionRepository(DatabaseHelper.instance),
);

final bodyCompositionProvider = FutureProvider.autoDispose
    .family<BodyCompositionMeasurement?, String>((ref, date) {
  final owner = ref.watch(userIdentityProvider).userId;
  return ref
      .watch(bodyCompositionRepositoryProvider)
      .latestThrough(owner, date);
});

final localWorkoutEnergyRepositoryProvider =
    Provider<LocalWorkoutEnergyRepository>(
  (_) => LocalWorkoutEnergyRepository(DatabaseHelper.instance),
);

typedef RecordedDiaryEnergy = ({
  double? workoutKcal,
  double? walkingKcal,
  double? localWorkoutKcal,
  bool addLocalWorkoutToDeviceActive,
});

final recordedActivityEnergyProvider = FutureProvider.autoDispose
    .family<RecordedDiaryEnergy, String>((ref, date) async {
  ref.watch(nutritionRevisionProvider);
  final health = ref.watch(dayHealthProvider(date)).valueOrNull;
  final body = ref.watch(bodyCompositionProvider(date)).valueOrNull;
  final window = health?.$1 ??
      DiaryEnergyWindow.forDate(DateTime.parse(date),
          now: ref.watch(diaryClockProvider)());
  const empty = (
    workoutKcal: null,
    walkingKcal: null,
    localWorkoutKcal: null,
    addLocalWorkoutToDeviceActive: false,
  );
  if (!window.hasElapsed || body?.dailyBmr == null) return empty;

  final owner = ref.watch(userIdentityProvider).userId;
  final activityRepo = ref.watch(localWorkoutEnergyRepositoryProvider);
  final healthRepo = ref.watch(diaryHealthRepositoryProvider);
  final mass = body?.weightKg;
  if (mass == null || !mass.isFinite || mass <= 0) return empty;
  final local = await activityRepo.estimate(owner, date, mass);
  final deviceDay = health?.$2;
  if (local.hasUntimedCardio ||
      deviceDay?.status != DiaryHealthStatus.ready ||
      deviceDay?.deviceTotalKcal != null ||
      deviceDay?.deviceActiveKcal != null) {
    final intervals = deviceDay?.deviceActiveIntervals ?? const [];
    final distinctFromActive = !local.hasUntimedCardio &&
        local.windows.isNotEmpty &&
        intervals.isNotEmpty &&
        !local.windows.any((window) => intervals.any((record) =>
            window.start.isBefore(record.end) &&
            record.start.isBefore(window.end)));
    return (
      workoutKcal: local.kcal,
      walkingKcal: null,
      localWorkoutKcal: local.kcal,
      addLocalWorkoutToDeviceActive: distinctFromActive,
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
    localWorkoutKcal: local.kcal,
    addLocalWorkoutToDeviceActive: false,
  );
});
