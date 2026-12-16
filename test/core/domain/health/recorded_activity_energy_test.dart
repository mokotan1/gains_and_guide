import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/domain/health/recorded_activity_energy.dart';

void main() {
  final day = DateTime(2026, 12, 8);
  DateTime at(int hour, [int minute = 0]) =>
      DateTime(day.year, day.month, day.day, hour, minute);

  TimedActivity walk(DateTime start, DateTime end, [double? distance = 2.4]) =>
      TimedActivity(
          start: start,
          end: end,
          kind: TimedActivityKind.walking,
          distanceKm: distance);

  test('strength MET changes at the specified average RPE thresholds', () {
    for (final (rpe, met) in [
      (null, 3.5),
      (6.99, 3.5),
      (7.0, 5.0),
      (8.49, 5.0),
      (8.5, 6.0),
    ]) {
      expect(strengthMetForAverageRpe(rpe), met);
    }
  });

  test('운동 시간과 겹치는 거리 구간은 운동 외 걷기 열량으로 더하지 않는다', () {
    final workout = walk(at(9), at(9, 30));
    final dayWalk = walk(at(11), at(11, 30));
    final result = recordedActivityEnergy(
        start: day,
        end: at(19),
        bodyMassKg: 75,
        workouts: [workout, walk(at(9), at(9, 30))],
        stepMatchedWalks: [walk(at(9, 10), at(9, 40)), dayWalk]);

    expect(result.workoutWindows.single.start, workout.start);
    expect(result.workoutWindows.single.end, workout.end);
    // 2.4 km in 30 min falls in the moderate 3.8 MET band.
    expect(result.workoutKcal, closeTo(105, 0.01));
    expect(result.walkingKcal, closeTo(105, 0.01));
  });

  test('앱 운동과 겹친 기기 운동 및 걷기 열량을 제외한다', () {
    final result = recordedActivityEnergy(
      start: day,
      end: at(18),
      bodyMassKg: 75,
      localWorkoutWindows: [walk(at(9), at(10))],
      workouts: [walk(at(9), at(9, 30)), walk(at(10), at(10, 30))],
      stepMatchedWalks: [walk(at(9, 30), at(10)), walk(at(12), at(12, 30))],
    );
    expect(result.workoutKcal, closeTo(105, 0.01));
    expect(result.walkingKcal, closeTo(105, 0.01));
  });

  test('거리·시간이 빠졌거나 같은 구간의 거리 기록이 충돌하면 추정을 비워 둔다', () {
    final result = recordedActivityEnergy(
        start: day,
        end: at(19),
        bodyMassKg: 75,
        workouts: [
          walk(at(9), at(9, 30), null)
        ],
        stepMatchedWalks: [
          walk(at(11), at(11, 30), 2.4),
          walk(at(11), at(11, 30), 2.2),
          walk(at(20), at(20, 30)),
        ]);

    expect(result.workoutKcal, isNull);
    expect(result.walkingKcal, isNull);
    expect(result.workoutWindows, isEmpty);
  });

  test('자정을 넘기는 미분류 운동도 운동 외 걷기 구간에서 제외한다', () {
    final result = recordedActivityEnergy(
        start: day,
        end: at(19),
        bodyMassKg: 75,
        workouts: [
          TimedActivity(
              start: DateTime(2026, 12, 7, 23, 40),
              end: at(0, 25),
              kind: TimedActivityKind.unavailable),
        ],
        stepMatchedWalks: [
          walk(at(0, 5), at(0, 35))
        ]);

    expect(result.workoutKcal, isNull);
    expect(result.walkingKcal, isNull);
    expect(result.workoutWindows, isEmpty);
  });
}
