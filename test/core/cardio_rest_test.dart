import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/data/cardio_history_repository_impl.dart';
import 'package:gains_and_guide/core/data/workout_history_repository_impl.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/calendar/application/calendar_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/weekly_report/application/weekly_activity_view.dart';
import 'package:gains_and_guide/features/weekly_report/application/workout_progress_providers.dart';
import 'package:gains_and_guide/features/weekly_report/data/cardio_comparison_repository.dart';
import 'package:gains_and_guide/features/workout_review/application/session_review_providers.dart';
import 'package:gains_and_guide/features/workout_review/data/session_review_repository.dart';
import '../mocks/fake_deload_service.dart';
import '../mocks/fake_workout_service.dart';

class _Prefs extends Fake implements SharedPreferencesAsync {
  final data = <String, String>{};
  @override
  Future<String?> getString(String key) async => data[key];
  @override
  Future<void> setString(String key, String value) async {
    data[key] = value;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const owner = TokenUserIdentity('a');
  final walk = Exercise.initial(
      id: 'calendar_import_walk',
      name: '걷기',
      sets: 1,
      reps: 45,
      weight: 0,
      isCardio: true);
  final squat =
      Exercise.initial(id: 'squat', name: '스쿼트', sets: 2, reps: 5, weight: 40);
  late DateTime now;
  late FakeWorkoutService service;
  late ProviderContainer scope;
  late WorkoutNotifier session;
  late DatabaseHelper db;
  late _Prefs prefs;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    now = DateTime(2026, 12, 17);
    service = FakeWorkoutService()
      ..weeklyProgram = {
        4: [walk, squat],
        5: [walk],
        1: [walk]
      };
    prefs = _Prefs()..data['cardio_rest_line.v1.a'] = '525';
    scope = ProviderContainer(overrides: [
      userIdentityProvider.overrideWithValue(owner),
      diaryClockProvider.overrideWithValue(() => now),
      routineRepositoryProvider.overrideWithValue(RoutineRepository(db)),
      calendarScheduleProvider.overrideWith((_) async => service.weeklyProgram),
      activityPreferencesProvider.overrideWithValue(prefs),
      workoutProvider.overrideWith((_) =>
          WorkoutNotifier(service, FakeDeloadService(), owner, now: () => now)),
      cardioHistoryRepositoryProvider.overrideWithValue(
          CardioHistoryRepositoryImpl(db, userIdentity: owner)),
      workoutHistoryRepositoryProvider.overrideWithValue(
          WorkoutHistoryRepositoryImpl(db, userIdentity: owner)),
      cardioComparisonRepositoryProvider
          .overrideWithValue(CardioComparisonRepository(db, 'a')),
      sessionReviewRepositoryProvider
          .overrideWithValue(SessionReviewRepository(database: db)),
    ]);
  });
  tearDown(() async {
    scope.dispose();
    await (await db.database).close();
  });
  Future<void> start() async {
    scope.listen(workoutCardioRestSyncProvider, (_, __) {});
    session = scope.read(workoutProvider.notifier);
    await session.ready;
    await scope.pump();
  }

  Future<void> saveLoad() async {
    await db.saveCardioHistory([
      for (var i = 0; i < 3; i++)
        {
          'user_id': 'a',
          'cardio_name': '걷기',
          'date': '2026-12-16',
          'duration_minutes': 35,
          'rpe': 5
        },
      {
        'user_id': 'a',
        'cardio_name': '러닝',
        'date': '2026-12-16',
        'duration_minutes': 45
      },
    ]);
  }

  Future<void> refresh() async {
    await scope.pump();
    await scope.read(cardioRestProvider(progressDate(now)).future);
    await scope.pump();
  }

  test('홈은 같은 날의 운동을 한 번만 세고 유산소 시간은 모든 회차를 합산한다', () async {
    await saveLoad();
    await db.saveWorkoutHistory([
      for (final day in [6, 7, 13, 14, 14, 16, 18])
        {
          'user_id': 'a',
          'name': '스쿼트',
          'date': progressDate(DateTime(2026, 12, day))
        },
      {'user_id': 'b', 'name': '스쿼트', 'date': '2026-12-15'},
    ]);
    await db.saveCardioHistory([
      {
        'user_id': 'a',
        'cardio_name': '걷기',
        'date': '2026-12-17',
        'duration_minutes': 15
      },
    ]);
    final days =
        await scope.read(weeklyWorkoutDaysProvider('2026-12-17').future);
    expect(days.weekdays,
        {DateTime.monday, DateTime.wednesday, DateTime.thursday});
    expect(days.previous, 2);
    final report = await scope.read(cardioReportProvider('2026-12-17').future);
    expect(report.weeks.last.minutes, 165);
    expect(report.weeks[2].minutes, isNull);
  });

  test('기준선에 도달하면 오늘과 일요일까지 유산소만 제외하고 변경 시 순서와 근력 편집을 복원한다', () async {
    await saveLoad();
    await start();
    expect(session.state.single.id, 'squat');
    expect(session.cardioDeferred, isTrue);
    expect(service.currentSession!.first.id, walk.id);
    expect(service.dayPlans['a/2026-12-17']!.first.id, walk.id);
    expect(session.previewPlan('2026-12-16', [walk]), [walk]);
    expect(session.previewPlan('2026-12-20', [walk]), isEmpty);
    expect(session.previewPlan('2026-12-21', [walk]), [walk]);
    final markers = await scope.read(calendarRestMarkersProvider.future);
    expect(markers['2026-12-17'], isTrue);
    expect(markers['2026-12-18'], isFalse);
    expect(markers.containsKey('2026-12-21'), isFalse);
    session.updateSetWeight(0, 0, 55);
    await scope.read(cardioRestLineProvider.notifier).save(526);
    await refresh();
    expect(session.state.map((e) => e.id), [walk.id, squat.id]);
    expect(session.state.last.setWeights.first, 55);
    await scope.read(cardioRestLineProvider.notifier).save(500);
    await refresh();
    expect(session.state.single.id, squat.id);
    now = DateTime(2026, 12, 18);
    await session.refreshForCurrentDate();
    await refresh();
    expect(session.state, isEmpty);
    expect(session.cardioDeferred, isTrue);
    now = DateTime(2026, 12, 21);
    await session.refreshForCurrentDate();
    await refresh();
    expect(session.state.single.id, walk.id);
    expect(session.cardioDeferred, isFalse);
  });

  test('최근 4주 평균으로 산출한 기준선도 동일하게 적용된다', () async {
    prefs.data.clear();
    await db.saveCardioHistory([
      for (final date in [
        '2026-11-16',
        '2026-11-23',
        '2026-11-30',
        '2026-12-07'
      ])
        {
          'user_id': 'a',
          'cardio_name': '걷기',
          'date': date,
          'duration_minutes': 80,
          'rpe': 5
        },
    ]);
    await saveLoad();
    await start();
    expect(session.cardioDeferred, isTrue);
    expect(session.state.single.id, 'squat');
  });

  test('독립 유산소 기록이 들어오면 대기 중인 가져온 루틴을 재계산한다', () async {
    service.dayPlans['a/2026-12-17'] = [walk];
    await start();
    expect(session.state.single.id, walk.id);
    await saveLoad();
    scope.read(sessionReviewRevisionProvider.notifier).state++;
    await refresh();
    expect(session.state, isEmpty);
    expect(session.cardioDeferred, isTrue);
    expect(service.dayPlans['a/2026-12-17']!.single.id, walk.id);
    await session.toggleWorkoutTimer();
    expect(session.timer, isNull);
  });

  test('진행 중인 회차는 그대로 두고 기록 없이 타이머를 초기화하면 다시 적용한다', () async {
    await start();
    await session.toggleWorkoutTimer();
    await saveLoad();
    scope.read(sessionReviewRevisionProvider.notifier).state++;
    await refresh();
    expect(session.state.first.id, walk.id);
    expect(session.timer!.isRunning, isTrue);
    await session.resetWorkoutTimer();
    expect(session.state.single.id, squat.id);
  });

  test('미완료 기록이 복구된 회차는 제외하지 않는다', () async {
    await saveLoad();
    service.currentSession = [
      walk.copyWith(setStatus: [true], setActualReps: [30]),
      squat
    ];
    service.sessionDate = '2026-12-17';
    await start();
    expect(session.state.first.setActualReps, [30]);
    expect(session.cardioDeferred, isFalse);
  });
}
