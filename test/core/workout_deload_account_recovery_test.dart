import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/user_identity.dart';
import 'package:gains_and_guide/core/data/cardio_history_repository_impl.dart';
import 'package:gains_and_guide/core/data/deload_repository_impl.dart';
import 'package:gains_and_guide/core/data/progression_repository_impl.dart';
import 'package:gains_and_guide/core/data/workout_history_repository_impl.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/domain/models/deload_recommendation.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/deload/application/deload_service.dart';
import 'package:gains_and_guide/features/weekly_report/data/cardio_comparison_repository.dart';
import 'package:gains_and_guide/features/routine/application/workout_service.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../mocks/fake_deload_service.dart';
import '../mocks/fake_workout_service.dart';

class _Identity implements UserIdentity {
  @override
  final String userId;
  _Identity(this.userId);
}

const _fatigue = DeloadRecommendation(
    shouldDeload: true,
    totalScore: 80,
    signals: [],
    reductionRatio: .6,
    cycleSessions: 1,
    summary: 'test');

class _ChosenDeload extends DeloadService {
  _ChosenDeload(DatabaseHelper helper, _Identity identity)
      : super(WorkoutHistoryRepositoryImpl(helper),
            DeloadRepositoryImpl(helper, userIdentity: identity));
  @override
  Future<DeloadRecommendation> evaluateDeloadNeed(
          List<Exercise> exercises) async =>
      _fatigue;
}

WorkoutService _service(DatabaseHelper helper, _Identity identity) =>
    WorkoutService(
        RoutineRepository(helper),
        WorkoutHistoryRepositoryImpl(helper),
        CardioHistoryRepositoryImpl(helper, userIdentity: identity),
        ProgressionRepositoryImpl(helper),
        userIdentity: identity);

Exercise _exercise() => Exercise.initial(
    id: 'beginner_test', name: '백 스쿼트', sets: 2, reps: 8, weight: 100);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('모니터는 계정별 실제 세트와 최근 7일 유산소만 사용한다', () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final b = _Identity('B');
    final history = WorkoutHistoryRepositoryImpl(helper, userIdentity: b);
    final deload = DeloadService(
        history, DeloadRepositoryImpl(helper, userIdentity: b),
        cardioRepo: CardioHistoryRepositoryImpl(helper, userIdentity: b),
        now: () => DateTime(2026, 12, 16));
    for (final owner in ['A', null]) {
      await db.insert('workout_history', {
        'user_id': owner,
        'name': _exercise().name,
        'date': '2026-12-16',
        'rpe': 10,
        'is_failed': 1,
        'weight': 110,
        'reps': 1,
      });
    }
    expect((await deload.evaluateDeloadNeed([_exercise()])).hasTrainingData,
        false);
    await history.saveWorkoutHistory([
      {
        'name': _exercise().name,
        'date': '2026-12-15',
        'weight': 50,
        'reps': 5,
        'rpe': 6,
        'is_failed': 0,
      }
    ]);
    expect((await history.getRecentSessions(1)).single['user_id'], 'B');
    expect(
        (await history.getRecentSessionsByExercise(_exercise().name, 1,
                excludeDeload: true))
            .single['user_id'],
        'B');
    for (final (owner, day, rpe) in [
      ('A', 16, 10),
      ('B', 9, 10),
      ('B', 10, 6),
      ('B', 16, null),
      ('B', 17, 9),
    ]) {
      await db.insert('cardio_history', {
        'user_id': owner,
        'cardio_name': '걷기',
        'source': 'manual',
        'duration_minutes': 20,
        'rpe': rpe,
        'date': '2026-12-${day.toString().padLeft(2, "0")}',
      });
    }
    final walk = Exercise.initial(
        id: 'walk', name: '걷기', sets: 1, reps: 20, weight: 0, isCardio: true);
    final mixed = await deload.evaluateDeloadNeed([_exercise(), walk]);
    expect(mixed.totalScore, 0);
    expect(mixed.hasTrainingData, true);
    final cardio = await deload.evaluateDeloadNeed([walk]);
    expect(cardio.hasTrainingData, false);
    expect(cardio.shouldDeload, false);
    expect(cardio.cardioOnly, true);
    expect(cardio.cardio!.minutes, 40);
    expect(cardio.cardio!.load, 120);
    expect(cardio.cardio!.rated, 1);
    expect(cardio.cardio!.intervals, 2);

    final service = _service(helper, b);
    for (var i = 0; i < 2; i++) {
      final notifier = WorkoutNotifier(service, deload, b,
          now: () => DateTime(2026, 12, 16));
      await notifier.ready;
      expect(notifier.state, isEmpty);
      expect(notifier.deloadRecommendation!.cardio!.load, 120);
      notifier.dispose();
    }
  });

  test('전체 피로도는 루틴 밖의 세트와 보완한 유산소 강도를 계정별로 한 번만 반영한다', () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final owner = _Identity('B');
    final history = WorkoutHistoryRepositoryImpl(helper, userIdentity: owner);
    final cardio = CardioHistoryRepositoryImpl(helper, userIdentity: owner);
    final details = CardioComparisonRepository(helper, 'B');
    final service = DeloadService(
        history, DeloadRepositoryImpl(helper, userIdentity: owner),
        now: () => DateTime(2026, 12, 17),
        readCardio: (end) async => details.attachDetails(
            await cardio.getHistoryForDateRange('2026-12-01', end)));
    for (final (day, name, kg) in [
      (3, '로우', 80),
      (8, '로우', 60),
      (15, '로우', 50),
      (16, _exercise().name, 40)
    ]) {
      await db.insert('workout_history', {
        'user_id': 'B',
        'date': '2026-12-${day.toString().padLeft(2, "0")}',
        'name': name,
        'weight': kg,
        'reps': 5,
        'rpe': 6,
        'is_failed': 0
      });
    }
    for (final (day, minutes, rpe, extra, external) in [
      (10, 20.0, 8, null, null),
      (14, 40.0, 5, 10.0, null),
      (15, 40.0, 6, null, null),
      (14, 17.0, null, 5.0, 'abc'),
      (15, 15.9, null, null, 'def'),
      (16, 45.0, null, 8.7, null),
    ]) {
      final id = await db.insert('cardio_history', {
        'user_id': 'B',
        'date': '2026-12-$day',
        'cardio_name': '걷기',
        'duration_minutes': minutes,
        'rpe': rpe,
        'external_id': external,
        'source': external == null ? 'manual' : 'health'
      });
      if (extra != null) {
        final record = (await details.attachDetails(await db
                .query('cardio_history', where: 'id=?', whereArgs: [id])))
            .single;
        await details.save(record, rpe: extra);
      }
    }
    final scoped = await service.evaluateDeloadNeed([_exercise()]);
    final overall = await service.overallStrength();
    expect(scoped.totalScore, 0);
    expect(overall.totalScore, 31.2);
    expect(overall.strength!.exercises, 2);
    expect(overall.strength!.dailySets.reduce((a, b) => a + b), 3);
    final load = scoped.cardio!;
    expect(load.days.length, 7);
    expect(load.minutes, closeTo(157.9, .001));
    expect(load.rated, 4);
    expect(load.intervals, 5);
    expect(load.load, closeTo(916.5, .001));
    expect(load.days[4].unratedMinutes, 15.9);
    expect(load.days[5].load, closeTo(391.5, .001));
  });

  test('실제 정산 점수는 종료 직후와 재시작 뒤에 동일하다', () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final owner = _Identity('A');
    final service = _service(helper, owner);
    final deload = DeloadService(
        WorkoutHistoryRepositoryImpl(helper, userIdentity: owner),
        DeloadRepositoryImpl(helper, userIdentity: owner));
    final first = WorkoutNotifier(service, deload, owner);
    await first.ready;
    await first.applyWeeklyProgram({
      DateTime.now().weekday: [_exercise()]
    });
    await first.toggleWorkoutTimer();
    first.toggleSet(0, 0, 9);
    await first.saveCurrentWorkoutToHistory();
    final score = first.deloadRecommendation!.totalScore;
    expect(score, greaterThan(0));
    first.dispose();
    final second = WorkoutNotifier(service, deload, owner);
    addTearDown(second.dispose);
    await second.ready;
    expect(second.isFinished, true);
    expect(second.state, isEmpty);
    expect(second.deloadRecommendation!.totalScore, score);
  });

  test(
      'two accounts retain independent chosen deloads through restart and settlement',
      () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final a = _Identity('A');
    final b = _Identity('B');
    final serviceA = _service(helper, a);
    var first = WorkoutNotifier(serviceA, _ChosenDeload(helper, a), a,
        now: () => DateTime(2026, 12, 7));
    await first.ready;
    await first.applyWeeklyProgram({
      DateTime.monday: [_exercise()]
    });
    await first.startSessionDeload();
    await first.toggleWorkoutTimer();
    first.toggleSet(0, 0, 6);
    await Future<void>.delayed(Duration.zero);
    final repoA = DeloadRepositoryImpl(helper, userIdentity: a);
    final repoB = DeloadRepositoryImpl(helper, userIdentity: b);
    expect(await repoA.isCurrentlyInDeload(), isTrue);
    expect(await repoB.isCurrentlyInDeload(), isFalse);
    final second = WorkoutNotifier(
        _service(helper, b), _ChosenDeload(helper, b), b,
        now: () => DateTime(2026, 12, 7));
    await second.ready;
    expect(await repoA.isCurrentlyInDeload(), isTrue);
    await second.startSessionDeload();
    expect(await repoB.isCurrentlyInDeload(), isTrue);
    second.dispose();
    first.dispose();
    first = WorkoutNotifier(serviceA, _ChosenDeload(helper, a), a,
        now: () => DateTime(2026, 12, 7));
    addTearDown(first.dispose);
    await first.ready;
    expect(first.isDeloadActive, isTrue);
    expect(first.state.single.setWeights, [60, 60]);
    expect(first.state.single.setStatus, [true, false]);
    await first.saveCurrentWorkoutToHistory();
    expect((await db.query('workout_history')).single['is_deload'], 1);
    expect(await repoA.isCurrentlyInDeload(), isFalse);
    expect(await repoA.getLastDeloadEndDate(), isNotNull);
    expect(await repoB.isCurrentlyInDeload(), isTrue);
    expect(await repoB.getLastDeloadEndDate(), isNull);
    await repoB.endActiveDeload();
    expect(await repoB.isCurrentlyInDeload(), isFalse);
    expect(await repoA.getLastDeloadEndDate(), isNotNull);
  });

  test(
      'unowned legacy deload markers are never read or ended by a signed-in account',
      () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    await helper.saveDeloadRecord(
        startDate: '2026-12-04',
        endDate: '2026-12-04',
        reason: 'owner unknown',
        fatigueScore: 80,
        remainingSessions: 3);
    final repo = DeloadRepositoryImpl(helper, userIdentity: _Identity('A'));
    expect(await repo.isCurrentlyInDeload(), isFalse);
    expect(await repo.getActiveDeloadRecord(), isNull);
    await repo.endActiveDeload();
    await repo.decrementDeloadSession();
    final legacy = (await db.query('deload_history')).single;
    expect(legacy['user_id'], isNull);
    expect(legacy['remaining_sessions'], 3);
  });

  test('missing active marker never expands or discards recorded deload sets',
      () async {
    final service = FakeWorkoutService()
      ..weeklyProgram = {
        DateTime.monday: [_exercise()]
      };
    final deload = FakeDeloadService()..nextEvaluationResult = _fatigue;
    var first = WorkoutNotifier(service, deload, _Identity('A'),
        now: () => DateTime(2026, 12, 7));
    await first.ready;
    await first.startSessionDeload();
    await first.toggleWorkoutTimer();
    first.toggleSet(0, 0, null);
    await Future<void>.delayed(Duration.zero);
    await deload.endActiveDeload();
    first.dispose();
    first = WorkoutNotifier(service, deload, _Identity('A'),
        now: () => DateTime(2026, 12, 7));
    addTearDown(first.dispose);
    await first.ready;
    expect(first.isDeloadActive, isTrue);
    expect(first.state.single.setStatus, [true, false]);
    expect(first.state.single.setWeights, [60, 60]);
    await first.saveCurrentWorkoutToHistory();
    expect(service.savedHistoryData.single['weight'], 60);
    expect(service.savedHistoryData.single['is_deload'], 1);
  });

  test(
      'missing marker settlement creates one completed owner record and enforces cooldown',
      () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final identity = _Identity('A');
    final now = DateTime.now();
    final history = WorkoutHistoryRepositoryImpl(helper);
    await history.saveWorkoutHistory([
      for (var day = 1; day <= 3; day++)
        {
          'name': '백 스쿼트',
          'sets': 1,
          'reps': 3,
          'weight': 100,
          'rpe': 10,
          'is_failed': 1,
          'is_deload': 0,
          'date': now
              .subtract(Duration(days: day))
              .toIso8601String()
              .split('T')
              .first
        }
    ]);
    final service = _service(helper, identity);
    var notifier = WorkoutNotifier(
        service, _ChosenDeload(helper, identity), identity,
        now: () => now);
    await notifier.ready;
    await notifier.applyWeeklyProgram({
      now.weekday: [_exercise()]
    });
    await notifier.startSessionDeload();
    await notifier.toggleWorkoutTimer();
    notifier.toggleSet(0, 0, 6);
    await Future<void>.delayed(Duration.zero);
    final repo = DeloadRepositoryImpl(helper, userIdentity: identity);
    await repo.endActiveDeload();
    final actualDeload = DeloadService(history, repo);
    // This history would immediately propose another deload without completion.
    expect((await actualDeload.evaluateDeloadNeed([_exercise()])).shouldDeload,
        isTrue);
    notifier.dispose();
    notifier = WorkoutNotifier(service, actualDeload, identity, now: () => now);
    addTearDown(notifier.dispose);
    await notifier.ready;
    expect(notifier.isDeloadActive, isTrue);
    final settlement = notifier.beginSettlement()!;
    expect(await notifier.settleWorkout(settlement), isTrue);
    notifier.endSettlement(settlement);
    final completed = await helper.getLastCompletedDeloadRecord(userId: 'A');
    expect(completed, isNotNull);
    expect(completed!['reason'], contains('피로도 미상'));
    expect(await repo.getLastDeloadEndDate(), isNotNull);
    expect(await helper.getLastCompletedDeloadRecord(userId: 'B'), isNull);
    expect((await actualDeload.evaluateDeloadNeed([_exercise()])).shouldDeload,
        isFalse);
    expect(
        await helper.commitWorkoutSession(
            userId: 'A',
            sessionId: settlement.sessionId,
            date: settlement.date,
            dayPlanJson: '[]',
            weightHistory: [],
            cardioRows: [],
            progressions: {},
            completeDeload: true),
        isFalse);
    expect(
        await db
            .query('deload_history', where: 'user_id = ?', whereArgs: ['A']),
        hasLength(1));
  });

  for (final committed in [false, true]) {
    test(
        'v20 owner day-plan recovery after B opens first, committed=$committed',
        () async {
      final folder =
          await Directory.systemTemp.createTemp('workout_owner_upgrade_');
      final path = '${folder.path}/old.db';
      final exercises = [
        _exercise().copyWith(setStatus: [true, false], setRpe: [7, null])
      ];
      final oldJson = jsonEncode(
          exercises.map((e) => e.toJson()..remove('setActualReps')).toList());
      final old =
          await openDatabase(path, version: 20, onCreate: (db, _) async {
        await db.execute('''CREATE TABLE workout_history (
          id INTEGER PRIMARY KEY, name TEXT, sets INTEGER, reps INTEGER,
          weight REAL, rpe INTEGER, date TEXT, is_deload INTEGER DEFAULT 0,
          is_failed INTEGER)''');
        await db.execute('''CREATE TABLE workout_day_plans (
          user_id TEXT,date TEXT,exercises_json TEXT,PRIMARY KEY(user_id,date))''');
        await db.execute('''CREATE TABLE workout_session_commits (
          user_id TEXT,session_id TEXT,date TEXT,PRIMARY KEY(user_id,session_id))''');
        await db.execute('''CREATE TABLE weekly_schedule (
          _id INTEGER PRIMARY KEY,routine_id INTEGER,weekday INTEGER)''');
        await db.insert('workout_day_plans',
            {'user_id': 'A', 'date': '2026-12-07', 'exercises_json': oldJson});
        if (committed) {
          await db.insert('workout_session_commits', {
            'user_id': 'A',
            'session_id': 'already-saved',
            'date': '2026-12-07'
          });
        }
      });
      await old.close();
      SharedPreferences.setMockInitialValues({
        'current_workout_session': jsonEncode({
          'sessionId': 'ambiguous-global-id',
          'exercises': exercises.map((e) => e.toJson()).toList()
        }),
        'last_session_date': '2026-12-07',
        'is_workout_finished': false,
      });
      final helper = await DatabaseHelper.openForTesting(path);
      final db = await helper.database;
      final b = WorkoutNotifier(
          _service(helper, _Identity('B')), FakeDeloadService(), _Identity('B'),
          now: () => DateTime(2026, 12, 7));
      await b.ready;
      expect(b.state, isEmpty);
      expect(
          (await RoutineRepository(helper).loadDayPlan('A', '2026-12-07'))!
              .single
              .setStatus,
          [true, false]);
      final serviceA = _service(helper, _Identity('A'));
      final a = WorkoutNotifier(serviceA, FakeDeloadService(), _Identity('A'),
          now: () => DateTime(2026, 12, 7));
      await a.ready;
      if (committed) {
        expect(a.isFinished, isTrue);
        expect(a.state, isEmpty);
        expect(await db.query('workout_session_commits'), hasLength(1));
      } else {
        expect(a.isFinished, isFalse);
        expect(a.state.single.setStatus, [true, false]);
        expect(a.state.single.setWeights, [100, 100]);
        final owned = (await serviceA.loadCurrentSession())!;
        expect(owned.sessionId, isNot('ambiguous-global-id'));
        expect(owned.sessionDate, '2026-12-07');
        await a.saveCurrentWorkoutToHistory();
        expect((await db.query('workout_history')).single['weight'], 100);
        expect(
            (await db.query('workout_session_commits')).single['user_id'], 'A');
      }
      a.dispose();
      b.dispose();
      await db.close();
      await deleteDatabase(path);
      await folder.delete();
    });
  }
}
