import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/weekly_report/domain/cardio_progress.dart';
import 'package:gains_and_guide/features/weekly_report/domain/cardio_load_chart.dart';

CardioMeasurement record(String day,
        {String activity = '걷기',
        double? minutes = 30,
        double? distance = 2.5,
        double? rpe = 5,
        String? course = '공원 1코스'}) =>
    CardioMeasurement(
      key: day,
      date: day,
      activity: activity,
      minutes: minutes,
      distance: distance,
      rpe: rpe,
      course: course,
    );

void main() {
  test('기준선은 조회 주를 제외한 4주로 계산하고 미입력과 미래 기록을 구분한다', () {
    final previous = [
      for (final day in [
        '2025-12-08',
        '2025-12-15',
        '2025-12-22',
        '2025-12-29'
      ])
        record(day, minutes: 60)
    ];
    final data = CardioLoadChart.through('2026-01-06', [
      ...previous,
      record('2026-01-05'),
      record('2026-01-06', rpe: null),
      record('2026-01-07'),
      record('2025-12-07', rpe: null),
    ]);
    expect(data.automaticLine, 390);
    expect(data.reachedRestLine(null), isFalse);
    expect(data.reachedRestLine(150), isTrue);
    expect(data.reachedRestLine(151), isFalse);
    expect(
        CardioLoadChart.through(
                '2026-01-06', [...previous, record('2026-01-06', minutes: 78)])
            .reachedRestLine(null),
        isTrue);
    expect(data.weeks.last.load, 150);
    expect(data.weeks.last.scored, 1);
    expect(data.weeks.last.sessions, 2);
    expect(data.weeks.last.partial, isTrue);
    expect(
        CardioLoadChart.through(
                '2026-01-06', [...previous, record('2026-01-01', rpe: null)])
            .automaticLine,
        isNull);
    final missing = CardioLoadChart.through(
        '2026-01-06', [record('2026-01-06', rpe: null)]);
    expect(missing.automaticLine, isNull);
    expect(missing.reachedRestLine(100), isFalse);
    expect(missing.reachedRestLine(null), isFalse);
    expect(missing.weeks.last.load, isNull);
    expect(missing.weeks.last.scored, 0);
  });
  test('lists every missing field and never requests recorded fields', () {
    expect(
        record('2026-12-08', minutes: 15, rpe: 7, distance: null, course: ' ')
            .missingCondition,
        '거리와 코스를 입력하면 비교할 수 있어요.');
    expect(
        record('2026-12-08', minutes: 15, rpe: 7, course: null)
            .missingCondition,
        '코스 입력 필요');
    expect(record('2026-12-08', minutes: null, rpe: null).missingCondition,
        '실제 시간과 체감 강도를 입력하면 비교할 수 있어요.');
  });

  test('distance needs same activity, duration, comparable effort and course',
      () {
    final current = record('2026-12-08');
    final previous = record('2026-12-01', distance: 2.1, rpe: 6);
    final history = [
      record('2026-12-02', distance: 2.2, course: null),
      record('2026-12-03', distance: 2.3, activity: '달리기'),
      record('2026-12-04', distance: 2.4, rpe: 7),
      record('2026-12-05', distance: 2.6, minutes: 35),
      record('2026-12-06', distance: null),
      record('2026-12-07', rpe: null),
      previous,
    ];
    final comparison = current.compare(history);
    expect(comparison.metric, CardioProgressMetric.distance);
    expect(comparison.records, [previous, current]);
  });

  test('equal distance uses duration when there is no equal duration', () {
    final previous = record('2026-12-01', minutes: 32);
    final current = record('2026-12-08');
    final comparison = current.compare([previous]);
    expect(comparison.metric, CardioProgressMetric.duration);
    expect(comparison.records, [previous, current]);
  });

  test(
      'unknown course leaves distance and time visible without a comparable series',
      () {
    final current = record('2026-12-08', course: null);
    expect(current.compare([record('2026-12-01')]).records, isEmpty);
    expect(current.distance, 2.5);
    expect(current.minutes, 30);
  });
}
