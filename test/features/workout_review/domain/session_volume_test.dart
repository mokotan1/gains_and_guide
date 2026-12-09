import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review_generator.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_volume.dart';

Exercise lift(String id, String name, List<int?> actual,
        {double weight = 20}) =>
    Exercise.initial(
      id: id,
      name: name,
      sets: actual.length,
      reps: 10,
      weight: weight,
    ).copyWith(
      setStatus: actual.map((count) => count != null).toList(),
      setActualReps: actual,
      setFailed: actual.map((count) => count != null && count < 10).toList(),
    );

SessionVolume volume(String date, List<Exercise> exercises,
        {bool recovery = false}) =>
    SessionVolume.fromReview(SessionReviewGenerator.generate(
        date: date, exercises: exercises, isDeloadSession: recovery));

void main() {
  test(
      'actual failed reps count and another routine, partial and recovery are skipped',
      () {
    final first = volume('2026-11-28', [
      lift('a', '체스트 프레스', [8, 10])
    ]);
    final partial = volume('2026-11-29', [
      lift('a', '체스트 프레스', [10, null])
    ]);
    final recovery = volume(
        '2026-11-30',
        [
          lift('a', '체스트 프레스', [10], weight: 10)
        ],
        recovery: true);
    final unrelated = volume('2026-12-01', [
      lift('b', '체스트 프레스', [10])
    ]);
    final current = volume('2026-12-02', [
      lift('a', '체스트 프레스', [10, 10, 10])
    ]);
    final history = [first, partial, recovery, unrelated, current];

    expect(first.total, 360);
    expect(first.exercises.single.sets.first.actual, 8);
    expect(partial.total, 200);
    expect(partial.comparableSeries(history), isEmpty);
    expect(recovery.comparableSeries(history), isEmpty);
    expect(current.comparableSeries(history), [first, current]);
  });

  test('changing equipment breaks the series for a stable slot', () {
    final before = volume('2026-11-28', [
      lift('a', '바벨 벤치 프레스', [10])
    ]);
    final change = volume('2026-11-29', [
      lift('a', '덤벨 벤치 프레스', [10])
    ]);
    final back = volume('2026-12-01', [
      lift('a', '바벨 벤치 프레스', [10])
    ]);
    final history = [back, change, before];
    expect(change.configurationChanged(history), isTrue);
    expect(back.comparableSeries(history), [back]);
  });

  test('assistance and timed holds stay out of the external volume total', () {
    final result = volume('2026-12-01', [
      lift('1', '풀업 (어시스트 머신)', [10]),
      lift('2', '플랭크', [45]),
      lift('3', '체스트 프레스', [10]),
    ]);
    expect(result.total, 200);
    expect(
        result.exercises.map((exercise) => exercise.volume), [200, null, null]);
  });
}
