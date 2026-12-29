import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gains_and_guide/core/auth/user_identity.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/domain/health/workout_timing.dart';
import 'package:gains_and_guide/core/domain/models/deload_recommendation.dart';
import 'package:gains_and_guide/core/domain/repositories/cardio_history_repository.dart';
import 'package:gains_and_guide/core/domain/repositories/progression_repository.dart';
import 'package:gains_and_guide/core/domain/repositories/workout_history_repository.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/calendar_import/domain/calendar_catalog_matcher.dart';
import 'package:gains_and_guide/features/calendar_import/domain/calendar_event_parser.dart';
import 'package:gains_and_guide/features/weekly_report/data/routine_progress_repository.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review_generator.dart';
import 'package:gains_and_guide/features/routine/application/workout_service.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/nutrition/data/local_workout_energy_repository.dart';
import '../mocks/fake_deload_service.dart';

class _Identity implements UserIdentity {
  @override
  String get userId => 'atomic-user';
}

class _History implements WorkoutHistoryRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Cardio implements CardioHistoryRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Progression implements ProgressionRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _CleanupFailure extends WorkoutService {
  _CleanupFailure(RoutineRepository repository)
      : super(repository, _History(), _Cardio(), _Progression());
  @override
  Future<void> clearSession() async => throw StateError('prefs cleanup failed');
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('completed W6 links the actual 3+ to C2 even before review caching',
      () async {
    const date = '2026-12-17', owner = 'atomic-user';
    final now = DateTime.parse(date);
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final repo = RoutineRepository(helper);
    final store = CycleRepository(helper, owner);
    final parser = CalendarEventParser(CalendarCatalogMatcher(const [
      CalendarCatalogExercise(
          catalogId: 1, name: '데드', displayName: '바벨 데드리프트', isCardio: false),
    ]));
    final parsed = parser.parse(
        title: '🏋️ W6 데드 102.5×3 / 117.5×3 / 132.5×3+',
        description: 'C2 2주차 · 데드 TM 147.5kg',
        sourceId: 'main');
    final exercise = parsed.planDrafts.single.exercise!;
    await repo.importCalendarWorkouts(owner, {
      date: [exercise]
    }, {}, expectedPlans: {
      date: null
    });
    expect(await store.load(), isEmpty);
    final service = WorkoutService(repo, _History(), _Cardio(), _Progression(),
        userIdentity: _Identity(), now: () => now);
    final notifier = WorkoutNotifier(service, FakeDeloadService(), _Identity(),
        now: () => now);
    addTearDown(notifier.dispose);
    await notifier.ready;
    await notifier.toggleWorkoutTimer();
    for (final (i, reps) in [3, 3, 5].indexed) {
      notifier.completeSet(0, i, reps, rpe: 8);
    }
    final settlement = notifier.beginSettlement()!;
    expect(await notifier.settleWorkout(settlement), isTrue);
    notifier.endSettlement(settlement);
    final link = (await store.load()).single;
    expect((link.cycle, link.phase, link.first), (2, 1, 1));
    final review = SessionReviewGenerator.generate(
        date: date, exercises: settlement.exercises);
    for (final reviewed in [false, true]) {
      final entries = trainingHistory(
          reviews: [if (reviewed) review],
          owner: owner,
          plans: await store.imported(date),
          rows: await db.query('workout_history'));
      final group =
          ProgressBook.build(entries, await store.load()).groups.single;
      final main = group.at(group.keys.single, 2, 1)!;
      expect(main.sets.last.weight, 132.5);
      expect(main.extra, 2);
      expect(main.achieved, 3);
      expect(main.minimum, 1057.5);
    }
  });

  test('paused workout survives restart and adds local energy once', () async {
    const date = '2026-12-04';
    var now = DateTime(2026, 12, 4, 8);
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final service = WorkoutService(
        RoutineRepository(helper), _History(), _Cardio(), _Progression(),
        userIdentity: _Identity(), now: () => now);
    final exercises = [
      Exercise.initial(
          id: 'squat', name: '백 스쿼트', sets: 1, reps: 5, weight: 60),
      Exercise.initial(
          id: 'walk', name: '걷기', sets: 1, reps: 20, weight: 0, isCardio: true),
    ];
    await service.saveCurrentSession(exercises, false, sessionDate: date);
    var notifier = WorkoutNotifier(service, FakeDeloadService(), _Identity(),
        now: () => now);
    await notifier.ready;
    expect(notifier.canRecordSets, isFalse);
    notifier.toggleSet(0, 0, 8);
    notifier.failSet(0, 0, 2);
    notifier.completeSet(0, 0, 5);
    notifier.recordCardioSet(1, 0, 10);
    expect(notifier.state.first.setActualReps, [null]);
    expect(notifier.state.last.setActualReps, [null]);
    await notifier.toggleWorkoutTimer();
    expect(notifier.canRecordSets, isTrue);
    now = now.add(const Duration(minutes: 30));
    notifier.completeSet(0, 0, 5, rpe: 7);
    await notifier.toggleWorkoutTimer();
    notifier.dispose();

    now = now.add(const Duration(minutes: 15));
    notifier = WorkoutNotifier(service, FakeDeloadService(), _Identity(),
        now: () => now);
    addTearDown(notifier.dispose);
    await notifier.ready;
    expect(notifier.timer?.isRunning, isFalse);
    expect(notifier.canRecordSets, isFalse);
    notifier.toggleSet(0, 0, null);
    notifier.recordCardioSet(1, 0, 10);
    expect(notifier.state.first.setActualReps, [5]);
    expect(notifier.state.last.setActualReps, [null]);
    expect(notifier.timer?.elapsedAt(now), const Duration(minutes: 30));
    await notifier.toggleWorkoutTimer();
    final cardioStart = now;
    now = now.add(const Duration(minutes: 20));
    notifier.recordCardioSet(1, 0, 20,
        rpe: 4, interval: WorkoutInterval(cardioStart, now));
    final timing = notifier.beginSettlement()!;
    now = now.add(const Duration(minutes: 10));
    expect(await notifier.settleWorkout(timing), isTrue);
    expect(timing.timing?.elapsedSeconds, 3000);
    notifier.endSettlement(timing);
    await notifier.saveCurrentWorkoutToHistory();

    final repo = LocalWorkoutEnergyRepository(helper);
    final energy = await repo.estimate('atomic-user', date, 75);
    expect(energy.app.strengthKcal, 150); // 30 min at 5 MET (RPE 7).
    expect(energy.app.cardioKcal, 50); // 20 min walking at 3 MET.
    expect(energy.kcal, 200);
    expect(energy.windows, hasLength(2));
    expect(energy.windows.first.end, DateTime(2026, 12, 4, 8, 30).toUtc());
    expect(energy.windows.last.start, DateTime(2026, 12, 4, 8, 45).toUtc());
    expect(energy.windows.last.end, DateTime(2026, 12, 4, 9, 5).toUtc());
    expect(energy.hasUntimedCardio, isFalse);
    expect((await repo.estimate('other', date, 75)).kcal, isNull);
    expect((await db.query('workout_session_commits')).single['session_id'],
        (await db.query('cardio_history')).single['workout_session_id']);
  });

  test('schema 26 keeps older cardio with no invented workout time', () async {
    final folder = await Directory.systemTemp.createTemp('gg_workout_timing_');
    addTearDown(() => folder.delete(recursive: true));
    final path = '${folder.path}/workout.db';
    const date = '2026-12-04';
    final old = await openDatabase(path, version: 26, onCreate: (db, _) async {
      await db.execute('''CREATE TABLE workout_session_commits (
        user_id TEXT, session_id TEXT, date TEXT, PRIMARY KEY (user_id, session_id)
      )''');
      await db.execute('''CREATE TABLE cardio_history (
        id INTEGER PRIMARY KEY, user_id TEXT, cardio_name TEXT,
        duration_minutes REAL, distance_km REAL, rpe REAL, date TEXT,
        source TEXT, external_id TEXT
      )''');
      await db.execute('''CREATE TABLE workout_history (
        id INTEGER PRIMARY KEY, user_id TEXT, reps INTEGER, rpe INTEGER, date TEXT
      )''');
      await db.insert('workout_session_commits', {
        'user_id': 'a',
        'session_id': 'from-v26',
        'date': date,
      });
      for (final source in ['manual', 'health_connect']) {
        await db.insert('cardio_history', {
          'user_id': 'a',
          'cardio_name': '걷기',
          'duration_minutes': 30,
          'date': date,
          'source': source,
        });
      }
    });
    await old.close();
    final helper = await DatabaseHelper.openForTesting(path);
    final db = await helper.database;
    addTearDown(db.close);
    final energy =
        await LocalWorkoutEnergyRepository(helper).estimate('a', date, 75);
    expect(energy.kcal, 75);
    expect(energy.hasUntimedCardio, isTrue);
    expect(energy.windows, isEmpty);
    expect(await helper.isWorkoutSessionCommitted('a', 'from-v26'), isTrue);
  });

  Future<void> activeDeload(Database db) => db.insert('deload_history', {
        'user_id': 'atomic-user',
        'start_date': '2026-12-04',
        'end_date': '2026-12-04',
        'remaining_sessions': 1,
        'fatigue_score': 80,
      }).then((_) {});

  Future<bool> commit(DatabaseHelper helper,
          {String id = 'stable-id', String user = 'atomic-user'}) =>
      helper.commitWorkoutSession(
          userId: user,
          sessionId: id,
          date: '2026-12-04',
          dayPlanJson: '[{"committed":true}]',
          weightHistory: [
            {
              'name': '백 스쿼트',
              'sets': 1,
              'weight': 60,
              'reps': 5,
              'rpe': 7,
              'date': '2026-12-04',
              'is_deload': 1,
              'is_failed': 0
            }
          ],
          cardioRows: [
            {
              'cardio_name': '걷기',
              'duration_minutes': 10,
              'rpe': 4,
              'date': '2026-12-04',
              'source': 'manual'
            }
          ],
          progressions: {'백 스쿼트': 100},
          completeDeload: true);

  for (final target in [
    'cardio_history',
    'progression_history',
    'deload_history',
    'workout_session_commits'
  ]) {
    test(
        'failure at $target rolls back every effect and allows exactly one retry',
        () async {
      final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
      final db = await helper.database;
      addTearDown(db.close);
      await activeDeload(db);
      await db.insert('workout_day_plans', {
        'user_id': 'atomic-user',
        'date': '2026-12-04',
        'exercises_json': '[]'
      });
      final operation = target == 'deload_history' ? 'UPDATE' : 'INSERT';
      await db.execute(
          "CREATE TRIGGER reject_commit BEFORE $operation ON $target BEGIN SELECT RAISE(ABORT, 'injected write failure'); END");
      await expectLater(commit(helper), throwsA(isA<DatabaseException>()));
      for (final table in [
        'workout_history',
        'cardio_history',
        'progression_history',
        'workout_session_commits'
      ]) {
        expect(await db.query(table), isEmpty, reason: table);
      }
      expect(
          (await db.query('workout_day_plans')).single['exercises_json'], '[]');
      expect(
          (await db.query('deload_history')).single['remaining_sessions'], 1);
      await db.execute('DROP TRIGGER reject_commit');
      expect(await commit(helper), isTrue);
      final completedAt = (await db.query('deload_history')).single['end_date'];
      expect(await commit(helper), isFalse);
      for (final table in [
        'workout_history',
        'cardio_history',
        'progression_history',
        'workout_session_commits'
      ]) {
        expect(await db.query(table), hasLength(1), reason: table);
      }
      expect(
          (await db.query('deload_history')).single['remaining_sessions'], 0);
      expect(
          (await db.query('deload_history')).single['end_date'], completedAt);
      expect(
          await helper.hasCommittedWorkoutOnDate('another-user', '2026-12-04'),
          isFalse);
    });
  }

  test(
      'cleanup failure and process restore preserve id and never recommit a deload',
      () async {
    final folder = await Directory.systemTemp.createTemp('workout_commit_');
    final path = '${folder.path}/workout.db';
    var helper = await DatabaseHelper.openForTesting(path);
    var db = await helper.database;
    await activeDeload(db);
    final today = DateTime.now().toIso8601String().split('T').first;
    final exercises = [
      Exercise.initial(
              id: 'beginner_test', name: '백 스쿼트', sets: 1, reps: 5, weight: 60)
          .copyWith(setStatus: [true], setRpe: [7]),
      Exercise.initial(
              id: 'walk',
              name: '걷기',
              sets: 1,
              reps: 10,
              weight: 0,
              isCardio: true)
          .copyWith(setStatus: [true], setRpe: [4]),
    ];
    const rec = DeloadRecommendation(
        shouldDeload: true,
        totalScore: 80,
        signals: [],
        reductionRatio: 0.6,
        cycleSessions: 1,
        summary: 'test');
    final deload = FakeDeloadService()
      ..activeRecommendation = rec
      ..simulatedRemainingSessions = 1;
    final failing = _CleanupFailure(RoutineRepository(helper));
    await failing.updateLastDate(today);
    await failing.saveCurrentSession(exercises, false,
        beforeDeload: exercises, sessionId: 'restart-id');
    var notifier = WorkoutNotifier(failing, deload, _Identity());
    await notifier.ready;
    await notifier.saveCurrentWorkoutToHistory();
    expect(notifier.isFinished, isTrue);
    expect(notifier.state, isEmpty);
    expect((await failing.loadCurrentSession())!.sessionId, 'restart-id');
    expect(await db.query('workout_history'), hasLength(1));
    expect(await db.query('cardio_history'), hasLength(1));
    final endedAt = (await db.query('deload_history')).single['end_date'];
    // Same-process retry is safe even though cleanup continues failing.
    await notifier.saveCurrentWorkoutToHistory();
    expect(await db.query('workout_history'), hasLength(1));
    notifier.dispose();
    await db.close();
    helper = await DatabaseHelper.openForTesting(path);
    db = await helper.database;
    final restored = WorkoutService(
        RoutineRepository(helper), _History(), _Cardio(), _Progression());
    notifier = WorkoutNotifier(restored, FakeDeloadService(), _Identity());
    await notifier.ready;
    expect(notifier.isFinished, isTrue);
    expect(notifier.state, isEmpty);
    await notifier.saveCurrentWorkoutToHistory();
    expect(await db.query('workout_history'), hasLength(1));
    expect(await db.query('cardio_history'), hasLength(1));
    expect((await db.query('deload_history')).single['end_date'], endedAt);
    notifier.dispose();
    // Cleaned prefs plus a committed marker also survive a second restart.
    final again = WorkoutNotifier(restored, FakeDeloadService(), _Identity());
    await again.ready;
    expect(again.isFinished, isTrue);
    expect(again.state, isEmpty);
    again.dispose();
    await db.close();
    await folder.delete(recursive: true);
  });
}
