import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/domain/health/recorded_activity_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';

void main() {
  const composition = BodyCompositionMeasurement(
    date: '2026-12-07',
    weightKg: 75,
    muscleKg: 32,
    kind: BodyCompositionKind.bodyFatPercent,
    value: 20,
  );
  final day = DateTime(2026, 12, 7);
  final today = DateTime(2026, 12, 8, 18);
  final completed = DiaryEnergyWindow.forDate(day, now: today);

  test('estimates resting expenditure without a device or body fat data', () {
    for (final (sex, expected) in [
      (RestingEnergyEquationSex.male, 1698.75),
      (RestingEnergyEquationSex.female, 1532.75),
    ]) {
      final body = BodyCompositionMeasurement(
        date: '2026-12-07',
        weightKg: 75,
        heightCm: 175,
        ageYears: 30,
        equationSex: sex,
        kind: BodyCompositionKind.heightWeight,
      );
      final comparison = DailyEnergyComparison(window: completed, body: body);
      expect(body.dailyBmr, expected);
      expect(comparison.source, DailyEnergySource.restingOnly);
      expect(comparison.expenditureKcal, expected.round());
    }
  });

  test('height and weight estimation requires an adult age and formula sex',
      () {
    for (final (age, sex) in <(int?, RestingEnergyEquationSex?)>[
      (null, RestingEnergyEquationSex.male),
      (18, RestingEnergyEquationSex.female),
      (30, null),
    ]) {
      final body = BodyCompositionMeasurement(
        date: '2026-12-07',
        weightKg: 75,
        heightCm: 175,
        ageYears: age,
        equationSex: sex,
        kind: BodyCompositionKind.heightWeight,
      );
      expect(body.isValid, isFalse);
      expect(body.dailyBmr, isNull);
    }
  });

  test('measured BMR and lean mass work without using skeletal muscle', () {
    expect(composition.leanMassKg, 60);
    expect(composition.dailyBmr, 1820);
    expect(
      const BodyCompositionMeasurement(
        date: '2026-12-07',
        weightKg: 75,
        muscleKg: 32,
        kind: BodyCompositionKind.fatFreeMass,
        value: 60,
      ).dailyBmr,
      1820,
    );
    expect(
      const BodyCompositionMeasurement(
        date: '2026-12-07',
        weightKg: 75,
        muscleKg: 32,
      ).dailyBmr,
      isNull,
    );
  });

  test('trusted total replaces resting, active and walking estimates', () {
    final day = DailyEnergyComparison(
      window: completed,
      recordedIntakeKcal: 2100,
      body: composition,
      health: const DiaryHealthDay(
        steps: 12480,
        deviceTotalKcal: 2350,
        deviceActiveKcal: 530,
      ),
      workoutKcal: 300,
      walkingKcal: 230,
    );
    expect(day.source, DailyEnergySource.deviceTotal);
    expect(day.expenditureKcal, 2350);
    expect(day.differenceKcal, -250);
  });

  test('today runs from local midnight through the elapsed time', () {
    final window = DiaryEnergyWindow.forDate(today, now: today);
    final comparison = DailyEnergyComparison(
      window: window,
      recordedIntakeKcal: 1700,
      body: composition,
      health: const DiaryHealthDay(deviceActiveKcal: 300),
      workoutKcal: 170,
      walkingKcal: 130,
    );
    expect(window.isToday, isTrue);
    expect(window.start, DateTime(2026, 12, 8));
    expect(window.end, today);
    expect(comparison.expenditureKcal, 1665);
    expect(comparison.differenceKcal, 35);
    expect(comparison.isPartial, isTrue);
  });

  test('missing activity and an empty food diary cannot produce a balance', () {
    final missing = DailyEnergyComparison(
      window: completed,
      recordedIntakeKcal: 2100,
      body: composition,
      health: const DiaryHealthDay(steps: 10001),
    );
    expect(missing.expenditureKcal, 1820);
    expect(missing.differenceKcal, isNull);
    final empty = DailyEnergyComparison(
      window: completed,
      health: const DiaryHealthDay(deviceTotalKcal: 2350),
    );
    expect(empty.differenceKcal, isNull);
  });

  test('future dates have no elapsed resting energy', () {
    final window = DiaryEnergyWindow.forDate(DateTime(2026, 12, 9), now: today);
    final comparison = DailyEnergyComparison(window: window, body: composition);
    expect(window.isFuture, isTrue);
    expect(comparison.expenditureKcal, isNull);
  });

  test('one active source contributes nonoverlapping intervals only', () {
    final ten = day.add(const Duration(hours: 10));
    final noon = day.add(const Duration(hours: 12));
    final interval = [
      DiaryEnergyRecord('watch', day, ten, 180),
      DiaryEnergyRecord('watch', ten, noon, 120),
      DiaryEnergyRecord('watch', ten, noon, 120),
      DiaryEnergyRecord('phone', ten, noon, 220),
    ];
    expect(activeEnergyForWindow(completed, interval), 300);
    expect(trustedTotalEnergyForWindow(completed, interval), isNull);
    expect(
      trustedTotalEnergyForWindow(completed, [
        DiaryEnergyRecord('watch', day, ten, 1000),
        DiaryEnergyRecord('watch', ten, completed.end, 1350),
        DiaryEnergyRecord('other', ten, noon, 220),
      ]),
      2350,
    );
  });

  test('overlapping workout windows count the same device kcal once', () {
    DateTime at(int hour, [int minute = 0]) =>
        DateTime(2026, 12, 7, hour, minute);
    TimedActivity workout(DateTime start, DateTime end) => TimedActivity(
          start: start,
          end: end,
          kind: TimedActivityKind.strength,
        );
    final records = [DiaryEnergyRecord('device', at(9), at(10), 120)];
    expect(
      deviceActiveEnergyDuringWorkouts(completed, records, [
        workout(at(9, 10), at(9, 25)),
        workout(at(9, 15), at(9, 40)),
      ]),
      60,
    );
    expect(deviceActiveEnergyDuringWorkouts(completed, records, []), 0);
  });
}
