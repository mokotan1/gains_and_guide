import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/user_identity.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/domain/repositories/cardio_history_repository.dart';
import 'package:gains_and_guide/core/domain/repositories/progression_repository.dart';
import 'package:gains_and_guide/core/domain/repositories/workout_history_repository.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/routine/application/workout_service.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../mocks/fake_deload_service.dart';
import '../mocks/fake_workout_service.dart';

class _Identity implements UserIdentity {
  @override
  String userId;
  _Identity(this.userId);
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

class _SlowProgramService extends FakeWorkoutService {
  final programWrite = Completer<void>();
  @override
  Future<void> saveWeeklyProgram(Map<int, List<Exercise>> wr) async {
    await programWrite.future;
    await super.saveWeeklyProgram(wr);
  }
}

Exercise _lift(String id, {bool bodyweight = false}) => Exercise.initial(
    id: id, name: id, sets: 2, reps: 8, weight: 20, isBodyweight: bodyweight);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  WorkoutService serviceFor(_Identity owner) => WorkoutService(
      RoutineRepository(DatabaseHelper.instance),
      _History(),
      _Cardio(),
      _Progression(),
      userIdentity: owner);

  test('session, completion, date and flex prompt stay with their account',
      () async {
    final identity = _Identity('A');
    final a = serviceFor(identity);
    await a.saveCurrentSession([_lift('A exercise')], false,
        sessionId: 'session-A', sessionDate: '2026-12-07');
    await a.updateLastDate('2026-12-07');
    await a.setRoutineFlexPromptDate('2026-12-07');
    identity.userId = 'B'; // A's already constructed service must remain A's.
    final b = serviceFor(identity);
    expect(await b.loadCurrentSession(), isNull);
    expect(await b.getLastDate(), isNull);
    expect(await b.getRoutineFlexPromptDate(), isNull);
    expect(await b.getIsFinished(), isFalse);
    await b.saveCurrentSession([_lift('B exercise')], true,
        sessionId: 'session-B', sessionDate: '2026-12-09');
    final restoredA = serviceFor(_Identity('A'));
    expect((await restoredA.loadCurrentSession())!.exercises.single.id,
        'A exercise');
    expect((await restoredA.loadCurrentSession())!.sessionDate, '2026-12-07');
    expect(await restoredA.getIsFinished(), isFalse);
    expect(await restoredA.getLastDate(), '2026-12-07');
    expect(await restoredA.getRoutineFlexPromptDate(), '2026-12-07');
    await b.clearSession();
    expect(await restoredA.loadCurrentSession(), isNotNull);
  });

  test('global unowned legacy cache is retained but never attributed to a user',
      () async {
    SharedPreferences.setMockInitialValues({
      'current_workout_session': jsonEncode([_lift('unknown').toJson()]),
      'is_workout_finished': true,
      'last_session_date': '2026-12-07',
      'routine_flex_prompt_date': '2026-12-07',
    });
    final service = serviceFor(_Identity('B'));
    expect(await service.loadCurrentSession(), isNull);
    expect(await service.getIsFinished(), isFalse);
    expect(await service.getLastDate(), isNull);
    expect(await service.getRoutineFlexPromptDate(), isNull);
    expect(
        (await SharedPreferences.getInstance())
            .getString('current_workout_session'),
        isNotNull);
  });

  test(
      'finished and untouched sessions follow the new day without process restart',
      () async {
    var now = DateTime(2026, 12, 7, 20);
    final service = FakeWorkoutService()
      ..weeklyProgram = {
        DateTime.monday: [_lift('Monday')],
        DateTime.wednesday: [_lift('Wednesday')],
      };
    final notifier = WorkoutNotifier(
        service, FakeDeloadService(), _Identity('A'),
        now: () => now);
    addTearDown(notifier.dispose);
    await notifier.ready;
    await notifier.toggleWorkoutTimer();
    notifier.toggleSet(0, 0, 7);
    await notifier.saveCurrentWorkoutToHistory();
    expect(notifier.isFinished, isTrue);
    now = DateTime(2026, 12, 9, 12);
    await notifier.refreshForCurrentDate();
    expect(notifier.isFinished, isFalse);
    expect(notifier.sessionDate, '2026-12-09');
    expect(notifier.state.single.id, 'Wednesday');
    expect(notifier.state.single.setStatus, [false, false]);
    now = DateTime(2026, 12, 14);
    await notifier.refreshForCurrentDate();
    expect(notifier.sessionDate, '2026-12-14');
    expect(notifier.state.single.id, 'Monday');
  });

  test(
      'recorded prior-day session survives resume, restart and commits original date',
      () async {
    var now = DateTime(2026, 12, 7, 23, 59);
    final service = FakeWorkoutService()
      ..weeklyProgram = {
        DateTime.monday: [_lift('Monday')],
        DateTime.wednesday: [_lift('Wednesday')],
      };
    var notifier = WorkoutNotifier(service, FakeDeloadService(), _Identity('A'),
        now: () => now);
    await notifier.ready;
    await notifier.toggleWorkoutTimer();
    notifier.toggleSet(0, 0, null);
    await Future<void>.delayed(Duration.zero);
    now = DateTime(2026, 12, 9);
    await notifier.refreshForCurrentDate();
    expect(notifier.sessionDate, '2026-12-07');
    expect(notifier.state.single.id, 'Monday');
    notifier.dispose();
    notifier = WorkoutNotifier(service, FakeDeloadService(), _Identity('A'),
        now: () => now);
    addTearDown(notifier.dispose);
    await notifier.ready;
    expect(notifier.sessionDate, '2026-12-07');
    final locked = notifier.beginSettlement()!;
    expect(locked.date, '2026-12-07');
    expect(await notifier.settleWorkout(locked), isTrue);
    notifier.endSettlement(locked);
    expect(service.savedHistoryData.single['date'], '2026-12-07');
    expect(service.committedDates, {'A/2026-12-07'});
    expect(service.dayPlans.containsKey('A/2026-12-07'), isTrue);
    expect(service.dayPlans.containsKey('A/2026-12-09'), isFalse);
    await notifier.refreshForCurrentDate();
    expect(notifier.state.single.id, 'Wednesday');
  });

  test('settlement freezes values and blocks all cross-screen mutations',
      () async {
    final service = FakeWorkoutService()
      ..weeklyProgram = {
        DateTime.monday: [_lift('original')]
      };
    final notifier = WorkoutNotifier(
        service, FakeDeloadService(), _Identity('A'),
        now: () => DateTime(2026, 12, 7));
    addTearDown(notifier.dispose);
    await notifier.ready;
    await notifier.toggleWorkoutTimer();
    notifier.toggleSet(0, 0, 10);
    final settlement = notifier.beginSettlement()!;
    expect(notifier.isSettling, isTrue);
    expect(notifier.beginSettlement(), isNull);
    expect(() => settlement.exercises.single.setReps[0] = 99,
        throwsUnsupportedError);
    await notifier.applyWeeklyProgram({
      DateTime.monday: [_lift('replacement')]
    });
    notifier.updateSetWeight(0, 0, 99);
    notifier.updateSetReps(0, 0, 99);
    notifier.failSet(0, 0, 1);
    notifier.toggleSet(0, 0, null);
    notifier.addExercise(_lift('extra'));
    notifier.removeExercise('original');
    notifier.addSetToExercise(0);
    await notifier.updateRoutineByDay();
    expect(notifier.state.single.id, 'original');
    expect(notifier.state.single.setWeights, [20, 20]);
    expect(notifier.state.single.setReps, [8, 8]);
    expect(await notifier.settleWorkout(settlement), isTrue);
    notifier.endSettlement(settlement);
    expect(service.savedHistoryData.single['name'], 'original');
    expect(service.savedHistoryData.single['weight'], 20);
    expect(service.savedHistoryData.single['rpe'], 10);
    expect(service.savedHistoryData.single['is_failed'], 0);
    expect(notifier.isFinished, isTrue);
    expect(notifier.isSettling, isFalse);
  });

  test('program transition in flight cannot be captured as a settlement',
      () async {
    final service = _SlowProgramService()
      ..weeklyProgram = {
        DateTime.monday: [_lift('original')]
      };
    final notifier = WorkoutNotifier(
        service, FakeDeloadService(), _Identity('A'),
        now: () => DateTime(2026, 12, 7));
    addTearDown(notifier.dispose);
    await notifier.ready;
    await notifier.toggleWorkoutTimer();
    notifier.toggleSet(0, 0, 6);
    final change = notifier.applyWeeklyProgram({
      DateTime.monday: [_lift('replacement')]
    });
    await Future<void>.delayed(Duration.zero);
    expect(notifier.beginSettlement(), isNull);
    service.programWrite.complete();
    await change;
    expect(notifier.state.single.id, 'replacement');
  });

  test('zero actual cardio time never falls back to planned minutes', () async {
    final service = FakeWorkoutService()
      ..weeklyProgram = {
        DateTime.monday: [
          Exercise.initial(
              id: 'walk',
              name: '걷기',
              sets: 1,
              reps: 20,
              weight: 0,
              isCardio: true)
        ],
      };
    final notifier = WorkoutNotifier(
        service, FakeDeloadService(), _Identity('A'),
        now: () => DateTime(2026, 12, 7));
    addTearDown(notifier.dispose);
    await notifier.ready;
    notifier.updateSetReps(0, 0, 0);
    await notifier.toggleWorkoutTimer();
    notifier.toggleSet(0, 0, null);
    await expectLater(notifier.saveCurrentWorkoutToHistory(), throwsStateError);
    expect(service.savedCardioRows, isEmpty);
    expect(service.committedDates, isEmpty);
    expect(notifier.isFinished, isFalse);
    expect(notifier.isSettling, isFalse);
  });

  test('failed intensity stays unknown and bodyweight provenance is committed',
      () async {
    final service = FakeWorkoutService()
      ..weeklyProgram = {
        DateTime.monday: [_lift('bodyweight', bodyweight: true)]
      };
    final notifier = WorkoutNotifier(
        service, FakeDeloadService(), _Identity('A'),
        now: () => DateTime(2026, 12, 7));
    addTearDown(notifier.dispose);
    await notifier.ready;
    await notifier.toggleWorkoutTimer();
    notifier.failSet(0, 0, 3);
    notifier.failSet(0, 1, 4, rpe: 9);
    expect(notifier.state.single.setReps, [8, 8]);
    expect(notifier.state.single.setActualReps, [3, 4]);
    await notifier.saveCurrentWorkoutToHistory();
    expect(service.savedHistoryData.map((e) => e['rpe']), [null, 9]);
    expect(
        service.savedHistoryData.every((e) => e['is_bodyweight'] == 1), isTrue);
    expect(service.savedHistoryData.every((e) => e['is_failed'] == 1), isTrue);
  });

  test(
      'review archive is keyed by both owner and date and latest is chronological',
      () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    await helper.saveSessionReview('A', '2026-12-09', 'Wednesday');
    await helper.saveSessionReview('A', '2026-12-07', 'Monday');
    await helper.saveSessionReview('B', '2026-12-07', 'B Monday');
    expect(await helper.getSessionReview('A', '2026-12-07'), 'Monday');
    expect(await helper.getSessionReview('B', '2026-12-07'), 'B Monday');
    expect(await helper.getSessionReview('B', '2026-12-09'), isNull);
    expect(await helper.getLatestSessionReview('A'), 'Wednesday');
    await helper.saveSessionReview('A', '2026-12-07', 'Monday corrected');
    expect(
        await helper.getSessionReview('A', '2026-12-07'), 'Monday corrected');
    expect(await db.query('workout_session_reviews'), hasLength(3));
    expect(
        (await db.rawQuery('PRAGMA table_info(workout_history)'))
            .map((e) => e['name']),
        contains('is_bodyweight'));
  });

  test('v20 migration preserves unknown historical bodyweight provenance',
      () async {
    final folder =
        await Directory.systemTemp.createTemp('workout_v21_migration_');
    final path = '${folder.path}/workouts.db';
    final old = await openDatabase(path, version: 20, onCreate: (db, _) async {
      await db.execute('''CREATE TABLE workout_history (
        id INTEGER PRIMARY KEY, name TEXT, sets INTEGER, reps INTEGER,
        weight REAL, rpe INTEGER, date TEXT, is_deload INTEGER DEFAULT 0,
        is_failed INTEGER
      )''');
      await db.insert('workout_history', {
        'name': 'legacy pullup',
        'weight': 73.4,
        'date': '2026-12-04',
      });
    });
    await old.close();
    final helper = await DatabaseHelper.openForTesting(path);
    final db = await helper.database;
    final historical = (await db.query('workout_history')).single;
    expect(historical['weight'], 73.4);
    expect(historical['is_bodyweight'], isNull);
    await helper.saveSessionReview('A', '2026-12-07', '{}');
    expect(await helper.getSessionReview('A', '2026-12-07'), '{}');
    expect(await db.getVersion(), 31);
    await db.close();
    await deleteDatabase(path);
    await folder.delete();
  });
}
