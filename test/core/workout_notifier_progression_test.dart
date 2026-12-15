import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/user_identity.dart';
import 'package:gains_and_guide/core/constants/workout_constants.dart';
import 'package:gains_and_guide/core/domain/models/deload_recommendation.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';

import '../mocks/fake_deload_service.dart';
import '../mocks/fake_workout_service.dart';

class _TestUserIdentity implements UserIdentity {
  @override
  String get userId => 'test_user';
}

/// [WorkoutNotifier.saveCurrentWorkoutToHistory] 의 증량 규칙을 검증한다.
///
/// 비즈니스 규칙 요약:
/// - 모든 성공 세트 RPE < 3 → +5.0 kg (full increment)
/// - 모든 성공 세트 RPE < 8 → +2.5 kg (half increment)
/// - 그 외 → 증량 없음
/// - 실패 세트 존재 → 증량 스킵
/// - 디로드 진행 중 → 증량 스킵
/// - 유산소 → 증량 스킵
/// - 완료 세트 없음 → 증량 스킵
void main() {
  late FakeWorkoutService fakeService;
  late FakeDeloadService fakeDeload;
  late WorkoutNotifier notifier;

  Exercise buildExercise({
    String name = '백 스쿼트',
    int sets = 3,
    double weight = 100.0,
    List<bool>? setStatus,
    List<int?>? setRpe,
    List<bool>? setFailed,
    bool isCardio = false,
  }) {
    return Exercise(
      id: 'test_${name.hashCode}',
      name: name,
      sets: sets,
      reps: 5,
      weight: weight,
      setStatus: setStatus ?? List.filled(sets, true),
      setRpe: setRpe ?? List.filled(sets, 2),
      setWeights: List.filled(sets, weight),
      setReps: List.filled(sets, 5),
      setFailed: setFailed ?? List.filled(sets, false),
      isCardio: isCardio,
    );
  }

  setUp(() async {
    fakeService = FakeWorkoutService();
    fakeDeload = FakeDeloadService();
    fakeService.completeDeloadForTest = fakeDeload.completeDeloadSession;
    notifier = WorkoutNotifier(fakeService, fakeDeload, _TestUserIdentity());
    await notifier.ready;
  });

  group('saveCurrentWorkoutToHistory - 증량 규칙', () {
    test('모든 성공 세트 RPE < 3 → +5.0 kg (full increment)', () async {
      final ex = buildExercise(
        setRpe: [1, 2, 2],
        setStatus: [true, true, true],
      );
      notifier.state = [ex];

      await notifier.saveCurrentWorkoutToHistory();

      expect(
        fakeService.savedProgressions['백 스쿼트'],
        100.0 + WorkoutConstants.weightIncrementFull,
      );
    });

    test('모든 성공 세트 RPE < 8 (일부 >= 3) → +2.5 kg (half increment)', () async {
      final ex = buildExercise(
        setRpe: [5, 6, 7],
        setStatus: [true, true, true],
      );
      notifier.state = [ex];

      await notifier.saveCurrentWorkoutToHistory();

      expect(
        fakeService.savedProgressions['백 스쿼트'],
        100.0 + WorkoutConstants.weightIncrementHalf,
      );
    });

    test('일부 세트 RPE >= 8 → 증량 없음', () async {
      final ex = buildExercise(
        setRpe: [5, 8, 9],
        setStatus: [true, true, true],
      );
      notifier.state = [ex];

      await notifier.saveCurrentWorkoutToHistory();

      expect(fakeService.savedProgressions.containsKey('백 스쿼트'), false);
    });

    test('실패 세트가 있으면 증량 스킵', () async {
      final ex = buildExercise(
        setRpe: [1, 1, 10],
        setStatus: [true, true, true],
        setFailed: [false, false, true],
      );
      notifier.state = [ex];

      await notifier.saveCurrentWorkoutToHistory();

      expect(fakeService.savedProgressions.containsKey('백 스쿼트'), false);
    });

    test('디로드 진행 중에는 증량 스킵', () async {
      notifier.deloadRecommendation = const DeloadRecommendation(
        shouldDeload: true,
        totalScore: 80,
        signals: [],
        reductionRatio: 0.6,
        cycleSessions: 3,
        summary: '테스트 디로드',
      );
      notifier.state = [
        buildExercise(setStatus: [false, false, false])
      ];
      await notifier.startSessionDeload();
      await notifier.toggleWorkoutTimer();
      for (var i = 0; i < 3; i++) {
        notifier.toggleSet(0, i, 1);
      }

      await notifier.saveCurrentWorkoutToHistory();

      expect(fakeService.savedProgressions.containsKey('백 스쿼트'), false);
    });

    test('유산소 운동은 증량 대상에서 제외', () async {
      final cardio = buildExercise(
        name: '런닝머신',
        setRpe: [1, 1, 1],
        setStatus: [true, true, true],
        isCardio: true,
      );
      notifier.state = [cardio];

      await notifier.saveCurrentWorkoutToHistory();

      expect(fakeService.savedProgressions.isEmpty, true);
    });

    test('완료된 세트가 없으면 증량 스킵', () async {
      final ex = buildExercise(
        setStatus: [false, false, false],
        setRpe: [null, null, null],
      );
      notifier.state = [ex];

      await notifier.saveCurrentWorkoutToHistory();

      expect(fakeService.savedProgressions.isEmpty, true);
      expect(fakeService.savedHistoryData.isEmpty, true);
    });

    test('RPE 미입력은 null로 저장하고 증량 판정은 보수적으로 유지한다', () async {
      final ex = buildExercise(
        setRpe: [null, null, null],
        setStatus: [true, true, true],
      );
      notifier.state = [ex];

      await notifier.saveCurrentWorkoutToHistory();

      // defaultRpe=8 → 8 < 8 은 false → 증량 없음
      expect(fakeService.savedProgressions.containsKey('백 스쿼트'), false);
      expect(fakeService.savedHistoryData.map((row) => row['rpe']),
          everyElement(isNull));
    });

    test('유산소 RPE 미입력을 임의 강도로 저장하지 않는다', () async {
      notifier.state = [
        buildExercise(
          name: '실내 자전거',
          sets: 1,
          weight: 0,
          setStatus: [true],
          setRpe: [null],
          isCardio: true,
        ),
      ];
      await notifier.saveCurrentWorkoutToHistory();
      expect(fakeService.savedCardioRows.single['rpe'], isNull);
      expect(fakeService.savedCardioRows.single['duration_minutes'], 5);
      expect(fakeService.savedProgressions, isEmpty);
    });

    test('세트별 무게가 다를 때 최고 무게 기준으로 증량', () async {
      final ex = Exercise(
        id: 'test_mixed',
        name: '플랫 벤치 프레스',
        sets: 3,
        reps: 5,
        weight: 80.0,
        setStatus: [true, true, true],
        setRpe: [1, 2, 2],
        setWeights: [80.0, 85.0, 90.0],
        setReps: [5, 5, 5],
        setFailed: [false, false, false],
      );
      notifier.state = [ex];

      await notifier.saveCurrentWorkoutToHistory();

      expect(
        fakeService.savedProgressions['플랫 벤치 프레스'],
        90.0 + WorkoutConstants.weightIncrementFull,
      );
    });

    test('지난 활성 기록만으로 일반 운동을 디로드로 저장하지 않음', () async {
      fakeDeload.simulatedRemainingSessions = 1;
      fakeDeload.activeRecommendation = const DeloadRecommendation(
        shouldDeload: true,
        totalScore: 65,
        signals: [],
        reductionRatio: 0.6,
        cycleSessions: 1,
        summary: 'test',
      );
      notifier.deloadRecommendation = const DeloadRecommendation.none();

      final ex = buildExercise(
        setRpe: [1, 1, 1],
        setStatus: [true, true, true],
      );
      notifier.state = [ex];

      await notifier.saveCurrentWorkoutToHistory();

      expect(fakeDeload.deloadSessionCompleted, false);
      expect(
          fakeService.savedHistoryData.every((r) => r['is_deload'] == 0), true);
    });

    test('디로드 마지막 세션 저장 후 deloadRecommendation 이 종료 상태로 갱신됨', () async {
      notifier.deloadRecommendation = const DeloadRecommendation(
        shouldDeload: true,
        totalScore: 80,
        signals: [],
        reductionRatio: 0.6,
        cycleSessions: 1,
        summary: '마지막 디로드',
      );
      fakeDeload.nextEvaluationResult = const DeloadRecommendation.none();
      notifier.state = [
        buildExercise(setStatus: [false, false, false])
      ];
      await notifier.startSessionDeload();
      await notifier.toggleWorkoutTimer();
      for (var i = 0; i < 3; i++) {
        notifier.toggleSet(0, i, 1);
      }

      await notifier.saveCurrentWorkoutToHistory();

      expect(notifier.deloadRecommendation?.shouldDeload, false);
      expect(fakeDeload.deloadSessionCompleted, true);
      expect(fakeDeload.simulatedRemainingSessions, 0);
    });
  });
}
