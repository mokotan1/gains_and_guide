import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/energy_budget.dart';

void main() {
  const date = '2026-12-08';
  const body = BodyCompositionMeasurement(
    date: '2026-12-07',
    kind: BodyCompositionKind.measuredBmr,
    value: 1665,
  );

  EnergyBudget budget({
    DateTime? now,
    BodyCompositionMeasurement? measurement = body,
    EnergyBudgetSettings settings = const EnergyBudgetSettings(),
    DiaryHealthDay health = const DiaryHealthDay(),
    double? exerciseKcal,
    AppWorkoutEnergy? app,
    double duplicateExcludedKcal = 0,
    double? walkingKcal,
    double? exerciseInDeviceActiveKcal,
    int intakeKcal = 0,
  }) =>
      computeEnergyBudget(
        date: date,
        window: DiaryEnergyWindow.forDate(DateTime(2026, 12, 8),
            now: now ?? DateTime(2026, 12, 9)),
        settings: settings,
        body: measurement,
        health: health,
        exerciseKcal: exerciseKcal,
        app: app,
        duplicateExcludedKcal: duplicateExcludedKcal,
        walkingKcal: walkingKcal,
        exerciseInDeviceActiveKcal: exerciseInDeviceActiveKcal,
        intakeKcal: intakeKcal,
      );

  test('past day totals include the full baseline and net exercise', () {
    final result = budget(exerciseKcal: 212.5, intakeKcal: 1800);
    expect(result.bodyDate, '2026-12-07');
    expect(result.bmrSourceLabel, '검사표 입력값');
    expect(result.bmrFullDayKcal, 1665);
    expect(result.lifeActivityKcal, closeTo(499.5, 0.0001));
    expect(result.lifeActivityIsBaseline, isTrue);
    expect(result.activityKcal, closeTo(712, 0.0001));
    expect(result.totalBurnFullDayKcal, closeTo(2377, 0.0001));
    expect(result.totalBurnSoFarKcal, result.totalBurnFullDayKcal);
    expect(result.intakeTargetKcal, 2077);
    expect(result.remainingKcal, 277);
  });

  test('today prorates BMR and baseline while counting completed exercise', () {
    final result = budget(now: DateTime(2026, 12, 8, 12), exerciseKcal: 212.5);
    expect(result.isToday, isTrue);
    expect(result.bmrSoFarKcal, 832.5);
    expect(result.lifeActivitySoFarKcal, closeTo(249.75, 0.0001));
    expect(result.totalBurnSoFarKcal, closeTo(1294.75, 0.0001));
    expect(result.totalBurnFullDayKcal, closeTo(2377, 0.0001));
    expect(result.isPartial, isTrue);
  });

  test('measured walking replaces the baseline and counts in full so far', () {
    final result = budget(now: DateTime(2026, 12, 8, 12), walkingKcal: 650);
    expect(result.lifeActivityKcal, 650);
    expect(result.lifeActivityIsBaseline, isFalse);
    expect(result.totalBurnSoFarKcal, 1482.5);
    expect(result.totalBurnFullDayKcal, 2315);
  });

  test('small walking records replace the full-day estimate even at noon', () {
    final result = budget(now: DateTime(2026, 12, 8, 12), walkingKcal: 80);
    expect(result.lifeActivityKcal, 80);
    expect(result.lifeActivityIsBaseline, isFalse);
    expect(result.totalBurnSoFarKcal, 912.5);
    expect(result.totalBurnFullDayKcal, 1745);
  });

  test('device activity below the estimate updates burn and remaining kcal',
      () {
    for (final active in [0.0, 100.0, 380.0, 410.0]) {
      final result = budget(
        health: DiaryHealthDay(deviceActiveKcal: active),
        walkingKcal: 150,
        exerciseKcal: 100,
        intakeKcal: 1200,
      );
      final net = (active - 100).clamp(0, double.infinity);
      expect(result.lifeActivityIsBaseline, isFalse);
      expect(result.lifeActivityKcal, net);
      expect(result.totalBurnFullDayKcal, 1765 + net);
      expect(result.remainingKcal, active > 300 ? 165 + active : 465);
    }
  });

  test('device active energy subtracts overlapping exercise', () {
    final result = budget(
      health: const DiaryHealthDay(deviceActiveKcal: 900),
      exerciseKcal: 300,
      exerciseInDeviceActiveKcal: 250,
    );
    expect(result.lifeActivityKcal, 650);
    expect(result.activityKcal, 950);
    expect(result.lifeActivityIsBaseline, isFalse);
  });

  test('device total, app exercise and remaining BMR form the projection', () {
    final result = budget(
      now: DateTime(2026, 12, 8, 12),
      health: const DiaryHealthDay(deviceTotalKcal: 2500),
      exerciseKcal: 212.5,
    );
    expect(result.deviceTotalKcal, 2500);
    expect(result.deviceTotalSoFarKcal, 2500);
    expect(result.deviceRestOfDayKcal, 832.5);
    expect(result.totalBurnFullDayKcal, 3545);
    expect(result.totalBurnSoFarKcal, 2712.5);
    expect(result.intakeTargetKcal, 3245);
    expect(result.isPartial, isFalse);
  });

  test('a high deficit floors the intake target at rounded BMR', () {
    expect(
        budget(settings: const EnergyBudgetSettings(deficitKcal: 1000))
            .intakeTargetKcal,
        1665);
  });

  test('device overlap cannot subtract from the device total or fixed target',
      () {
    final result = budget(
      health: const DiaryHealthDay(deviceTotalKcal: 2500),
      settings: const EnergyBudgetSettings(
        mode: IntakeTargetMode.fixedPlusExercise,
        fixedTargetKcal: 2000,
      ),
      app: const AppWorkoutEnergy(strengthKcal: 50),
      exerciseKcal: 300,
      duplicateExcludedKcal: 70,
    );
    expect(result.exerciseKcal, 50);
    expect(result.duplicateExcludedKcal, 70);
    expect(result.appExtraKcal, 0);
    expect(result.totalBurnSoFarKcal, 2500);
    expect(result.intakeTargetKcal, 2000);
  });

  test('device workout estimates contribute only without a device total', () {
    const app = AppWorkoutEnergy();
    expect(budget(app: app, exerciseKcal: 100).exerciseKcal, 100);
    final merged = budget(
      app: app,
      exerciseKcal: 100,
      health: const DiaryHealthDay(deviceTotalKcal: 2500),
    );
    expect(merged.exerciseKcal, isNull);
    expect(merged.appExtraKcal, 0);
  });

  test('fixed modes use the saved target and optionally add exercise', () {
    expect(
        budget(
                settings: const EnergyBudgetSettings(
                  mode: IntakeTargetMode.fixed,
                  fixedTargetKcal: 2000,
                ),
                exerciseKcal: 212.5)
            .intakeTargetKcal,
        2000);
    expect(
        budget(
                settings: const EnergyBudgetSettings(
                  mode: IntakeTargetMode.fixedPlusExercise,
                  fixedTargetKcal: 2000,
                ),
                exerciseKcal: 212.5,
                intakeKcal: 2300)
            .remainingKcal,
        -87);
    expect(
        budget(
                settings: const EnergyBudgetSettings(
                  mode: IntakeTargetMode.fixedPlusExercise,
                ),
                exerciseKcal: 212.5)
            .intakeTargetKcal,
        isNull);
  });

  test('device total supports expenditure mode without BMR', () {
    final result = budget(
      measurement: null,
      settings: const EnergyBudgetSettings(fixedTargetKcal: 1900),
      health: const DiaryHealthDay(deviceTotalKcal: 2500),
    );
    expect(result.totalBurnFullDayKcal, 2500);
    expect(result.deviceRestOfDayKcal, 0);
    expect(result.intakeTargetKcal, 2200);
    expect(budget(measurement: null).remainingKcal, isNull);
  });
}
