import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/user_identity.dart';
import 'package:gains_and_guide/core/domain/health/workout_timing.dart';
import 'package:gains_and_guide/core/domain/models/deload_recommendation.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';

import '../mocks/fake_deload_service.dart';
import '../mocks/fake_workout_service.dart';

class _Identity implements UserIdentity {
  @override
  String get userId => 'A';
}

Exercise _ordinary() =>
    Exercise.initial(id: 's1_a', name: '백 스쿼트', sets: 2, reps: 5, weight: 60);

Exercise _imported([String id = 'one']) => Exercise.initial(
        id: 'calendar_import_$id', name: '백 스쿼트', sets: 2, reps: 5, weight: 0)
    .copyWith(setWeights: [0, 35], setReps: [5, 8]);

class _HeldImport extends FakeWorkoutService {
  final entered = Completer<void>();
  final release = Completer<void>();
  @override
  Future<int> importDayPlans(String userId, Map<String, List<Exercise>> plans,
      {required Map<String, String?> expectedPlans}) async {
    entered.complete();
    await release.future;
    return super.importDayPlans(userId, plans, expectedPlans: expectedPlans);
  }
}

class _HeldDeload extends FakeDeloadService {
  final entered = Completer<void>();
  final release = Completer<void>();
  @override
  Future<void> recordDeload(DeloadRecommendation recommendation) async {
    entered.complete();
    await release.future;
    await super.recordDeload(recommendation);
  }
}

class _HeldWrite extends FakeWorkoutService {
  Completer<void>? writeGate;
  Completer<void>? writeEntered;
  @override
  Future<void> saveCurrentSession(List<Exercise> state, bool fin,
      {List<Exercise>? beforeDeload,
      bool declinedDeload = false,
      String? sessionId,
      String? sessionDate,
      WorkoutTimer? timer}) async {
    writeEntered?.complete();
    writeEntered = null;
    await writeGate?.future;
    await super.saveCurrentSession(state, fin,
        beforeDeload: beforeDeload,
        declinedDeload: declinedDeload,
        sessionId: sessionId,
        sessionDate: sessionDate,
        timer: timer);
  }
}

class _FailingPrefs extends FakeWorkoutService {
  bool fail = false;
  @override
  Future<void> saveCurrentSession(List<Exercise> state, bool fin,
      {List<Exercise>? beforeDeload,
      bool declinedDeload = false,
      String? sessionId,
      String? sessionDate,
      WorkoutTimer? timer}) async {
    if (fail) throw StateError('prefs write failed');
    await super.saveCurrentSession(state, fin,
        beforeDeload: beforeDeload,
        declinedDeload: declinedDeload,
        sessionId: sessionId,
        sessionDate: sessionDate,
        timer: timer);
  }
}

void main() {
  WorkoutNotifier create(FakeWorkoutService service,
          {FakeDeloadService? deload, DateTime Function()? now}) =>
      WorkoutNotifier(service, deload ?? FakeDeloadService(), _Identity(),
          now: now ?? () => DateTime(2026, 12, 7));

  test('restart preserves imported per-set prescription and zero weight',
      () async {
    final service = FakeWorkoutService()
      ..weeklyProgram = {
        DateTime.monday: [_ordinary()]
      }
      ..latestWeights = {'백 스쿼트': 200}
      ..history = [
        {'name': '플랫 벤치 프레스', 'date': '2026-12-05'}
      ]
      ..dayPlans['A/2026-12-07'] = [_imported()];
    var notifier = create(service);
    await notifier.ready;
    expect(notifier.state.single.id, 'calendar_import_one');
    expect(notifier.state.single.weight, 0);
    expect(notifier.state.single.setWeights, [0, 35]);
    expect(notifier.state.single.setReps, [5, 8]);
    notifier.dispose();
    notifier = create(service);
    addTearDown(notifier.dispose);
    await notifier.ready;
    expect(notifier.state.single.setWeights, [0, 35]);
    expect(notifier.state.single.setReps, [5, 8]);
    expect(notifier.state.single.setStatus, [false, false]);
    expect(service.savedHistoryData, isEmpty);
  });

  test(
      'durable imported plan recovers an older untouched current-session cache',
      () async {
    final service = FakeWorkoutService()
      ..currentSession = [_ordinary()]
      ..sessionDate = '2026-12-07'
      ..sessionId = 'stale-cache'
      ..legacy = false
      ..latestWeights = {'백 스쿼트': 200}
      ..dayPlans['A/2026-12-07'] = [_imported()];
    final notifier = create(service);
    addTearDown(notifier.dispose);
    await notifier.ready;
    expect(notifier.state.single.id, 'calendar_import_one');
    expect(notifier.state.single.setWeights, [0, 35]);
    expect(service.currentSession!.single.id, 'calendar_import_one');
  });

  test('legacy imported cache never gets latest historical loads', () async {
    final service = FakeWorkoutService()
      ..currentSession = [_imported()]
      ..sessionDate = '2026-12-07'
      ..legacy = true
      ..latestWeights = {'백 스쿼트': 200};
    final notifier = create(service);
    addTearDown(notifier.dispose);
    await notifier.ready;
    expect(notifier.state.single.weight, 0);
    expect(notifier.state.single.setWeights, [0, 35]);
  });

  test('future import leaves current workout and loads on date change',
      () async {
    var now = DateTime(2026, 12, 7);
    final service = FakeWorkoutService()
      ..weeklyProgram = {
        DateTime.monday: [_ordinary()]
      }
      ..latestWeights = {'백 스쿼트': 200};
    final notifier = create(service, now: () => now);
    addTearDown(notifier.dispose);
    await notifier.ready;
    expect(
        await notifier.importCalendarDayPlans({
          '2026-12-08': [_imported('tomorrow')]
        }, expectedPlans: {
          '2026-12-08': null
        }),
        1);
    expect(notifier.state.single.id, 's1_a');
    now = DateTime(2026, 12, 8);
    await notifier.refreshForCurrentDate();
    expect(notifier.state.single.id, 'calendar_import_tomorrow');
    expect(notifier.state.single.setWeights, [0, 35]);
    expect(notifier.state.single.setReps, [5, 8]);
  });

  test('recorded current workout rejects replacement and keeps records',
      () async {
    final service = FakeWorkoutService()
      ..weeklyProgram = {
        DateTime.monday: [_ordinary()]
      };
    final notifier = create(service);
    addTearDown(notifier.dispose);
    await notifier.ready;
    await notifier.toggleWorkoutTimer();
    notifier.toggleSet(0, 0, 7);
    await expectLater(
        notifier.importCalendarDayPlans({
          '2026-12-07': [_imported()]
        }, expectedPlans: {
          '2026-12-07': await service.getDayPlanJson('A', '2026-12-07')
        }),
        throwsStateError);
    expect(notifier.state.single.id, 's1_a');
    expect(notifier.state.single.setStatus, [true, false]);
    expect(service.savedHistoryData, isEmpty);
  });

  test('unfinished prior day stays active while today is imported for later',
      () async {
    final service = FakeWorkoutService()
      ..currentSession = [
        _ordinary().copyWith(setStatus: [true, false])
      ]
      ..sessionDate = '2026-12-06'
      ..legacy = false;
    final notifier = create(service);
    addTearDown(notifier.dispose);
    await notifier.ready;
    expect(
        await notifier.importCalendarDayPlans({
          '2026-12-07': [_imported()]
        }, expectedPlans: {
          '2026-12-07': null
        }),
        1);
    await notifier.refreshForCurrentDate();
    expect(notifier.sessionDate, '2026-12-06');
    expect(notifier.state.single.id, 's1_a');
    await notifier.saveCurrentWorkoutToHistory();
    await notifier.refreshForCurrentDate();
    expect(notifier.sessionDate, '2026-12-07');
    expect(notifier.state.single.id, 'calendar_import_one');
    expect(notifier.state.single.setWeights, [0, 35]);
  });

  test('explicit weekly program choice replaces today imported prescription',
      () async {
    final service = FakeWorkoutService()
      ..dayPlans['A/2026-12-07'] = [_imported()];
    final notifier = create(service);
    addTearDown(notifier.dispose);
    await notifier.ready;
    await notifier.applyWeeklyProgram({
      DateTime.monday: [_ordinary()]
    });
    expect(notifier.state.single.id, 's1_a');
    expect(service.dayPlans['A/2026-12-07']!.single.id, 's1_a');
  });

  test('import locks edits, completion, deload and program changes', () async {
    final service = _HeldImport()
      ..weeklyProgram = {
        DateTime.monday: [_ordinary()]
      };
    final deload = FakeDeloadService()
      ..nextEvaluationResult = const DeloadRecommendation(
          shouldDeload: true,
          totalScore: 90,
          signals: [],
          reductionRatio: 0.6,
          cycleSessions: 1,
          summary: 'test');
    final notifier = create(service, deload: deload);
    addTearDown(notifier.dispose);
    await notifier.ready;
    final importing = notifier.importCalendarDayPlans({
      '2026-12-07': [_imported()]
    }, expectedPlans: {
      '2026-12-07': await service.getDayPlanJson('A', '2026-12-07')
    });
    await service.entered.future;
    notifier.toggleSet(0, 0, 7);
    notifier.failSet(0, 0, 1);
    notifier.updateSetWeight(0, 0, 99);
    notifier.updateSetReps(0, 0, 99);
    notifier.addExercise(_ordinary());
    notifier.removeExercise('s1_a');
    notifier.addSetToExercise(0);
    notifier.removeSetFromExercise(0, 0);
    notifier.replaceRecommendedExercises([_imported('blocked')]);
    await notifier.finishWorkout();
    await notifier.startSessionDeload();
    await notifier.skipSessionDeload();
    await notifier.applyProgression([
      {'name': '백 스쿼트', 'increase': 100}
    ]);
    await notifier.applyWeeklyProgram({
      DateTime.monday: [_imported('blocked')]
    });
    await notifier.updateRoutineByDay();
    expect(notifier.beginSettlement(), isNull);
    expect(notifier.state.single.setStatus, [false, false]);
    expect(notifier.state.single.setWeights, [60, 60]);
    expect(notifier.state.single.setReps, [5, 5]);
    expect(notifier.isFinished, isFalse);
    expect(deload.recordsStarted, 0);
    expect(service.savedWeeklyProgram, isNull);
    service.release.complete();
    expect(await importing, 1);
    expect(notifier.state.single.id, 'calendar_import_one');
  });

  test('queued edits finish before import validates its preview', () async {
    final service = _HeldWrite()
      ..weeklyProgram = {
        DateTime.monday: [_ordinary()]
      };
    final notifier = create(service);
    addTearDown(notifier.dispose);
    await notifier.ready;
    final preview = await service.getDayPlanJson('A', '2026-12-07');
    final entered = Completer<void>();
    service.writeGate = Completer<void>();
    service.writeEntered = entered;
    notifier.updateSetWeight(0, 0, 80);
    await entered.future;
    final importing = notifier.importCalendarDayPlans({
      '2026-12-07': [_imported()]
    }, expectedPlans: {
      '2026-12-07': preview
    });
    final expectation = expectLater(importing, throwsStateError);
    service.writeGate!.complete();
    await expectation;
    expect(notifier.state.single.setWeights, [80, 60]);
    expect(service.dayPlans['A/2026-12-07']!.single.setWeights, [80, 60]);
  });

  test('settlement and an in-flight deload both reject calendar imports',
      () async {
    final service = FakeWorkoutService()
      ..weeklyProgram = {
        DateTime.monday: [_ordinary()]
      };
    final deload = _HeldDeload()
      ..nextEvaluationResult = const DeloadRecommendation(
          shouldDeload: true,
          totalScore: 90,
          signals: [],
          reductionRatio: 0.6,
          cycleSessions: 1,
          summary: 'test');
    final notifier = create(service, deload: deload);
    addTearDown(notifier.dispose);
    await notifier.ready;
    final changingDeload = notifier.startSessionDeload();
    await deload.entered.future;
    await expectLater(
        notifier.importCalendarDayPlans({
          '2026-12-08': [_imported()]
        }, expectedPlans: {
          '2026-12-08': null
        }),
        throwsStateError);
    deload.release.complete();
    await changingDeload;
    await notifier.toggleWorkoutTimer();
    notifier.toggleSet(0, 0, 7);
    final settlement = notifier.beginSettlement()!;
    await expectLater(
        notifier.importCalendarDayPlans({
          '2026-12-08': [_imported()]
        }, expectedPlans: {
          '2026-12-08': null
        }),
        throwsStateError);
    notifier.endSettlement(settlement);
    expect(service.dayPlans.containsKey('A/2026-12-08'), isFalse);
  });

  test('successful imported work carries load without incrementing future plan',
      () async {
    var now = DateTime(2026, 12, 7);
    final service = FakeWorkoutService()
      ..dayPlans['A/2026-12-07'] = [_imported()]
      ..dayPlans['A/2026-12-08'] = [_imported('future')];
    final notifier = create(service, now: () => now);
    addTearDown(notifier.dispose);
    await notifier.ready;
    await notifier.toggleWorkoutTimer();
    notifier.toggleSet(0, 0, 1);
    notifier.toggleSet(0, 1, 1);
    await notifier.saveCurrentWorkoutToHistory();
    expect(service.savedProgressions['백 스쿼트'], 35);
    now = DateTime(2026, 12, 8);
    service.latestWeights['백 스쿼트'] = 200;
    await notifier.refreshForCurrentDate();
    expect(notifier.state.single.weight, 0);
    expect(notifier.state.single.setWeights, [0, 35]);
    expect(notifier.state.single.setReps, [5, 8]);
  });

  test('past dates reject before changing a selected future date', () async {
    final service = FakeWorkoutService();
    final notifier = create(service);
    addTearDown(notifier.dispose);
    await notifier.ready;
    await expectLater(
        notifier.importCalendarDayPlans({
          '2026-12-06': [_imported('past')],
          '2026-12-08': [_imported('future')],
        }, expectedPlans: {
          '2026-12-06': null,
          '2026-12-08': null
        }),
        throwsStateError);
    expect(service.dayPlans.containsKey('A/2026-12-08'), isFalse);
  });

  test('disposed notifier lets durable transaction finish without state writes',
      () async {
    final service = _HeldImport();
    final notifier = create(service);
    await notifier.ready;
    final importing = notifier.importCalendarDayPlans({
      '2026-12-07': [_imported()]
    }, expectedPlans: {
      '2026-12-07': await service.getDayPlanJson('A', '2026-12-07')
    });
    await service.entered.future;
    notifier.dispose();
    service.release.complete();
    expect(await importing, 1);
    expect(service.dayPlans['A/2026-12-07']!.single.id, 'calendar_import_one');
  });

  test('prefs failure after durable import succeeds and repairs on restart',
      () async {
    final service = _FailingPrefs()
      ..weeklyProgram = {
        DateTime.monday: [_ordinary()]
      };
    var notifier = create(service);
    await notifier.ready;
    service.fail = true;
    expect(
        await notifier.importCalendarDayPlans({
          '2026-12-07': [_imported()]
        }, expectedPlans: {
          '2026-12-07': await service.getDayPlanJson('A', '2026-12-07')
        }),
        1);
    expect(notifier.state.single.setWeights, [0, 35]);
    expect(service.currentSession!.single.id, 's1_a');
    notifier.dispose();
    service.fail = false;
    notifier = create(service);
    addTearDown(notifier.dispose);
    await notifier.ready;
    expect(notifier.state.single.id, 'calendar_import_one');
    expect(notifier.state.single.setWeights, [0, 35]);
  });
}
