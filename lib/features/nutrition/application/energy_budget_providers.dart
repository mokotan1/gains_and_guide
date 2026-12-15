import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/repository_providers.dart';
import '../domain/energy_budget.dart';
import '../domain/food_entry.dart';
import 'nutrition_providers.dart';

/// Per-user intake-budget settings. Must recompute when settings are saved.
final energyBudgetSettingsProvider =
    FutureProvider.autoDispose<EnergyBudgetSettings>((ref) {
  ref.watch(nutritionRevisionProvider);
  final owner = ref.watch(userIdentityProvider).userId;
  return ref.watch(nutritionRepositoryProvider).getEnergyBudgetSettings(owner);
});

/// Energy budget for a yyyy-MM-dd date. Must recompute reactively when body
/// composition, body profile, food entries, workouts/cardio, health data or
/// settings change, and (for today) as time passes.
final energyBudgetProvider =
    FutureProvider.autoDispose.family<EnergyBudget, String>((ref, date) async {
  final (settings, body, health, activity, entries) = await (
    ref.watch(energyBudgetSettingsProvider.future),
    ref.watch(bodyCompositionProvider(date).future),
    ref.watch(dayHealthProvider(date).future),
    ref.watch(recordedActivityEnergyProvider(date).future),
    ref.watch(foodEntriesProvider(date).future),
  ).wait;
  final (window, device) = health;
  final exercise = activity.workoutKcal;
  final exerciseInDeviceActive = activity.addLocalWorkoutToDeviceActive
      ? (exercise ?? 0) - (activity.localWorkoutKcal ?? 0)
      : (exercise ?? 0) -
          (activity.app.strengthMinutesEstimated
              ? activity.app.strengthKcal ?? 0
              : 0);
  return computeEnergyBudget(
    date: date,
    window: window,
    settings: settings,
    body: body,
    health: device,
    exerciseKcal: exercise,
    exerciseWeightNote: activity.weightNote,
    app: activity.app,
    duplicateExcludedKcal: activity.duplicateExcludedKcal,
    walkingKcal: activity.walkingKcal,
    exerciseInDeviceActiveKcal: exerciseInDeviceActive,
    intakeKcal: totalIntakeCalories(entries),
    intakeEntryCount: entries.length,
  );
});

/// Reloads the budget and its inputs so a failed read can be retried.
void refreshEnergyBudget(WidgetRef ref, String date) {
  ref.invalidate(energyBudgetSettingsProvider);
  ref.invalidate(bodyCompositionProvider(date));
  ref.invalidate(dayHealthProvider(date));
  ref.invalidate(recordedActivityEnergyProvider(date));
  ref.invalidate(foodEntriesProvider(date));
  ref.invalidate(energyBudgetProvider(date));
}
