import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/domain/health/recorded_activity_energy.dart';
import 'package:gains_and_guide/core/domain/models/user_profile.dart';
import 'package:gains_and_guide/core/domain/repositories/body_profile_repository.dart';
import 'package:gains_and_guide/core/domain/repositories/user_profile_repository.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/energy_budget_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/data/body_composition_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/diary_health_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/local_workout_energy_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/energy_budget.dart';
import 'package:gains_and_guide/features/nutrition/presentation/daily_activity_cards.dart';

class _BodyProfile implements BodyProfileRepository {
  @override
  Future<Map<String, dynamic>?> getProfile() async => {'weight': 75};

  @override
  Future<void> saveProfile(Map<String, dynamic> profile) async {}
}

class _UserProfile extends Fake implements UserProfileRepository {
  @override
  Future<UserProfile?> getProfile() async => null;
}

class _Settings extends Fake implements NutritionRepository {
  @override
  Future<EnergyBudgetSettings> getEnergyBudgetSettings(String userId) async =>
      const EnergyBudgetSettings();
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
  ActivityEnergy result = noActivityEnergy;

  @override
  Future<ActivityEnergy> estimateRecordedActivity(
    DiaryEnergyWindow window,
    double bodyMassKg, {
    List<TimedActivity> localWorkoutWindows = const [],
  }) async =>
      result;
}

void main() {
  testWidgets('출처 비교와 하루 걸음에 같은 삼성 헬스 기록을 표시한다', (tester) async {
    final now = DateTime(2026, 12, 15, 12, 34);
    final window = DiaryEnergyWindow.forDate(now, now: now);
    int? shared = 5032;
    var failed = false;
    const channel = MethodChannel('gains_and_guide/step_notification');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'enabled') return false;
      expect(call.method, 'dailySteps');
      expect(call.arguments.containsKey('today'), isFalse);
      expect(call.arguments['end'], now.millisecondsSinceEpoch);
      return {'samsung': shared == 5032 ? 2635 : shared};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(ProviderScope(
        overrides: [
          diaryClockProvider.overrideWithValue(() => now),
          bodyCompositionProvider.overrideWith((_, __) => null),
          dayHealthProvider.overrideWith((_, __) => (
                window,
                DiaryHealthDay(
                    steps: shared ?? 2035,
                    healthConnectSteps: 2000,
                    samsungSteps: shared,
                    samsungReadFailed: failed,
                    usingLocalSteps: shared == null,
                    stepsPermission: true)
              )),
        ],
        child: const MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    child: DailyActivityCards(date: '2026-12-15'))))));
    await tester.pumpAndSettle();
    expect(find.text('삼성 헬스 하루 합계'), findsOneWidget);
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('출처 비교');
    expect(
        find.descendant(
            of: find.byType(BottomSheet), matching: find.text('5,032보')),
        findsNWidgets(2));
    expect(find.text('2,000보'), findsOneWidget);
    expect(find.text('2,635보'), findsOneWidget);
    expect(find.textContaining('앱과 알림'), findsOneWidget);
    expect(find.textContaining('추정치'), findsNothing);
    await tap('닫기');
    expect(find.text('5,032보'), findsOneWidget);
    shared = 2000;
    await tap('출처 비교');
    expect(find.textContaining('전체 집계가 같아요'), findsOneWidget);
    await tap('닫기');
    shared = null;
    await tap('출처 비교');
    expect(find.textContaining('쓰기 권한'), findsOneWidget);
    await tap('닫기');
    failed = true;
    await tap('출처 비교');
    expect(find.textContaining('비교하지 못했어요'), findsOneWidget);
    expect(find.text('기록 없음'), findsNothing);
  });

  testWidgets('걸음 권한이 있으면 빈 날짜에 무기록과 동기화만 표시한다', (tester) async {
    const date = '2026-12-07';
    final now = DateTime(2026, 12, 8, 18);
    var health = const DiaryHealthDay(stepsPermission: true);
    final container = ProviderContainer(overrides: [
      diaryClockProvider.overrideWithValue(() => now),
      bodyCompositionProvider.overrideWith((_, __) => null),
      dayHealthProvider.overrideWith((_, __) => (
            DiaryEnergyWindow.forDate(DateTime.parse(date), now: now),
            health,
          )),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(
          home: Scaffold(body: DailyActivityCards(date: date))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('걸음 기록이 없어요.'), findsOneWidget);
    expect(find.text('다시 동기화'), findsOneWidget);
    expect(find.text('걸음 연결 필요'), findsNothing);
    expect(find.text('헬스 커넥트 연결'), findsNothing);

    health = const DiaryHealthDay();
    container.invalidate(dayHealthProvider(date));
    await tester.pumpAndSettle();
    expect(find.text('걸음 읽기 권한이 필요해요.'), findsOneWidget);
    expect(find.text('헬스 커넥트 연결'), findsOneWidget);
    expect(find.text('다시 동기화'), findsNothing);

    health = const DiaryHealthDay(stepsPermission: true, stepsReadFailed: true);
    container.invalidate(dayHealthProvider(date));
    await tester.pumpAndSettle();
    expect(find.text('걸음 수를 불러오지 못했어요.'), findsOneWidget);
    expect(find.text('다시 동기화'), findsOneWidget);
    expect(find.text('헬스 커넥트 연결'), findsNothing);
  });
  testWidgets('식단에서 프로필로 이동해 선택한 날짜의 기초대사량을 계산한다', (tester) async {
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
        userProfileRepositoryProvider.overrideWithValue(_UserProfile()),
        nutritionRepositoryProvider.overrideWithValue(_Settings()),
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
    expect(find.text('식사 미기록'), findsOneWidget);
    expect(find.text('섭취 한도 없음'), findsOneWidget);
    expect(find.text('기초대사량 계산기'), findsNothing);
    await tester.tap(find.text('프로필에서 체성분·목표 설정'));
    await tester.pumpAndSettle();
    expect(find.text('프로필'), findsOneWidget);
    await tester.tap(find.text('기초대사량 계산기'));
    await tester.pumpAndSettle();

    expect(find.text('측정일 · $date'), findsOneWidget);
    final weight = find.widgetWithText(TextField, '체중 (kg)');
    final age = find.widgetWithText(TextField, '측정일의 만 나이 (세)');
    expect(tester.widget<TextField>(weight).controller!.text, '75.0');
    expect(tester.widget<TextField>(age).controller!.text, '30');
    await tester.enterText(find.widgetWithText(TextField, '키 (cm)'), '175');
    await tester.tap(find.text('공식의 성별 기준'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('여성 기준').last);
    await tester.pumpAndSettle();
    expect(find.text('기초대사량 1,533 kcal/일'), findsOneWidget);
    await tester.ensureVisible(find.text('체성분 저장'));
    await tester.tap(find.text('체성분 저장'));
    await tester.pumpAndSettle();

    expect(find.text('1,533 kcal/일 · $date 측정'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('1,533 kcal'), findsOneWidget);
    expect(find.text('1,533 kcal/일'), findsOneWidget);
    expect(find.text('1,993 kcal'), findsOneWidget);
    expect(find.text('섭취 한도 1,693 kcal'), findsOneWidget);
    expect(find.text('일부 활동 미반영'), findsOneWidget);
    expect(find.text('프로필에서 체성분·목표 설정'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('생활 활동에서 앱과 기기 운동의 실제 중복 열량만 제외한다', (tester) async {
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
    final deviceActivity = _DeviceActivity();
    final container = ProviderContainer(overrides: [
      userIdentityProvider.overrideWithValue(const TokenUserIdentity('a')),
      diaryClockProvider.overrideWithValue(() => lateDay),
      diaryHealthRepositoryProvider.overrideWithValue(deviceActivity),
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
    expect(find.text('1,800 kcal'), findsOneWidget);
    expect(find.text('540 kcal'), findsOneWidget);
    expect(find.text('2,340 kcal'), findsOneWidget);

    health =
        const DiaryHealthDay(stepsPermission: true, energyPermission: true);
    container.invalidate(dayHealthProvider(date));
    await tester.pumpAndSettle();
    expect(find.text('열량 읽기 권한'), findsNothing);
    for (final active in [0, 110, 230]) {
      health = DiaryHealthDay(
          stepsPermission: true,
          energyPermission: true,
          activeEnergyPermission: true,
          deviceActiveKcal: active.toDouble());
      container.invalidate(dayHealthProvider(date));
      await tester.pumpAndSettle();
      final life = find
          .ancestor(
              of: find.text('생활 활동'), matching: find.byType(MergeSemantics))
          .first;
      expect(find.descendant(of: life, matching: find.text('$active kcal')),
          findsOneWidget);
      expect(
          find.descendant(
              of: life, matching: find.byType(LinearProgressIndicator)),
          findsNothing);
      expect(find.text('기기 기록'), findsOneWidget);
      expect(find.text('계수 추정'), findsNothing);
      expect(find.text('열량 읽기 권한'), findsNothing);
    }
    health = const DiaryHealthDay(status: DiaryHealthStatus.unsupported);
    container.invalidate(dayHealthProvider(date));

    workout.kcal = 143.75;
    container.read(nutritionRevisionProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(find.text('144 kcal'), findsOneWidget);
    expect(find.text('2,484 kcal'), findsOneWidget);
    expect(find.text('섭취 한도 2,184 kcal'), findsOneWidget);

    health = DiaryHealthDay(deviceActiveKcal: 700, deviceActiveIntervals: [
      DiaryEnergyRecord(
          'device', DateTime(2026, 12, 7, 8), DateTime(2026, 12, 7, 9), 700),
    ]);
    container.invalidate(dayHealthProvider(date));
    await tester.pumpAndSettle();
    expect(find.text('700 kcal'), findsOneWidget);
    expect(find.text('2,644 kcal'), findsOneWidget);

    health = DiaryHealthDay(deviceActiveKcal: 700, deviceActiveIntervals: [
      DiaryEnergyRecord(
          'device', DateTime(2026, 12, 7, 10), DateTime(2026, 12, 7, 11), 700),
    ]);
    container.invalidate(dayHealthProvider(date));
    await tester.pumpAndSettle();
    expect(find.text('556 kcal'), findsOneWidget);
    expect(find.text('144 kcal'), findsOneWidget);
    expect(find.text('2,500 kcal'), findsOneWidget);

    // The workout spans 10:00–11:00. Only half of the second device
    // interval overlaps it, even when the app estimate exceeds all activity.
    workout.kcal = 480;
    health = DiaryHealthDay(
      steps: 12000,
      deviceActiveKcal: 420,
      deviceActiveIntervals: [
        DiaryEnergyRecord(
            'device', DateTime(2026, 12, 7, 8), DateTime(2026, 12, 7, 9), 380),
        DiaryEnergyRecord('device', DateTime(2026, 12, 7, 9, 30),
            DateTime(2026, 12, 7, 10, 30), 40),
      ],
    );
    container.invalidate(dayHealthProvider(date));
    await tester.pumpAndSettle();
    final corrected = await container.read(energyBudgetProvider(date).future);
    expect(corrected.lifeActivityKcal, 400);
    expect(corrected.exerciseKcal, 480);
    expect(corrected.totalBurnFullDayKcal, 2680);
    expect(find.text('400 kcal'), findsOneWidget);
    expect(find.text('480 kcal'), findsOneWidget);
    expect(find.text('2,680 kcal'), findsOneWidget);

    // An imported workout in a separate window must not consume the
    // morning activity either. A fully covered interval can legitimately be 0.
    deviceActivity.result = (
      workoutKcal: 100.0,
      walkingKcal: null,
      workoutWindows: [
        TimedActivity(
          start: DateTime(2026, 12, 7, 12),
          end: DateTime(2026, 12, 7, 13),
          kind: TimedActivityKind.walking,
        ),
      ],
    );
    container.invalidate(dayHealthProvider(date));
    await tester.pumpAndSettle();
    final imported = await container.read(energyBudgetProvider(date).future);
    expect(imported.lifeActivityKcal, 400);
    expect(imported.exerciseKcal, 580);
    health = DiaryHealthDay(deviceActiveKcal: 65, deviceActiveIntervals: [
      DiaryEnergyRecord(
          'device', DateTime(2026, 12, 7, 12), DateTime(2026, 12, 7, 13), 65),
    ]);
    container.invalidate(dayHealthProvider(date));
    await tester.pumpAndSettle();
    final covered = await container.read(energyBudgetProvider(date).future);
    expect(covered.lifeActivityKcal, 0);
    expect(covered.totalBurnFullDayKcal, 2380);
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
                  intakeEntryCount: 1,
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
    expect(find.text('섭취 한도 2,200\n먹은 칼로리 2,100'), findsOneWidget);
    expect(find.text('삼성 헬스'), findsOneWidget);
    expect(find.text('2,350 kcal'), findsOneWidget);
    expect(find.text('하루 총 소모'), findsOneWidget);
    expect(find.text('2,500 kcal'), findsOneWidget);
    await tester.ensureVisible(find.text('계산 내역'));
    await tester.tap(find.text('계산 내역'));
    await tester.pumpAndSettle();
    expect(find.text('총 소모 2,500 − 적자 300 = 섭취 한도 2,200'), findsOneWidget);
    expect(find.textContaining('하루 예상'), findsNothing);
    expect(find.textContaining('남은 시간 기초 소모'), findsNothing);
    expect(find.textContaining('기기 추정 총소모'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
