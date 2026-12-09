import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/domain/health/workout_timing.dart';

void main() {
  DateTime at(int minute) =>
      DateTime(2026, 12, 8, 8).add(Duration(minutes: minute));

  test('a running timer restores paused at its last checkpoint', () {
    final timer = WorkoutTimer.start(at(0));
    final restored =
        WorkoutTimer.fromJson(timer.toJsonAt(at(22)))!.afterRestart();
    expect(restored.isRunning, isFalse);
    expect(restored.elapsedAt(at(240)), const Duration(minutes: 22));
    expect(restored.toggleAt(at(240)).elapsedAt(at(245)),
        const Duration(minutes: 27));
  });

  test('cardio while strength is paused leaves strength time intact', () {
    final timer = WorkoutTimer.start(at(0)).toggleAt(at(30));
    final timing = WorkoutTiming.fromActivities(
      timer: WorkoutTiming(
        start: at(0),
        end: at(60),
        elapsedSeconds: 1800,
        intervals: timer.intervalsAt(at(60)),
      ),
      cardio: [WorkoutInterval(at(35), at(55))],
      untimedCardioSeconds: 0,
      hasStrength: true,
    )!;
    expect(timing.strengthSeconds, 1800);
    expect(timing.intervals.map((range) => [range.start, range.end]), [
      [at(0), at(30)],
      [at(35), at(55)],
    ]);
  });

  test('overlapping cardio is deducted once and pause gaps stay available', () {
    final timer = WorkoutTimer.start(at(0)).toggleAt(at(30)).toggleAt(at(45));
    final timing = WorkoutTiming.fromActivities(
      timer: WorkoutTiming(
        start: at(0),
        end: at(65),
        elapsedSeconds: 3000,
        intervals: timer.intervalsAt(at(65)),
      ),
      cardio: [
        WorkoutInterval(at(15), at(25)),
        WorkoutInterval(at(20), at(27))
      ],
      untimedCardioSeconds: 0,
      hasStrength: true,
    )!;
    expect(timing.strengthSeconds, 38 * 60);
    expect(timing.intervals.map((range) => [range.start, range.end]), [
      [at(0), at(30)],
      [at(45), at(65)],
    ]);
  });
}
