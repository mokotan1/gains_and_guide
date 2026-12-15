import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/user_identity.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/routine/domain/calendar_exercise_details.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';

import '../mocks/fake_deload_service.dart';
import '../mocks/fake_workout_service.dart';

class _Identity implements UserIdentity {
  @override
  String get userId => 'A';
}

Exercise _exercise([String id = 'source']) => Exercise.initial(
      id: 'calendar_import_$id',
      name: '스쿼트',
      sets: 1,
      reps: 5,
      weight: 35,
      calendarDetails: CalendarExerciseDetails(
        sourceKey: 'calendar/event/$id',
        rawText: '35kg 5+',
        amrap: [true],
        plannedWeights: [35],
        isScheduledDeload: true,
      ),
    );

class _Service extends FakeWorkoutService {
  final entered = Completer<void>();
  Completer<void>? release;
  int imports = 0;
  Map<String, List<Exercise>>? capturedPlans;
  @override
  Future<int> importCalendarWorkouts(
      String userId,
      Map<String, List<Exercise>> planned,
      Map<String, List<Exercise>> completed,
      {required Map<String, String?> expectedPlans}) async {
    imports++;
    capturedPlans = planned;
    if (!entered.isCompleted) entered.complete();
    await release?.future;
    for (final entry in {...planned, ...completed}.entries) {
      dayPlans['$userId/${entry.key}'] = entry.value;
      if (completed.containsKey(entry.key)) {
        committedDates.add('$userId/${entry.key}');
      }
    }
    return planned.length + completed.length;
  }
}

void main() {
  WorkoutNotifier notifier(_Service service, FakeDeloadService deload) =>
      WorkoutNotifier(service, deload, _Identity(),
          now: () => DateTime(2026, 12, 7));

  test('AMRAP completion records actual 8 and keeps target 5+', () async {
    final service = _Service()..dayPlans['A/2026-12-07'] = [_exercise()];
    final subject = notifier(service, FakeDeloadService());
    addTearDown(subject.dispose);
    await subject.ready;
    await subject.toggleWorkoutTimer();
    subject.completeSet(0, 0, 8, rpe: 7);
    expect(subject.state.single.setActualReps, [8]);
    expect(subject.state.single.setReps, [5]);
    expect(subject.state.single.targetRepsLabel(0), '5+');
    expect(subject.state.single.setFailed, [false]);
    subject.completeSet(0, 0, 3);
    expect(subject.state.single.setActualReps, [3]);
    expect(subject.state.single.setFailed, [true]);
    expect(subject.state.single.setReps, [5]);
  });

  test('historical import preserves live routine and active deload', () async {
    final service = _Service()..dayPlans['A/2026-12-07'] = [_exercise('live')];
    final deload = FakeDeloadService();
    final subject = notifier(service, deload);
    addTearDown(subject.dispose);
    await subject.ready;
    deload.simulatedRemainingSessions = 3;
    final evaluations = deload.evaluations;
    final live = subject.state.single;
    expect(
        await subject.importCalendarWorkouts({
          '2026-10-02': [_exercise('unperformed-past')],
        }, {
          '2026-10-01': [
            _exercise('history').copyWith(
                setStatus: [true], setActualReps: [8], setWeights: [40])
          ],
        }, expectedPlans: {
          '2026-10-02': null,
          '2026-10-01': null
        }),
        2);
    expect(subject.state.single, same(live));
    expect(subject.sessionDate, '2026-12-07');
    expect(subject.isFinished, isFalse);
    expect(deload.simulatedRemainingSessions, 3);
    expect(deload.evaluations, evaluations);
    expect(service.savedProgressions, isEmpty);
    expect(service.savedHistoryData, isEmpty);
  });

  test('current imported plan uses exact loads and retains recovery cycle',
      () async {
    final service = _Service();
    final deload = FakeDeloadService();
    final subject = notifier(service, deload);
    addTearDown(subject.dispose);
    await subject.ready;
    deload.simulatedRemainingSessions = 3;
    await subject.importCalendarWorkouts({
      '2026-12-07': [_exercise()]
    }, {}, expectedPlans: {
      '2026-12-07': null
    });
    expect(subject.state.single.setWeights, [35]);
    expect(subject.state.single.calendarDetails!.isScheduledDeload, isTrue);
    expect(deload.simulatedRemainingSessions, 3);
  });

  test('in-memory performed sets protect the selected current date', () async {
    final service = _Service()..dayPlans['A/2026-12-07'] = [_exercise('live')];
    final subject = notifier(service, FakeDeloadService());
    addTearDown(subject.dispose);
    await subject.ready;
    await subject.toggleWorkoutTimer();
    subject.completeSet(0, 0, 8);
    await expectLater(
        subject.importCalendarWorkouts({}, {
          '2026-12-07': [
            _exercise('history').copyWith(setStatus: [true], setActualReps: [8])
          ],
        }, expectedPlans: {
          '2026-12-07': null
        }),
        throwsStateError);
    expect(service.imports, 0);
    expect(subject.state.single.id, 'calendar_import_live');
  });

  test('in-flight import freezes values, locks edits, and survives disposal',
      () async {
    final service = _Service()..release = Completer<void>();
    final subject = notifier(service, FakeDeloadService());
    await subject.ready;
    final weights = [35.0];
    final pending = subject.importCalendarWorkouts({
      '2026-12-07': [_exercise().copyWith(setWeights: weights)],
    }, {}, expectedPlans: {
      '2026-12-07': null
    });
    await service.entered.future;
    weights[0] = 99;
    subject.completeSet(0, 0, 8);
    expect(service.capturedPlans!['2026-12-07']!.single.setWeights, [35]);
    subject.dispose();
    service.release!.complete();
    expect(await pending, 1);
    expect(service.dayPlans['A/2026-12-07']!.single.setWeights, [35]);
  });

  test('completed today clears safe current state and never settles deload',
      () async {
    final service = _Service()..dayPlans['A/2026-12-07'] = [_exercise('live')];
    final deload = FakeDeloadService();
    final subject = notifier(service, deload);
    addTearDown(subject.dispose);
    await subject.ready;
    deload.simulatedRemainingSessions = 3;
    await subject.importCalendarWorkouts({}, {
      '2026-12-07': [
        _exercise('history').copyWith(setStatus: [true], setActualReps: [8])
      ],
    }, expectedPlans: {
      '2026-12-07': null
    });
    expect(subject.isFinished, isTrue);
    expect(subject.state, isEmpty);
    expect(deload.simulatedRemainingSessions, 3);
    expect(service.savedProgressions, isEmpty);
  });

  test('committed today recovers untouched stale prefs after import', () async {
    final service = _Service()
      ..currentSession = [_exercise('stale')]
      ..sessionDate = '2026-12-07'
      ..legacy = false
      ..committedDates.add('A/2026-12-07')
      ..dayPlans['A/2026-12-07'] = [
        _exercise('history').copyWith(setStatus: [true], setActualReps: [8])
      ];
    final subject = notifier(service, FakeDeloadService());
    addTearDown(subject.dispose);
    await subject.ready;
    expect(subject.isFinished, isTrue);
    expect(subject.state, isEmpty);
    expect(service.currentSession, isNull);
  });

  test(
      'restart keeps mixed manual and calendar snapshot with exact source loads',
      () async {
    final service = _Service()
      ..dayPlans['A/2026-12-07'] = [
        _exercise('manual')
            .copyWith(id: 'manual_user_exercise', weight: 80, setWeights: [80]),
        _exercise('imported'),
      ];
    var subject = notifier(service, FakeDeloadService());
    await subject.ready;
    expect(subject.state.map((e) => e.id),
        ['manual_user_exercise', 'calendar_import_imported']);
    subject.dispose();
    subject = notifier(service, FakeDeloadService());
    addTearDown(subject.dispose);
    await subject.ready;
    expect(subject.state.map((e) => e.id),
        ['manual_user_exercise', 'calendar_import_imported']);
    expect(subject.state.map((e) => e.setWeights.single), [80, 35]);
  });

  test(
      'scheduled recovery is not reduced again and stays marked in live history',
      () async {
    final service = _Service()..dayPlans['A/2026-12-07'] = [_exercise()];
    final deload = FakeDeloadService();
    final subject = notifier(service, deload);
    addTearDown(subject.dispose);
    await subject.ready;
    expect(subject.canChangeDeload, isFalse);
    await subject.startSessionDeload();
    expect(subject.state.single.setWeights, [35]);
    expect(deload.recordsStarted, 0);
    await subject.toggleWorkoutTimer();
    subject.completeSet(0, 0, 8);
    await subject.saveCurrentWorkoutToHistory();
    expect(service.savedHistoryData.single['is_deload'], 1);
    expect(service.savedHistoryData.single['reps'], 8);
    expect(service.savedProgressions, isEmpty);
    expect(service.savedDeloadCompletions, 0);
  });
}
