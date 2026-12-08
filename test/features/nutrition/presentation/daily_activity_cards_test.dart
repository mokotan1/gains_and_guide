import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/domain/health/recorded_activity_energy.dart';
import 'package:gains_and_guide/core/domain/models/user_profile.dart';
import 'package:gains_and_guide/core/domain/repositories/body_profile_repository.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/data/body_composition_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/local_workout_energy_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/presentation/daily_activity_cards.dart';

class _BodyProfile implements BodyProfileRepository {
  @override
  Future<Map<String, dynamic>?> getProfile() async => {'weight': 75};

  @override
  Future<void> saveProfile(Map<String, dynamic> profile) async {}
}

class _BodyMeasurements extends BodyCompositionRepository {
  _BodyMeasurements() : super(DatabaseHelper.instance);

  BodyCompositionMeasurement? _measurement;

  @override
  Future<BodyCompositionMeasurement?> latestThrough(
    String userId,
    String date,
  ) async =>
      _measurement;

  @override
  Future<void> save(
      String userId, BodyCompositionMeasurement measurement) async {
    _measurement = measurement;
  }
}

class _WorkoutEnergy extends LocalWorkoutEnergyRepository {
  _WorkoutEnergy() : super(DatabaseHelper.instance);

  double? kcal;
  List<TimedActivity> windows = const [];

  @override
  Future<LocalWorkoutEnergy> estimate(
          String owner, String date, double bodyMassKg) async =>
      (kcal: kcal, windows: windows, hasUntimedCardio: false);
}

void main() {
  testWidgets('calculates resting calories from the diet card without a device',
      (tester) async {
    tester.view.physicalSize = const Size(360, 1050);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const date = '2026-12-07';
    final now = DateTime(2026, 12, 8, 18);
    final window = DiaryEnergyWindow.forDate(DateTime.parse(date), now: now);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        userIdentityProvider.overrideWithValue(const TokenUserIdentity('a')),
        bodyProfileRepositoryProvider.overrideWithValue(_BodyProfile()),
        onboardingProfileProvider.overrideWith((_) async => UserProfile(
              goal: TrainingGoal.values.first,
              level: TrainingLevel.values.first,
              frequency: WeeklyFrequency.values.first,
              equipment: const {},
              createdAt: now,
              birthYear: 1996,
            )),
        bodyCompositionRepositoryProvider
            .overrideWithValue(_BodyMeasurements()),
        diaryClockProvider.overrideWithValue(() => now),
        localWorkoutEnergyRepositoryProvider
            .overrideWithValue(_WorkoutEnergy()),
        dayHealthProvider.overrideWith((ref, selected) async => (
              window,
              const DiaryHealthDay(status: DiaryHealthStatus.unsupported),
            )),
        foodEntriesProvider.overrideWith((ref, selected) async => []),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: DailyActivityCards(date: date)),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('기초대사량 계산'));
    await tester.pumpAndSettle();

    final weight = find.widgetWithText(TextField, '체중 (kg)');
    final age = find.widgetWithText(TextField, '측정일의 만 나이 (세)');
    expect(tester.widget<TextField>(weight).controller!.text, '75.0');
    expect(tester.widget<TextField>(age).controller!.text, '30');
    await tester.enterText(find.widgetWithText(TextField, '키 (cm)'), '175');
    await tester.tap(find.text('공식의 성별 기준'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('여성 기준').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('체성분 저장'));
    await tester.pumpAndSettle();

    expect(find.text('기초 소모 추정'), findsOneWidget);
    expect(find.text('1,533 kcal/일'), findsOneWidget);
    expect(find.text('일부 활동 미반영'), findsOneWidget);
    expect(find.text('기초대사량 계산'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'updates the diet total after an app workout without Health Connect',
      (tester) async {
    tester.view.physicalSize = const Size(400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const date = '2026-12-07';
    final lateDay = DateTime(2026, 12, 8, 18);
    final workout = _WorkoutEnergy()
      ..windows = [
        TimedActivity(
          start: DateTime(2026, 12, 7, 10),
          end: DateTime(2026, 12, 7, 11),
          kind: TimedActivityKind.strength,
        ),
      ];
    var health = const DiaryHealthDay(status: DiaryHealthStatus.unsupported);
    final container = ProviderContainer(overrides: [
      userIdentityProvider.overrideWithValue(const TokenUserIdentity('a')),
      diaryClockProvider.overrideWithValue(() => lateDay),
      localWorkoutEnergyRepositoryProvider.overrideWithValue(workout),
      bodyCompositionProvider.overrideWith((ref, _) async =>
          const BodyCompositionMeasurement(
              date: date,
              weightKg: 75,
              kind: BodyCompositionKind.measuredBmr,
              value: 1800)),
      dayHealthProvider.overrideWith((ref, _) async => (
            DiaryEnergyWindow.forDate(DateTime.parse(date), now: lateDay),
            health,
          )),
      foodEntriesProvider.overrideWith((ref, _) async => []),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: DailyActivityCards(date: date)),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('기초 소모 추정'), findsOneWidget);

    workout.kcal = 143.75;
    container.read(nutritionRevisionProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(find.text('기초 + 앱 운동 추정'), findsOneWidget);
    expect(find.text('1,944 kcal'), findsOneWidget);
    await tester.ensureVisible(find.text('소모량 계산 내역'));
    await tester.tap(find.text('소모량 계산 내역'));
    await tester.pumpAndSettle();
    expect(find.text('앱 운동 추정 · 144 kcal'), findsOneWidget);

    health = DiaryHealthDay(deviceActiveKcal: 200, deviceActiveIntervals: [
      DiaryEnergyRecord(
          'device', DateTime(2026, 12, 7, 8), DateTime(2026, 12, 7, 9), 200),
    ]);
    container.invalidate(dayHealthProvider(date));
    await tester.pumpAndSettle();
    expect(find.text('2,144 kcal'), findsOneWidget);

    health = DiaryHealthDay(deviceActiveKcal: 200, deviceActiveIntervals: [
      DiaryEnergyRecord(
          'device', DateTime(2026, 12, 7, 10), DateTime(2026, 12, 7, 11), 200),
    ]);
    container.invalidate(dayHealthProvider(date));
    await tester.pumpAndSettle();
    expect(find.text('2,000 kcal'), findsOneWidget);
    expect(find.text('앱 운동 참고 · 144 kcal'), findsOneWidget);
  });

  testWidgets(
      'displays the real count beyond the goal and exposes expenditure details',
      (tester) async {
    tester.view.physicalSize = const Size(320, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const date = '2026-12-07';
    final window = DiaryEnergyWindow.forDate(
      DateTime(2026, 12, 7),
      now: DateTime(2026, 12, 8, 18),
    );

    await tester.pumpWidget(ProviderScope(
      overrides: [
        dayHealthProvider.overrideWith(
          (ref, selected) async => (
            window,
            const DiaryHealthDay(
              steps: 12480,
              stepsPermission: true,
              energyPermission: true,
              deviceTotalKcal: 2350,
            )
          ),
        ),
        bodyCompositionProvider.overrideWith((ref, date) async => null),
        foodEntriesProvider.overrideWith((ref, selected) async => const [
              FoodEntry(
                id: 'food',
                date: date,
                meal: 'breakfast',
                quantity: 1,
                food: FoodReference(
                  id: 'food',
                  name: 'test food',
                  unit: 'g',
                  source: 'test',
                  basisQuantity: 1,
                  basisCalories: 2100,
                ),
              ),
            ]),
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(child: DailyActivityCards(date: date)),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('12,480보'), findsOneWidget);
    expect(find.text('목표보다 2,480보 더 걸음'), findsOneWidget);
    expect(find.text('기록한 섭취가 추정 소모보다 250 kcal 적어요.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.text('소모량 계산 내역'));
    await tester.tap(find.text('소모량 계산 내역'));
    await tester.pumpAndSettle();
    expect(find.text('기초·활동을 포함한 기기 추정 · 2,350 kcal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
