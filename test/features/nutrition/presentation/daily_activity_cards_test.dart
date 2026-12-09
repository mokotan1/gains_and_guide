import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/domain/health/recorded_activity_energy.dart';
import 'package:gains_and_guide/core/domain/models/user_profile.dart';
import 'package:gains_and_guide/core/domain/repositories/body_profile_repository.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/energy_budget_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/data/body_composition_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/diary_health_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/local_workout_energy_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/energy_budget.dart';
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
  Future<void> saveAndSyncProfile(
    String userId,
    BodyCompositionMeasurement measurement, {
    required String today,
  }) async {
    _measurement = measurement;
  }
}

class _WorkoutEnergy extends LocalWorkoutEnergyRepository {
  _WorkoutEnergy() : super(DatabaseHelper.instance);

  double? kcal;
  List<TimedActivity> windows = const [];

  @override
  Future<LocalWorkoutEnergy> estimate(
          String owner, String date, double? bodyMassKg) async =>
      (
        kcal: kcal,
        windows: windows,
        hasUntimedCardio: false,
        app: AppWorkoutEnergy(strengthKcal: kcal),
      );
}

class _DeviceActivity extends Fake implements DiaryHealthRepository {
  @override
  Future<({double? workoutKcal, double? walkingKcal})> estimateRecordedActivity(
    DiaryEnergyWindow window,
    double bodyMassKg, {
    List<TimedActivity> localWorkoutWindows = const [],
  }) async =>
      (workoutKcal: null, walkingKcal: null);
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
        energyBudgetSettingsProvider
            .overrideWith((ref) => const EnergyBudgetSettings()),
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
          body: SingleChildScrollView(
            child: DailyActivityCards(date: date, showEnergyBudget: true),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('목표 없음'), findsOneWidget);
    await tester.tap(find.text('체성분·목표 수정'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('체성분 수정'));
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

    expect(find.text('기초대사량 1,533'), findsOneWidget);
    expect(find.text('1,533 kcal/일'), findsOneWidget);
    expect(find.text('= 총 소모 1,993 kcal (하루 예상)'), findsOneWidget);
    expect(find.text('남은 칼로리 1,693 kcal'), findsOneWidget);
    expect(find.text('일부 활동 미반영'), findsOneWidget);
    expect(find.text('체성분 입력·수정'), findsOneWidget);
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
      diaryHealthRepositoryProvider.overrideWithValue(_DeviceActivity()),
      localWorkoutEnergyRepositoryProvider.overrideWithValue(workout),
      energyBudgetSettingsProvider
          .overrideWith((ref) => const EnergyBudgetSettings()),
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
          body: SingleChildScrollView(
            child: DailyActivityCards(date: date, showEnergyBudget: true),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('기초대사량 1,800'), findsOneWidget);
    expect(find.text('+ 생활 활동 540'), findsOneWidget);
    expect(find.text('= 총 소모 2,340 kcal (하루 예상)'), findsOneWidget);

    workout.kcal = 143.75;
    container.read(nutritionRevisionProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(find.text('+ 운동 144'), findsOneWidget);
    expect(find.text('= 총 소모 2,484 kcal (하루 예상)'), findsOneWidget);
    expect(find.text('남은 칼로리 2,184 kcal'), findsOneWidget);

    health = DiaryHealthDay(deviceActiveKcal: 700, deviceActiveIntervals: [
      DiaryEnergyRecord(
          'device', DateTime(2026, 12, 7, 8), DateTime(2026, 12, 7, 9), 700),
    ]);
    container.invalidate(dayHealthProvider(date));
    await tester.pumpAndSettle();
    expect(find.text('+ 생활 활동 700'), findsOneWidget);
    expect(find.text('= 총 소모 2,644 kcal (하루 예상)'), findsOneWidget);

    health = DiaryHealthDay(deviceActiveKcal: 700, deviceActiveIntervals: [
      DiaryEnergyRecord(
          'device', DateTime(2026, 12, 7, 10), DateTime(2026, 12, 7, 11), 700),
    ]);
    container.invalidate(dayHealthProvider(date));
    await tester.pumpAndSettle();
    expect(find.text('+ 생활 활동 556'), findsOneWidget);
    expect(find.text('+ 운동 144'), findsOneWidget);
    expect(find.text('= 총 소모 2,500 kcal (하루 예상)'), findsOneWidget);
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
        energyBudgetProvider
            .overrideWith((ref, selected) async => const EnergyBudget(
                  date: date,
                  isToday: false,
                  settings: EnergyBudgetSettings(),
                  deviceTotalSoFarKcal: 2350,
                  deviceRestOfDayKcal: 0,
                  appExtraKcal: 150,
                  appCardioKcal: 150,
                  exerciseKcal: 150,
                  totalBurnSoFarKcal: 2500,
                  totalBurnFullDayKcal: 2500,
                  intakeKcal: 2100,
                  intakeTargetKcal: 2200,
                  remainingKcal: 100,
                )),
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
      ],
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(
            child: DailyActivityCards(date: date, showEnergyBudget: true),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('12,480보'), findsOneWidget);
    expect(find.text('목표보다 2,480보 더 걸음'), findsOneWidget);
    expect(find.text('남은 칼로리 100 kcal'), findsOneWidget);
    expect(find.text('섭취 한도 2,200 · 먹은 칼로리 2,100'), findsOneWidget);
    expect(find.text('기기 총소모 (삼성 헬스) 2,350'), findsOneWidget);
    expect(find.text('= 총 소모 2,500 kcal'), findsOneWidget);
    expect(find.text('총 소모 2,500 − 적자 300 = 섭취 한도 2,200'), findsOneWidget);
    expect(find.textContaining('하루 예상'), findsNothing);
    expect(find.textContaining('남은 시간 기초 소모'), findsNothing);
    expect(find.textContaining('기기 추정 총소모'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
