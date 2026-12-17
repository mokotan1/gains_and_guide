import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/data/body_profile_repository_impl.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/domain/health/workout_timing.dart';
import 'package:gains_and_guide/core/domain/repositories/body_profile_repository.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/energy_budget_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrient_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/data/body_composition_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/local_workout_energy_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/energy_budget.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/weekly_report/data/cardio_comparison_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _BodyProfile extends Fake implements BodyProfileRepository {
  @override
  Future<Map<String, dynamic>> getProfile() async => {'weight': 80};
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('심박 없는 비교 조건을 해당 날짜의 소모와 남은 열량에 한 번만 반영한다', () async {
    const date = '2026-12-16';
    const owner = 'member';
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final id = await db.insert('cardio_history', {
      'user_id': owner,
      'date': date,
      'cardio_name': 'Zone 2 걷기 (선택)',
      'duration_minutes': 45,
    });
    // Existing installations have the original comparison table.
    await db.execute('''CREATE TABLE cardio_comparison_details (
      user_id TEXT NOT NULL, record_key TEXT NOT NULL, course TEXT,
      distance_km REAL, rpe REAL, PRIMARY KEY(user_id, record_key))''');
    await db.insert('cardio_comparison_details', {
      'user_id': owner,
      'record_key': jsonEncode(['local', id]),
      'course': '런닝머신',
      'distance_km': 6.5,
      'rpe': 8.7,
    });
    final comparison = CardioComparisonRepository(helper, owner);
    final record =
        (await comparison.attachDetails(await db.query('cardio_history')))
            .single;
    expect(record.heartRate, isNull);
    final container = ProviderContainer(overrides: [
      userIdentityProvider.overrideWithValue(const TokenUserIdentity(owner)),
      bodyCompositionProvider.overrideWith((_, __) =>
          const BodyCompositionMeasurement(
              date: date,
              weightKg: 84,
              kind: BodyCompositionKind.measuredBmr,
              value: 1700)),
      energyBudgetSettingsProvider
          .overrideWith((_) => const EnergyBudgetSettings()),
      foodEntriesProvider.overrideWith((_, __) => const [
            FoodEntry(
                id: 'meal',
                date: date,
                meal: 'lunch',
                quantity: 100,
                food: FoodReference(
                    id: 'food',
                    name: 'Meal',
                    unit: 'g',
                    source: 'test',
                    basisQuantity: 100,
                    basisCalories: 2241))
          ]),
      localWorkoutEnergyRepositoryProvider
          .overrideWithValue(LocalWorkoutEnergyRepository(helper)),
      dayHealthProvider.overrideWith((_, day) => (
            DiaryEnergyWindow.forDate(DateTime.parse(day),
                now: DateTime(2026, 12, 17, 10)),
            const DiaryHealthDay(deviceTotalKcal: 2181),
          )),
    ]);
    addTearDown(container.dispose);
    final budget = energyBudgetProvider(date);
    container.listen(budget, (_, __) {});
    Future<void> check(int kcal) async {
      final result = await container.read(budget.future);
      expect(result.appCardioKcal, closeTo(kcal, 0.001));
      expect(result.totalBurnFullDayKcal!.round(), 2181 + kcal);
      expect(result.totalBurnSoFarKcal!.round(), 2181 + kcal);
      expect(result.intakeTargetKcal, 1881 + kcal);
      expect(result.remainingKcal, kcal - 360);
      expect(
          (await container.read(recordedActivityEnergyProvider(date).future))
              .app
              .cardioKcalById[id]!
              .round(),
          kcal);
    }

    await check(520);
    expect(
        (await db.query('cardio_comparison_details')).single['estimated_kcal'],
        closeTo(520, 0.001));
    for (final distance in [6.5, 3.0]) {
      await comparison.save(record,
          course: '런닝머신', distance: distance, rpe: 8.7);
      container.invalidate(recordedActivityEnergyProvider(date));
      await check(distance == 6.5 ? 520 : 120);
    }
    await comparison.save(record);
    container.invalidate(recordedActivityEnergyProvider(date));
    expect((await container.read(budget.future)).appCardioKcal, 126);
    expect(await db.query('cardio_comparison_details'), isEmpty);
    final original = (await db.query('cardio_history')).single;
    for (final key in ['avg_heart_rate', 'calories', 'distance_km', 'rpe']) {
      expect(original[key], isNull);
    }
  });

  test('past exercise and protein use the same stable weight and source',
      () async {
    const owner = 'member';
    const legacyDate = '2026-12-07';
    const measuredDate = '2026-12-08';
    const today = '2026-12-09';
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final bodyRepo = BodyCompositionRepository(helper);
    await db.insert('body_profile', {'id': 1, 'weight': 84});
    await bodyRepo.save(owner,
        const BodyCompositionMeasurement(date: measuredDate, weightKg: 84));
    for (final day in [legacyDate, measuredDate]) {
      await db.insert('cardio_history', {
        'cardio_name': '런닝머신',
        'duration_minutes': 15,
        'rpe': 7,
        'source': 'manual',
        'date': day,
        'user_id': owner,
      });
    }
    final container = ProviderContainer(overrides: [
      userIdentityProvider.overrideWithValue(const TokenUserIdentity(owner)),
      diaryClockProvider.overrideWithValue(() => DateTime(2026, 12, 9, 18)),
      bodyCompositionRepositoryProvider.overrideWithValue(bodyRepo),
      bodyProfileRepositoryProvider
          .overrideWithValue(BodyProfileRepositoryImpl(helper)),
      foodEntriesProvider.overrideWith((_, __) => []),
      localWorkoutEnergyRepositoryProvider
          .overrideWithValue(LocalWorkoutEnergyRepository(helper)),
      energyBudgetSettingsProvider
          .overrideWith((_) => const EnergyBudgetSettings()),
      dayHealthProvider.overrideWith((_, date) => (
            DiaryEnergyWindow.forDate(DateTime.parse(date),
                now: DateTime(2026, 12, 9, 18)),
            const DiaryHealthDay(status: DiaryHealthStatus.unsupported),
          )),
    ]);
    addTearDown(container.dispose);

    Future<void> verify(String day, String source) async {
      final budget = await container.read(energyBudgetProvider(day).future);
      final nutrition =
          await container.read(dailyNutritionProvider(day).future);
      expect(budget.exerciseKcal, 136.5);
      expect(budget.exerciseWeightNote, '84 kg · $source');
      expect(nutrition.proteinTargetGrams, closeTo(134.4, 1e-8));
      expect(nutrition.proteinTargetNote, contains(source));
    }

    await verify(legacyDate, '현재 프로필 기준 추정');
    await verify(measuredDate, '체성분 기록 $measuredDate');
    await bodyRepo.saveBodyProfile(owner, today, weightKg: 90, muscleKg: 33);
    container.read(nutritionRevisionProvider.notifier).state++;
    await verify(legacyDate, '이전 프로필 기준 추정');
    await verify(measuredDate, '체성분 기록 $measuredDate');
    expect((await container.read(diaryWeightProvider(today).future))?.kg, 90);
  });

  test('Samsung Health day includes untimed app workouts once', () async {
    const owner = 'member';
    const date = '2026-12-08';
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);

    final strength = [
      ('바벨 벤치 프레스', [(5, 57.5, 1), (5, 67.5, 1), (10, 77.5, 8)]),
      ('덤벨 숄더 프레스', [(12, 20.0, 5), (10, 22.5, 8), (10, 22.5, 10)]),
      ('사이드 래터럴', [(15, 7.5, 6), (15, 7.5, 6), (15, 7.5, 9)]),
      ('트라이셉스 푸쉬다운', [(15, 40.0, 6), (15, 40.0, 8), (15, 40.0, 10)]),
      ('행잉 레그 레이즈', [(12, 0.0, 7), (12, 0.0, 6), (12, 0.0, 8)]),
    ];
    for (final (name, sets) in strength) {
      for (final (index, (reps, weight, rpe)) in sets.indexed) {
        await db.insert('workout_history', {
          'name': name,
          'sets': index + 1,
          'reps': reps,
          'weight': weight,
          'rpe': rpe,
          'date': date,
          'is_failed': 0,
          'user_id': owner,
        });
      }
    }
    for (final (name, minutes, distance, rpe, source) in [
      ('HealthSync|걷기', 10, 1.92, null, 'health'),
      ('HealthSync|걷기', 18, 3.343, null, 'health'),
      ('런닝머신', 15, null, 7, 'manual'),
    ]) {
      await db.insert('cardio_history', {
        'cardio_name': name,
        'duration_minutes': minutes,
        'distance_km': distance,
        'rpe': rpe,
        'source': source,
        'date': date,
        'user_id': owner,
      });
    }
    var now = DateTime(2026, 12, 8, 22, 27);
    const samsung = DiaryHealthDay(
      steps: 11585,
      deviceTotalKcal: 2078,
      deviceActiveKcal: 498,
    );
    var health = samsung;
    var settings = const EnergyBudgetSettings();
    double? compositionWeight = 85;
    final container = ProviderContainer(overrides: [
      userIdentityProvider.overrideWithValue(const TokenUserIdentity(owner)),
      bodyProfileRepositoryProvider.overrideWithValue(_BodyProfile()),
      bodyCompositionProvider
          .overrideWith((_, __) => BodyCompositionMeasurement(
                date: date,
                weightKg: compositionWeight,
                kind: BodyCompositionKind.measuredBmr,
                value: 1665,
              )),
      energyBudgetSettingsProvider.overrideWith((_) => settings),
      foodEntriesProvider.overrideWith((_, __) => const []),
      localWorkoutEnergyRepositoryProvider.overrideWithValue(
        LocalWorkoutEnergyRepository(helper),
      ),
      dayHealthProvider.overrideWith((_, selected) => (
            DiaryEnergyWindow.forDate(DateTime.parse(selected), now: now),
            health,
          )),
    ]);
    addTearDown(container.dispose);
    final provider = energyBudgetProvider(date);
    container.listen(provider, (_, __) {});
    Future<EnergyBudget> current() => container.read(provider.future);

    final merged = await current();
    expect(merged.appStrengthMinutes, 45);
    expect(merged.appStrengthMinutesEstimated, isTrue);
    expect(merged.appStrengthMet, 5);
    expect(merged.appStrengthKcal, 255);
    expect(merged.appCardioKcal, closeTo(138.1, 0.1));
    expect(merged.exerciseKcal, closeTo(393.1, 0.1));
    expect(merged.appExtraKcal, closeTo(393.1, 0.1));
    expect(merged.duplicateExcludedKcal, 0);
    expect(
        merged.duplicateExcludedLabels,
        unorderedEquals([
          '걷기 10분 (삼성 헬스 기록)',
          '걷기 18분 (삼성 헬스 기록)',
        ]));
    expect(merged.totalBurnSoFarKcal, closeTo(2471, 1));
    expect(merged.deviceRestOfDayKcal, closeTo(107.5, 0.1));
    expect(merged.totalBurnFullDayKcal, closeTo(2578.6, 0.1));
    expect(merged.intakeTargetKcal, 2279);

    health = const DiaryHealthDay(status: DiaryHealthStatus.unsupported);
    container.invalidate(dayHealthProvider(date));
    final modeled = await current();
    expect(modeled.exerciseKcal, closeTo(393.1, 0.1));
    expect(modeled.totalBurnFullDayKcal, closeTo(2557.6, 0.1));

    now = DateTime(2026, 12, 9);
    health = samsung;
    container.invalidate(dayHealthProvider(date));
    final past = await current();
    expect(past.deviceRestOfDayKcal, 0);
    expect(past.totalBurnFullDayKcal, closeTo(2471, 1));
    expect(past.totalBurnSoFarKcal, past.totalBurnFullDayKcal);

    final start = DateTime(2026, 12, 8, 10);
    final end = DateTime(2026, 12, 8, 10, 40);
    await db.insert('workout_session_commits', {
      'user_id': owner,
      'date': date,
      'session_id': 'timer',
      'activity_timing_json': jsonEncode(WorkoutTiming(
        start: start,
        end: end,
        elapsedSeconds: 2400,
        strengthSeconds: 2400,
        intervals: [WorkoutInterval(start, end)],
      ).toJson()),
    });
    await db.update('cardio_history', {'rpe': 4},
        where: 'user_id = ? AND source = ?', whereArgs: [owner, 'manual']);
    health = DiaryHealthDay(
      deviceTotalKcal: 2078,
      deviceActiveKcal: 150,
      deviceActiveIntervals: [
        DiaryEnergyRecord('device', DateTime(2026, 12, 8, 9, 50),
            DateTime(2026, 12, 8, 10, 20), 90),
        DiaryEnergyRecord('device', DateTime(2026, 12, 8, 10, 20),
            DateTime(2026, 12, 8, 10, 50), 60),
      ],
    );
    settings = const EnergyBudgetSettings(
      mode: IntakeTargetMode.fixedPlusExercise,
      fixedTargetKcal: 2000,
    );
    container.invalidate(dayHealthProvider(date));
    container.invalidate(energyBudgetSettingsProvider);
    container.read(nutritionRevisionProvider.notifier).state++;
    final timed = await current();
    expect(timed.appStrengthMinutes, 40);
    expect(timed.appStrengthMinutesEstimated, isFalse);
    expect(timed.appStrengthKcal, closeTo(226.7, 0.1));
    expect(timed.appCardioKcal, closeTo(53.1, 0.1));
    expect(timed.duplicateExcludedKcal, 100);
    expect(timed.appExtraKcal, closeTo(179.8, 0.1));
    expect(timed.intakeTargetKcal, 2180);

    compositionWeight = null;
    container.invalidate(bodyCompositionProvider(date));
    final fallback = await current();
    expect(fallback.appStrengthKcal, closeTo(213.3, 0.1));
    expect(fallback.appCardioKcal, 50);
  });

  test('a mounted budget updates its BMR, target, and intake on save',
      () async {
    const owner = 'member';
    const date = '2026-12-08';
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final bodyRepo = BodyCompositionRepository(helper);
    final nutritionRepo = NutritionRepository(helper);
    await bodyRepo.save(
        owner,
        const BodyCompositionMeasurement(
          date: '2026-12-07',
          weightKg: 85,
          kind: BodyCompositionKind.heightWeight,
          heightCm: 170,
          ageYears: 24,
          equationSex: RestingEnergyEquationSex.male,
        ));
    final container = ProviderContainer(overrides: [
      userIdentityProvider.overrideWithValue(const TokenUserIdentity(owner)),
      diaryClockProvider.overrideWithValue(() => DateTime(2026, 12, 8, 12)),
      nutritionRepositoryProvider.overrideWithValue(nutritionRepo),
      bodyCompositionRepositoryProvider.overrideWithValue(bodyRepo),
      localWorkoutEnergyRepositoryProvider.overrideWithValue(
        LocalWorkoutEnergyRepository(helper),
      ),
    ]);
    addTearDown(container.dispose);
    final provider = energyBudgetProvider(date);
    container.listen(provider, (_, __) {});
    Future<EnergyBudget> current() => container.read(provider.future);
    expect((await current()).bmrFullDayKcal, 1797.5);

    await bodyRepo.saveBodyProfile(owner, date, weightKg: 80, muscleKg: 32);
    container.read(nutritionRevisionProvider.notifier).state++;
    final updated = await current();
    expect(updated.bmrFullDayKcal, 1747.5);
    expect(updated.intakeTargetKcal, 1972);

    await nutritionRepo.setEnergyBudgetSettings(
      owner,
      const EnergyBudgetSettings(
          mode: IntakeTargetMode.fixed, fixedTargetKcal: 2000),
    );
    await nutritionRepo.saveEntry(
        owner,
        const FoodEntry(
          id: 'entry',
          date: date,
          meal: 'lunch',
          quantity: 100,
          food: FoodReference(
              id: 'rice',
              name: 'Rice',
              unit: 'g',
              source: 'test',
              basisQuantity: 100,
              basisCalories: 150),
        ));
    container.read(nutritionRevisionProvider.notifier).state++;
    expect((await current()).intakeTargetKcal, 2000);
    expect((await current()).remainingKcal, 1850);

    await nutritionRepo.setEnergyBudgetSettings(
      owner,
      const EnergyBudgetSettings(
        mode: IntakeTargetMode.fixedPlusExercise,
        fixedTargetKcal: 2000,
      ),
    );
    await db.insert('cardio_history', {
      'user_id': owner,
      'date': date,
      'cardio_name': 'running',
      'duration_minutes': 30,
    });
    container.read(nutritionRevisionProvider.notifier).state++;
    expect((await current()).exerciseKcal, 260);
    expect((await current()).intakeTargetKcal, 2260);
  });

  testWidgets('today’s elapsed burn updates after a minute', (tester) async {
    const date = '2026-12-08';
    var now = DateTime(2026, 12, 8, 12);
    final container = ProviderContainer(overrides: [
      diaryClockProvider.overrideWithValue(() => now),
      energyBudgetSettingsProvider
          .overrideWith((_) => const EnergyBudgetSettings()),
      bodyCompositionProvider
          .overrideWith((_, __) => const BodyCompositionMeasurement(
                date: date,
                kind: BodyCompositionKind.measuredBmr,
                value: 2400,
              )),
      foodEntriesProvider.overrideWith((_, __) => const []),
      recordedActivityEnergyProvider.overrideWith((_, __) => (
            workoutKcal: null,
            walkingKcal: null,
            app: const AppWorkoutEnergy(),
            duplicateExcludedKcal: 0.0,
            weightNote: null,
          )),
    ]);
    final provider = energyBudgetProvider(date);
    container.listen(provider, (_, __) {});
    try {
      expect((await container.read(provider.future)).bmrSoFarKcal, 1200);
      now = now.add(const Duration(minutes: 1));
      await tester.pump(const Duration(minutes: 1));
      expect((await container.read(provider.future)).bmrSoFarKcal,
          closeTo(1201.6667, 0.0001));
    } finally {
      container.dispose();
    }
  });
}
