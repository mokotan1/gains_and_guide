import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/weekly_report/domain/models/weekly_report.dart';
import 'package:gains_and_guide/features/weekly_report/domain/weekly_report_generator.dart';
import 'package:gains_and_guide/features/weekly_report/domain/models/weekly_metrics.dart';
import 'package:gains_and_guide/core/constants/report_constants.dart';
import 'package:gains_and_guide/features/weekly_report/domain/weekly_metrics_calculator.dart';

void main() {
  final weekStart = DateTime(2026, 3, 23);
  final weekEnd = DateTime(2026, 3, 29);

  Map<String, dynamic> _row({
    required String name,
    required double weight,
    required int reps,
    int rpe = 8,
    String date = '2026-03-25',
  }) =>
      {'name': name, 'weight': weight, 'reps': reps, 'rpe': rpe, 'date': date};

  // ---------------------------------------------------------------------------
  // totalVolume
  // ---------------------------------------------------------------------------
  WeeklyMetrics assessed(List<Map<String, dynamic>> rows,
          {List<Map<String, dynamic>> previous = const []}) =>
      WeeklyMetricsCalculator.calculate(
          currentWeekRows: rows,
          currentCardioRows: const [],
          chronicWeeklyVolumes: const [],
          chronicWeeklyCardioLoads: const [],
          prevWeekRows: previous,
          muscleMap: const {},
          weekStart: weekStart,
          weekEnd: weekEnd);

  test('실패 비율은 명시된 0/1만 분모로 사용하고 RPE 10 성공은 실패가 아니다', () {
    final rows = [
      {..._row(name: 'a', weight: 100, reps: 5, rpe: 10), 'is_failed': 0},
      {..._row(name: 'a', weight: 100, reps: 3, rpe: 8), 'is_failed': 1},
      _row(name: 'a', weight: 100, reps: 5, rpe: 10),
      {..._row(name: 'a', weight: 100, reps: 5), 'is_failed': -1},
      {..._row(name: 'a', weight: 100, reps: 5), 'is_failed': '1'},
    ];
    final metrics = assessed(rows);
    expect(metrics.failureSampleCount, 2);
    expect(metrics.failureRate, 0.5);
    final success = assessed([rows.first]);
    expect(success.failureSampleCount, 1);
    expect(success.failureRate, 0);
  });

  test('평균 RPE는 유한한 1에서 10 값만 사용한다', () {
    expect(
        WeeklyMetricsCalculator.averageRpe([
          {'rpe': 0},
          {'rpe': -1},
          {'rpe': 11},
          {'rpe': double.nan},
          {'rpe': double.infinity},
          {'rpe': '8'},
          {'rpe': 6},
          {'rpe': 10},
        ]),
        8);
    expect(
        WeeklyMetricsCalculator.averageRpe([
          {'rpe': 0},
          {'rpe': null}
        ]),
        0);
  });

  test('구형 캐시의 판정 표본 누락은 0% 성공이나 실패 경고로 해석하지 않는다', () {
    final report = WeeklyReportGenerator.generate(assessed([
      {..._row(name: 'a', weight: 100, reps: 5, rpe: 10), 'is_failed': 0},
    ]));
    final json = jsonDecode(report.toJsonString()) as Map<String, dynamic>;
    json.remove('failureSampleCount');
    json['failureRate'] = 1.0;
    final old = WeeklyReport.fromJsonString(jsonEncode(json));
    expect(old.metrics.failureSampleCount, 0);
    expect(old.metrics.failureRate, 1);
    expect(
        WeeklyReportGenerator.generate(old.metrics)
            .warnings
            .where((w) => w.title.contains('실패')),
        isEmpty);
    final restored = WeeklyReport.fromJsonString(report.toJsonString());
    expect(restored.metrics.failureSampleCount, 1);
  });

  test('유산소 미기록 RPE는 대체하지 않고 양주 강도 표본이 완전할 때만 부하를 비교한다', () {
    WeeklyMetrics cardio(
            List<Map<String, dynamic>> rows, List<bool> coverage) =>
        WeeklyMetricsCalculator.calculate(
            currentWeekRows: const [],
            currentCardioRows: rows,
            chronicWeeklyVolumes: const [],
            chronicWeeklyCardioLoads: const [240],
            chronicCardioRpeCoverage: coverage,
            prevWeekRows: const [],
            muscleMap: const {},
            weekStart: weekStart,
            weekEnd: weekEnd);
    final missing = cardio([
      {'date': '2026-03-24', 'duration_minutes': 60, 'rpe': null}
    ], [
      true
    ]);
    expect(missing.totalCardioMinutes, 60);
    expect(missing.acuteCardioLoad, 0);
    expect(missing.avgCardioRpe, 0);
    expect(missing.hasCompleteCardioRpe, isFalse);
    expect(missing.cardioAcwr, 0);
    expect(missing.cardioLoadChangePercent, isNull);
    final known = [
      {'date': '2026-03-24', 'duration_minutes': 60, 'rpe': 8}
    ];
    final incompleteBaseline = cardio(known, [false]);
    expect(incompleteBaseline.acuteCardioLoad, 480);
    expect(incompleteBaseline.cardioAcwr, 0);
    expect(incompleteBaseline.cardioLoadChangePercent, isNull);
    final complete = cardio(known, [true]);
    expect(complete.cardioAcwr, 2);
    expect(complete.cardioLoadChangePercent, 100);
    final restored = WeeklyReport.fromJsonString(
        WeeklyReportGenerator.generate(missing).toJsonString());
    expect(restored.metrics.hasCompleteCardioRpe, isFalse);
    expect(restored.metrics.cardioLoadChangePercent, isNull);
  });

  test('실패와 디로드 세트는 추정 1RM 및 최대중량 성장 비교에서 제외한다', () {
    final metrics = assessed([
      {..._row(name: 'a', weight: 100, reps: 5), 'is_failed': 0},
      {..._row(name: 'a', weight: 300, reps: 5), 'is_failed': 1},
      {..._row(name: 'a', weight: 400, reps: 5), 'is_deload': 1},
    ], previous: [
      {..._row(name: 'a', weight: 90, reps: 5), 'is_failed': 0},
      {..._row(name: 'a', weight: 500, reps: 5), 'is_failed': 1},
      {..._row(name: 'a', weight: 600, reps: 5), 'is_deload': 1},
    ]);
    expect(metrics.estimated1RMs['a']!.current1RM, closeTo(116.7, 0.1));
    expect(metrics.estimated1RMs['a']!.previous1RM, 105);
    expect(metrics.exerciseDeltas.single.thisWeekMaxWeight, 100);
    expect(metrics.exerciseDeltas.single.lastWeekMaxWeight, 90);
  });

  group('totalVolume', () {
    test('빈 리스트이면 0을 반환한다', () {
      expect(WeeklyMetricsCalculator.totalVolume([]), 0);
    });

    test('weight × reps 의 합을 정확히 계산한다', () {
      final rows = [
        _row(name: '스쿼트', weight: 100, reps: 5),
        _row(name: '스쿼트', weight: 100, reps: 5),
        _row(name: '벤치프레스', weight: 80, reps: 5),
      ];
      // 100*5 + 100*5 + 80*5 = 1400
      expect(WeeklyMetricsCalculator.totalVolume(rows), 1400);
    });

    test('weight 또는 reps 가 null 이면 해당 행을 0으로 처리한다', () {
      final rows = [
        {
          'name': 'a',
          'weight': null,
          'reps': 5,
          'rpe': 8,
          'date': '2026-03-25'
        },
        {
          'name': 'b',
          'weight': 50,
          'reps': null,
          'rpe': 8,
          'date': '2026-03-25'
        },
      ];
      expect(WeeklyMetricsCalculator.totalVolume(rows), 0);
    });
  });

  // ---------------------------------------------------------------------------
  // averageRpe
  // ---------------------------------------------------------------------------
  group('averageRpe', () {
    test('빈 리스트이면 0을 반환한다', () {
      expect(WeeklyMetricsCalculator.averageRpe([]), 0);
    });

    test('RPE 평균을 정확히 계산한다', () {
      final rows = [
        _row(name: 'a', weight: 100, reps: 5, rpe: 8),
        _row(name: 'a', weight: 100, reps: 5, rpe: 9),
        _row(name: 'a', weight: 100, reps: 5, rpe: 10),
      ];
      expect(WeeklyMetricsCalculator.averageRpe(rows), 9.0);
    });

    test('RPE null 행은 평균 계산에서 제외한다', () {
      final rows = [
        {
          'name': 'a',
          'weight': 100,
          'reps': 5,
          'rpe': null,
          'date': '2026-03-25'
        },
        _row(name: 'a', weight: 100, reps: 5, rpe: 8),
      ];
      expect(WeeklyMetricsCalculator.averageRpe(rows), 8.0);
    });
  });

  // ---------------------------------------------------------------------------
  // epley1RM
  // ---------------------------------------------------------------------------
  group('epley1RM', () {
    test('reps=1 이면 weight 그대로 반환한다', () {
      expect(WeeklyMetricsCalculator.epley1RM(100, 1), 100);
    });

    test('reps=0 이면 0을 반환한다', () {
      expect(WeeklyMetricsCalculator.epley1RM(100, 0), 0);
    });

    test('weight=0 이면 0을 반환한다', () {
      expect(WeeklyMetricsCalculator.epley1RM(0, 5), 0);
    });

    test('Epley 공식을 정확히 계산한다', () {
      // 100 * (1 + 5/30) = 100 * 1.1667 ≈ 116.67
      final result = WeeklyMetricsCalculator.epley1RM(100, 5);
      expect(result, closeTo(116.67, 0.01));
    });
  });

  // ---------------------------------------------------------------------------
  // calculateAcwr
  // ---------------------------------------------------------------------------
  group('calculateAcwr', () {
    test('chronic 데이터가 비어 있으면 0을 반환한다', () {
      expect(WeeklyMetricsCalculator.calculateAcwr(1000, []), 0);
    });

    test('chronic 평균이 0이면 0을 반환한다', () {
      expect(WeeklyMetricsCalculator.calculateAcwr(1000, [0, 0, 0, 0]), 0);
    });

    test('ACWR = acute / chronic_avg 를 정확히 계산한다', () {
      // chronic avg = (1000 + 1000 + 1000 + 1000) / 4 = 1000
      // ACWR = 1300 / 1000 = 1.3
      expect(
        WeeklyMetricsCalculator.calculateAcwr(1300, [1000, 1000, 1000, 1000]),
        closeTo(1.3, 0.001),
      );
    });

    test('ACWR 위험 존 (1.5 이상) 케이스', () {
      // chronic avg = 800, acute = 1300 → 1.625
      final acwr =
          WeeklyMetricsCalculator.calculateAcwr(1300, [800, 800, 800, 800]);
      expect(acwr, greaterThan(ReportConstants.acwrDangerMax));
    });
  });

  // ---------------------------------------------------------------------------
  // calculate (통합)
  // ---------------------------------------------------------------------------
  group('calculate (통합)', () {
    test('빈 데이터일 때 안전하게 빈 메트릭스를 반환한다', () {
      final metrics = WeeklyMetricsCalculator.calculate(
        currentWeekRows: [],
        currentCardioRows: [],
        chronicWeeklyVolumes: [],
        chronicWeeklyCardioLoads: [],
        prevWeekRows: [],
        muscleMap: {},
        weekStart: weekStart,
        weekEnd: weekEnd,
      );

      expect(metrics.totalSessions, 0);
      expect(metrics.totalVolume, 0);
      expect(metrics.acwr, 0);
      expect(metrics.estimated1RMs, isEmpty);
    });

    test('정상 데이터로 모든 지표가 올바르게 산출된다', () {
      final currentRows = [
        _row(name: '백 스쿼트', weight: 100, reps: 5, rpe: 8, date: '2026-03-24'),
        _row(name: '백 스쿼트', weight: 100, reps: 5, rpe: 9, date: '2026-03-24'),
        _row(name: '백 스쿼트', weight: 100, reps: 5, rpe: 9, date: '2026-03-24'),
        _row(name: '벤치프레스', weight: 80, reps: 5, rpe: 8, date: '2026-03-26'),
        _row(name: '벤치프레스', weight: 80, reps: 5, rpe: 8, date: '2026-03-26'),
      ];

      final prevRows = [
        _row(name: '백 스쿼트', weight: 95, reps: 5, rpe: 8, date: '2026-03-17'),
        _row(name: '벤치프레스', weight: 75, reps: 5, rpe: 7, date: '2026-03-19'),
      ];

      final muscleMap = {
        '백 스쿼트': 'quadriceps',
        '벤치프레스': 'chest',
      };

      final metrics = WeeklyMetricsCalculator.calculate(
        currentWeekRows: currentRows,
        currentCardioRows: [],
        chronicWeeklyVolumes: [2000, 1900, 1800, 1700],
        chronicWeeklyCardioLoads: [],
        prevWeekRows: prevRows,
        muscleMap: muscleMap,
        weekStart: weekStart,
        weekEnd: weekEnd,
      );

      // 세션: 2026-03-24, 2026-03-26 → 2일
      expect(metrics.totalSessions, 2);

      // 볼륨: 100*5*3 + 80*5*2 = 1500 + 800 = 2300
      expect(metrics.totalVolume, 2300);

      // 평균 RPE: (8+9+9+8+8)/5 = 42/5 = 8.4
      expect(metrics.avgRpe, closeTo(8.4, 0.01));

      // ACWR: 2300 / ((2000+1900+1800+1700)/4) = 2300 / 1850 ≈ 1.243
      expect(metrics.acwr, closeTo(1.243, 0.01));

      // 근육군 볼륨
      expect(metrics.volumeByMuscle['quadriceps'], 1500);
      expect(metrics.volumeByMuscle['chest'], 800);

      // 1RM: 스쿼트 100*(1+5/30)=116.67, 벤치 80*(1+5/30)=93.33
      expect(metrics.estimated1RMs['백 스쿼트']!.current1RM, closeTo(116.7, 0.1));
      expect(metrics.estimated1RMs['벤치프레스']!.current1RM, closeTo(93.3, 0.1));

      // 이전 1RM: 스쿼트 95*(1+5/30)=110.83
      expect(metrics.estimated1RMs['백 스쿼트']!.previous1RM, closeTo(110.8, 0.1));

      // 실패율: RPE 10인 세트 없음 → 0
      expect(metrics.failureRate, 0);

      // prevWeekVolume
      expect(metrics.prevWeekVolume, 2000);
    });

    test('구형 RPE 10 기록은 실패 판정 표본으로 추측하지 않는다', () {
      final rows = [
        _row(name: 'a', weight: 100, reps: 5, rpe: 8),
        _row(name: 'a', weight: 100, reps: 3, rpe: 10),
        _row(name: 'a', weight: 100, reps: 5, rpe: 9),
        _row(name: 'a', weight: 100, reps: 2, rpe: 10),
      ];

      final metrics = WeeklyMetricsCalculator.calculate(
        currentWeekRows: rows,
        currentCardioRows: [],
        chronicWeeklyVolumes: [2000],
        chronicWeeklyCardioLoads: [],
        prevWeekRows: [],
        muscleMap: {},
        weekStart: weekStart,
        weekEnd: weekEnd,
      );

      expect(metrics.failureSampleCount, 0);
      expect(metrics.failureRate, 0); // 구형 RPE 10만으로 실패를 추정하지 않는다.
    });

    test('exerciseDeltas 가 올바르게 계산된다', () {
      final current = [
        _row(name: '스쿼트', weight: 105, reps: 5),
        _row(name: '스쿼트', weight: 100, reps: 5),
      ];
      final prev = [
        _row(name: '스쿼트', weight: 100, reps: 5, date: '2026-03-18'),
      ];

      final metrics = WeeklyMetricsCalculator.calculate(
        currentWeekRows: current,
        currentCardioRows: [],
        chronicWeeklyVolumes: [],
        chronicWeeklyCardioLoads: [],
        prevWeekRows: prev,
        muscleMap: {},
        weekStart: weekStart,
        weekEnd: weekEnd,
      );

      final delta =
          metrics.exerciseDeltas.firstWhere((d) => d.exerciseName == '스쿼트');
      expect(delta.thisWeekMaxWeight, 105);
      expect(delta.lastWeekMaxWeight, 100);
      expect(delta.deltaKg, 5);
    });

    test('유산소만 있을 때 주간 유산소 지표가 채워진다', () {
      final cardioRows = [
        {
          'cardio_name': '러닝',
          'duration_minutes': 60.0,
          'rpe': 6.0,
          'date': '2026-03-24',
          'distance_km': 5.0,
        },
        {
          'cardio_name': '사이클',
          'duration_minutes': 45.0,
          'rpe': 5.0,
          'date': '2026-03-26',
        },
      ];

      final metrics = WeeklyMetricsCalculator.calculate(
        currentWeekRows: [],
        currentCardioRows: cardioRows,
        chronicWeeklyVolumes: [],
        chronicWeeklyCardioLoads: [400, 400, 400, 400],
        prevWeekRows: [],
        muscleMap: {},
        weekStart: weekStart,
        weekEnd: weekEnd,
      );

      expect(metrics.totalSessions, 0);
      expect(metrics.totalCardioSessions, 2);
      expect(metrics.totalCardioMinutes, 105);
      expect(metrics.totalCardioDistance, 5);
      expect(metrics.acuteCardioLoad, 60 * 6 + 45 * 5);
      expect(metrics.cardioAcwr, closeTo(585 / 400, 0.001));
    });

    test('웨이트+유산소 혼합 시 양쪽 ACWR이 독립적으로 계산된다', () {
      final currentRows = [
        _row(name: '스쿼트', weight: 100, reps: 5, date: '2026-03-24'),
      ];
      final cardioRows = [
        {
          'cardio_name': '걷기',
          'duration_minutes': 30.0,
          'rpe': 5.0,
          'date': '2026-03-24',
        },
      ];

      final metrics = WeeklyMetricsCalculator.calculate(
        currentWeekRows: currentRows,
        currentCardioRows: cardioRows,
        chronicWeeklyVolumes: [500],
        chronicWeeklyCardioLoads: [150, 150, 150, 150],
        prevWeekRows: [],
        muscleMap: {'스쿼트': 'quadriceps'},
        weekStart: weekStart,
        weekEnd: weekEnd,
      );

      expect(metrics.totalSessions, 1);
      expect(metrics.acwr, closeTo(500 / 500, 0.01));
      expect(metrics.acuteCardioLoad, 150);
      expect(metrics.cardioAcwr, closeTo(150 / 150, 0.01));
    });
  });
}
