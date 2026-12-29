import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/user_identity.dart';
import 'package:gains_and_guide/core/domain/models/deload_recommendation.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';

import '../mocks/fake_deload_service.dart';
import '../mocks/fake_workout_service.dart';

class _TestUserIdentity implements UserIdentity {
  @override
  String get userId => 'test_user';
}

class _PendingDeload extends FakeDeloadService {
  final pending = <Completer<DeloadRecommendation>>[];

  @override
  Future<DeloadRecommendation> evaluateDeloadNeed(List<Exercise> exercises) {
    final result = Completer<DeloadRecommendation>();
    pending.add(result);
    return result.future;
  }
}

/// 같은 날 SharedPreferences 세션 복원 시 DB 프로그레션과 무게를 맞추는 동작 검증.
void main() {
  late FakeWorkoutService fakeService;
  late FakeDeloadService fakeDeload;

  Future<WorkoutNotifier> createNotifier() async {
    final notifier =
        WorkoutNotifier(fakeService, fakeDeload, _TestUserIdentity());
    await notifier.ready;
    return notifier;
  }

  setUp(() {
    fakeService = FakeWorkoutService();
    fakeDeload = FakeDeloadService();
    fakeService.completeDeloadForTest = fakeDeload.completeDeloadSession;
    fakeDeload.nextEvaluationResult = const DeloadRecommendation.none();
    final todayWeekday = DateTime.now().weekday;
    fakeService.weeklyProgram = {
      todayWeekday: [
        Exercise.initial(id: 'sq', name: '백 스쿼트', sets: 5, reps: 5, weight: 0),
      ],
    };
    fakeService.lastDate = DateTime.now().toString().split(' ')[0];
  });

  const highFatigue = DeloadRecommendation(
      shouldDeload: true,
      totalScore: 80,
      signals: [],
      reductionRatio: 0.6,
      cycleSessions: 3,
      summary: '피로도 80점');

  test('종목을 빠르게 교체해도 이전 평가가 새 평가를 덮어쓰지 않는다', () async {
    fakeService.weeklyProgram = {};
    final deload = _PendingDeload();
    final notifier = WorkoutNotifier(fakeService, deload, _TestUserIdentity());
    addTearDown(notifier.dispose);
    await notifier.ready;
    final lift =
        Exercise.initial(id: 'a', name: 'A', sets: 1, reps: 5, weight: 20);
    notifier.addExercise(lift);
    notifier.removeExercise(lift.id);
    expect(notifier.deloadRecommendation, isNull);
    notifier.addExercise(lift.copyWith(id: 'b', name: 'B'));
    expect(deload.pending, hasLength(2));
    deload.pending.last.complete(const DeloadRecommendation.none());
    await Future<void>.delayed(Duration.zero);
    deload.pending.first.complete(highFatigue);
    await Future<void>.delayed(Duration.zero);
    expect(notifier.deloadRecommendation!.shouldDeload, false);
    notifier.removeExercise('b');
    notifier.addExercise(lift);
    deload.pending.last.complete(highFatigue);
    await Future<void>.delayed(Duration.zero);
    expect(notifier.deloadRecommendation!.shouldDeload, true);
    notifier.removeExercise(lift.id);
    expect(notifier.deloadRecommendation, isNull);
  });

  test('루틴 저장은 편집이 시작된 현재 회차와 다음 주간 처방을 함께 보존한다', () async {
    final notifier = await createNotifier();
    addTearDown(notifier.dispose);
    final weekday = DateTime.now().weekday;
    final next = Exercise.initial(
        id: 'press', name: '벤치 프레스', sets: 3, reps: 8, weight: 40);
    notifier.updateSetWeight(0, 0, 75);

    final changedCurrent = await notifier.changeSavedRoutine(() async {
      fakeService.weeklyProgram = {
        weekday: [next]
      };
    });

    expect(changedCurrent, isFalse);
    expect(notifier.state.single.name, '백 스쿼트');
    expect(notifier.state.single.setWeights.first, 75);
    expect(notifier.timer, isNull);
    await notifier.updateRoutineByDay();
    expect(notifier.state.single.name, '벤치 프레스');
  });

  test('오늘 처방만 바뀌고 운동 입력이 없으면 저장한 루틴을 바로 불러온다', () async {
    final notifier = await createNotifier();
    addTearDown(notifier.dispose);
    final weekday = DateTime.now().weekday;
    final next = Exercise.initial(
        id: 'press', name: '벤치 프레스', sets: 3, reps: 8, weight: 40);
    final changedCurrent = await notifier.changeSavedRoutine(() async {
      fakeService.weeklyProgram = {
        weekday: [next]
      };
    });
    expect(changedCurrent, isTrue);
    expect(notifier.state.single.name, '벤치 프레스');
  });

  test('권고만으로 무게와 이력은 변하지 않고 거절은 재시작 후에도 유지', () async {
    fakeService.latestWeights['백 스쿼트'] = 100;
    fakeDeload.nextEvaluationResult = highFatigue;
    final notifier = await createNotifier();
    expect(notifier.state.single.weight, 100);
    expect(notifier.isDeloadActive, false);
    await notifier.skipSessionDeload();
    final restored = await createNotifier();
    expect(restored.declinedSessionDeload, true);
    await restored.startSessionDeload();
    expect(fakeDeload.recordsStarted, 0);
    await restored.toggleWorkoutTimer();
    restored.toggleSet(0, 0, 6);
    await restored.saveCurrentWorkoutToHistory();
    expect(fakeService.savedHistoryData.single['is_deload'], 0);
    expect(fakeService.savedProgressions['백 스쿼트'], 102.5);
  });

  test('동의 1회, 재시작 2회에도 세트별 감량 중첩 없음, 취소시 원래 세트 복원', () async {
    fakeDeload.nextEvaluationResult = highFatigue;
    final first = await createNotifier();
    first.updateSetWeight(0, 0, 50);
    first.updateSetWeight(0, 1, 40);
    await Future.wait([first.startSessionDeload(), first.startSessionDeload()]);
    final second = await createNotifier();
    final third = await createNotifier();
    for (final notifier in [first, second, third]) {
      expect(notifier.isDeloadActive, true);
      expect(notifier.state.single.setWeights.take(2), [30, 24]);
    }
    expect(fakeDeload.recordsStarted, 1);
    expect(fakeDeload.simulatedRemainingSessions, 1);
    // The edit sheet sends both fields, even when only reps were changed.
    third.updateSetWeight(0, 0, 30);
    third.updateSetReps(0, 0, 8);
    third.addSetToExercise(0);
    third.removeSetFromExercise(0, 2);
    await third.skipSessionDeload();
    expect(third.state.single.setWeights.take(2), [50, 40]);
    expect(third.state.single.setReps.first, 8);
    expect(third.isDeloadActive, false);
    expect(fakeDeload.simulatedRemainingSessions, 0);
  });

  test('디로드 기록 보존, 정산 중복 방지, 완료 직후 새 디로드 평가 없음', () async {
    fakeDeload.nextEvaluationResult = highFatigue;
    final first = await createNotifier();
    first.updateSetWeight(0, 0, 50);
    await first.startSessionDeload();
    await first.toggleWorkoutTimer();
    first.toggleSet(0, 0, 6);
    final restored = await createNotifier();
    await restored.skipSessionDeload();
    expect(restored.canChangeDeload, false);
    expect(restored.isDeloadActive, true);
    final evaluations = fakeDeload.evaluations;
    await Future.wait([
      restored.saveCurrentWorkoutToHistory(),
      restored.saveCurrentWorkoutToHistory()
    ]);
    expect(fakeService.savedHistoryData.single, containsPair('weight', 30));
    expect(fakeService.savedHistoryData.single, containsPair('is_deload', 1));
    expect(fakeService.savedHistoryData.single, containsPair('is_failed', 0));
    expect(fakeService.savedProgressions, isEmpty);
    expect(fakeDeload.evaluations, evaluations);
    expect(fakeDeload.simulatedRemainingSessions, 0);
  });

  test('완료하지 않고 다음 날로 넘어간 디로드는 새 회차에 적용하지 않음', () async {
    fakeDeload.nextEvaluationResult = highFatigue;
    fakeService.latestWeights['백 스쿼트'] = 50;
    final first = await createNotifier();
    await first.startSessionDeload();
    fakeService.lastDate = '2001-01-01';
    fakeService.sessionDate = '2001-01-01';
    final next = await createNotifier();
    expect(next.isDeloadActive, false);
    expect(next.state.single.weight, 50);
    expect(fakeDeload.simulatedRemainingSessions, 0);
  });

  test('구버전 진행중 세트는 재감량 없이 보존하고 정산하면 남은 주기도 종료', () async {
    fakeDeload.activeRecommendation = highFatigue;
    fakeDeload.simulatedRemainingSessions = 3;
    fakeService.currentSession = [
      Exercise.initial(
        id: 'sq',
        name: '백 스쿼트',
        sets: 1,
        reps: 5,
        weight: 42,
      ).copyWith(setStatus: [true], setRpe: [7])
    ];
    final restored = await createNotifier();
    expect(restored.isDeloadActive, true);
    expect(restored.state.single.setWeights, [42]);
    await restored.saveCurrentWorkoutToHistory();
    expect(fakeDeload.simulatedRemainingSessions, 0);
    expect(fakeService.savedHistoryData.single['weight'], 42);
  });

  test('오늘 날짜 세션 복원 시 프로그레션 DB가 더 크면 디로드 캐시 무게를 덮어씀', () async {
    fakeService.currentSession = [
      Exercise.initial(
        id: 'sq',
        name: '백 스쿼트',
        sets: 5,
        reps: 5,
        weight: 61.5,
      ),
    ];
    fakeService.latestWeights['백 스쿼트'] = 112.5;

    final notifier = await createNotifier();

    expect(notifier.state.first.weight, 112.5);
    expect(notifier.state.first.setWeights.every((w) => w == 112.5), true);
  });

  test('아직 시작하지 않은 구버전 강제 디로드는 일반 중량으로 복원', () async {
    fakeDeload.simulatedRemainingSessions = 1;
    fakeDeload.activeRecommendation = const DeloadRecommendation(
      shouldDeload: true,
      totalScore: 70,
      signals: [],
      reductionRatio: 0.6,
      cycleSessions: 3,
      summary: 'test',
    );

    fakeService.currentSession = [
      Exercise.initial(
        id: 'sq',
        name: '백 스쿼트',
        sets: 5,
        reps: 5,
        weight: 50,
      ),
    ];
    fakeService.latestWeights['백 스쿼트'] = 100;

    final notifier = await createNotifier();

    expect(notifier.state.first.weight, 100.0);
    expect(notifier.state.first.setWeights.every((w) => w == 100.0), true);
    expect(notifier.isDeloadActive, isFalse);
  });

  test('세트 완료 상태는 재동기화 후에도 유지', () async {
    final ex = Exercise.initial(
      id: 'sq',
      name: '백 스쿼트',
      sets: 3,
      reps: 5,
      weight: 60,
    );
    fakeService.currentSession = [
      ex.copyWith(
        setStatus: [true, false, false],
        setRpe: [7, null, null],
      ),
    ];
    fakeService.latestWeights['백 스쿼트'] = 100;

    final notifier = await createNotifier();

    expect(notifier.state.first.setStatus, [true, false, false]);
    expect(notifier.state.first.setRpe, [7, null, null]);
  });
}
