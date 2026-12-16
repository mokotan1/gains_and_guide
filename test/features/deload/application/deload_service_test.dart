import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/domain/models/deload_recommendation.dart';
import 'package:gains_and_guide/core/domain/repositories/deload_repository.dart';

import 'package:gains_and_guide/core/domain/repositories/workout_history_repository.dart';
import 'package:gains_and_guide/features/deload/application/deload_service.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';

// =============================================================================
// Fake repositories (외부 의존 격리)
// =============================================================================
class FakeWorkoutHistoryRepository implements WorkoutHistoryRepository {
  List<Map<String, dynamic>> historyRows = [];

  @override
  Future<List<Map<String, dynamic>>> getAllHistory() async => historyRows;

  @override
  Future<void> saveWorkoutHistory(List<Map<String, dynamic>> history) async {}

  static Iterable<Map<String, dynamic>> _filterDeload(
    Iterable<Map<String, dynamic>> rows,
    bool excludeDeload,
  ) {
    if (!excludeDeload) return rows;
    return rows.where((r) => (r['is_deload'] as int? ?? 0) == 0);
  }

  static List<Map<String, dynamic>> _rowsForTopNDates(
    Iterable<Map<String, dynamic>> rows,
    int sessionLimit,
  ) {
    final list = rows.toList();
    final byDate = <String, List<Map<String, dynamic>>>{};
    for (final r in list) {
      final d = (r['date'] as String).substring(0, 10);
      byDate.putIfAbsent(d, () => []).add(r);
    }
    final sortedDates = byDate.keys.toList()..sort((a, b) => b.compareTo(a));
    final pick = sortedDates.take(sessionLimit).toSet();
    return list
        .where((r) => pick.contains((r['date'] as String).substring(0, 10)))
        .toList();
  }

  @override
  Future<List<Map<String, dynamic>>> getRecentSessionsByExercise(
    String exerciseName,
    int sessionLimit, {
    bool excludeDeload = false,
  }) async {
    final filtered = _filterDeload(
      historyRows.where((r) => r['name'] == exerciseName),
      excludeDeload,
    );
    return _rowsForTopNDates(filtered, sessionLimit);
  }

  @override
  Future<List<Map<String, dynamic>>> getRecentSessions(
    int sessionLimit, {
    bool excludeDeload = false,
  }) async {
    final filtered = _filterDeload(historyRows, excludeDeload);
    return _rowsForTopNDates(filtered, sessionLimit);
  }

  @override
  Future<List<Map<String, dynamic>>> getHistoryForDateRange(
    String startDate,
    String endDate,
  ) async =>
      historyRows;

  @override
  Future<List<String>> getDistinctWorkoutSessionDates() async {
    final dates = historyRows
        .map((r) => (r['date'] as String).substring(0, 10))
        .toSet()
        .toList()
      ..sort((a, b) => b.compareTo(a));
    return dates;
  }

  @override
  Future<List<double>> getWeeklyVolumes(int weekCount) async =>
      List.filled(weekCount, 0);
}

class FakeDeloadRepository implements DeloadRepository {
  DateTime? lastDeloadEnd;
  bool inDeload = false;
  final List<Map<String, dynamic>> records = [];
  Map<String, dynamic>? activeRecord;

  @override
  Future<DateTime?> getLastDeloadEndDate() async => lastDeloadEnd;

  @override
  Future<void> saveDeloadRecord({
    required DateTime startDate,
    required DateTime endDate,
    required String reason,
    required double fatigueScore,
    required int cycleSessions,
  }) async {
    records.add({
      'startDate': startDate,
      'endDate': endDate,
      'reason': reason,
      'fatigueScore': fatigueScore,
      'cycleSessions': cycleSessions,
    });
  }

  @override
  Future<bool> isCurrentlyInDeload() async => inDeload;

  @override
  Future<void> decrementDeloadSession() async {}

  @override
  Future<void> endActiveDeload() async {
    inDeload = false;
    activeRecord = null;
  }

  @override
  Future<Map<String, dynamic>?> getActiveDeloadRecord() async => activeRecord;
}

// =============================================================================
// Test helpers
// =============================================================================
List<Exercise> _sampleExercises() => [
      Exercise.initial(id: '1', name: '백 스쿼트', sets: 5, reps: 5, weight: 100),
      Exercise.initial(
          id: '2', name: '플랫 벤치 프레스', sets: 5, reps: 5, weight: 80),
    ];

Map<String, dynamic> _historyRow(String name, int rpe, String date) => {
      'name': name,
      'sets': 1,
      'reps': 5,
      'weight': 80.0,
      'rpe': rpe,
      'date': date,
      'is_deload': 0,
    };

void main() {
  late FakeWorkoutHistoryRepository historyRepo;
  late DateTime now;
  late FakeDeloadRepository deloadRepo;
  late DeloadService service;

  setUp(() {
    historyRepo = FakeWorkoutHistoryRepository();
    now = DateTime(2026, 3, 21);
    deloadRepo = FakeDeloadRepository();
    service = DeloadService(historyRepo, deloadRepo, now: () => now);
  });

  // ===========================================================================
  group('evaluateDeloadNeed', () {
    test('반복된 종목은 한 번만 집계하고, 다른 종목과 미래의 실패는 제외한다', () async {
      final list = _sampleExercises();
      historyRepo.historyRows = [
        {..._historyRow(list.first.name, 10, '2026-03-19'), 'is_failed': 0},
        {..._historyRow(list.last.name, 4, '2026-03-19'), 'is_failed': 0},
        {..._historyRow('다른 종목', 10, '2026-03-19'), 'is_failed': 1},
        {..._historyRow(list.first.name, 10, '2026-03-22'), 'is_failed': 1},
      ];
      final once = await service.evaluateDeloadNeed(list);
      final twice = await service
          .evaluateDeloadNeed([...list, list.first.copyWith(id: 'duplicate')]);
      expect(once.totalScore, 0);
      expect(twice.totalScore, once.totalScore);
      expect(twice.signals.first.reason, contains('2세트 평균 RPE 7.0'));
      expect(twice.signals.last.reason, contains('2/2'));
      expect(twice.signals[2].hasData, isFalse);
    });

    test('같은 날의 성공한 최고 중량만 비교하며 실패와 디로드를 제외한다', () async {
      final lift = _sampleExercises().first;
      historyRepo.historyRows = [
        {..._historyRow(lift.name, 10, '2026-03-20'), 'weight': 75},
        {
          ..._historyRow(lift.name, 10, '2026-03-20'),
          'weight': 90,
          'is_failed': 1
        },
        {..._historyRow(lift.name, 10, '2026-03-20'), 'weight': 40},
        _historyRow(lift.name, 9, '2026-03-18'),
        {..._historyRow(lift.name, 6, '2026-03-21'), 'is_deload': 1},
      ];
      final rec = await service.evaluateDeloadNeed([lift]);
      expect(rec.signals[1].score, 100);
      expect(rec.signals[1].reason, contains('2세션'));
      expect(rec.signals[1].reason, contains(lift.name));
    });

    test('휴식 후 오래된 실패와 강도는 감쇠하고 14일 뒤 만료한다', () async {
      final lift = _sampleExercises().first;
      historyRepo.historyRows = [
        {..._historyRow(lift.name, 10, '2026-03-18'), 'is_failed': 1},
      ];
      final first = await service.evaluateDeloadNeed([lift]);
      expect(first.totalScore, 68.7);
      now = DateTime(2026, 3, 26);
      final rested = await service.evaluateDeloadNeed([lift]);
      expect(rested.totalScore, lessThan(first.totalScore));
      expect(rested.shouldDeload, false);
      now = DateTime(2026, 4, 1);
      expect((await service.evaluateDeloadNeed([lift])).hasTrainingData, false);
    });

    test('운동 목록이 비어 있으면 디로드 불필요', () async {
      final rec = await service.evaluateDeloadNeed([]);
      expect(rec.shouldDeload, false);
    });

    test('이미 디로드 기간 중이면 추가 디로드 불필요', () async {
      deloadRepo.inDeload = true;
      final rec = await service.evaluateDeloadNeed(_sampleExercises());
      expect(rec.shouldDeload, false);
    });

    test('성공한 RPE10은 실패율에 가산하지 않는다', () async {
      historyRepo.historyRows = [
        {..._historyRow('백 스쿼트', 10, '2026-03-18'), 'is_failed': 0},
        {..._historyRow('백 스쿼트', 10, '2026-03-17'), 'is_failed': 0},
      ];
      final rec = await service.evaluateDeloadNeed(_sampleExercises());
      expect(rec.signals.first.score, 100); // 높은 노력 자체는 RPE 신호로 반영
      expect(rec.signals.last.score, 0);
      expect(rec.signals.last.hasData, true);
      expect(rec.shouldDeload, false);
    });

    test('실제 실패는 RPE 수치와 무관하게 실패율에 반영한다', () async {
      historyRepo.historyRows = [
        {..._historyRow('백 스쿼트', 8, '2026-03-18'), 'is_failed': 1},
        {..._historyRow('백 스쿼트', 10, '2026-03-17'), 'is_failed': 0},
      ];
      final rec = await service.evaluateDeloadNeed(_sampleExercises());
      expect(rec.signals.last.score, 100); // 명시된 2세트 중 1회 실패
      expect(rec.signals.last.reason, contains('1/2'));
      expect(rec.signals.last.hasData, true);
    });

    test('기존 RPE10만 있는 행은 실패로 추정하지 않는다', () async {
      historyRepo.historyRows = [
        _historyRow('백 스쿼트', 10, '2026-03-18'),
        {..._historyRow('백 스쿼트', 10, '2026-03-17'), 'is_failed': null},
      ];
      final rec = await service.evaluateDeloadNeed(_sampleExercises());
      expect(rec.signals.first.score, 100);
      expect(rec.signals.last.score, 0);
      expect(rec.signals.last.hasData, false);
    });

    test('미상 기존 행은 명시된 실패율의 분모에도 포함하지 않는다', () async {
      historyRepo.historyRows = [
        {..._historyRow('백 스쿼트', 10, '2026-03-18'), 'is_failed': 1},
        _historyRow('백 스쿼트', 6, '2026-03-18'),
        {..._historyRow('백 스쿼트', 10, '2026-03-17'), 'is_failed': 0},
      ];
      final rec = await service.evaluateDeloadNeed(_sampleExercises());
      expect(rec.signals.last.reason, contains('1/2'));
      expect(rec.signals.last.score, 100);
    });

    test('디로드 후 복귀한 두 날짜 중 첫 날짜가 최근 범위를 벗어나도 평가한다', () async {
      deloadRepo.lastDeloadEnd = DateTime(2026, 1, 1);
      historyRepo.historyRows = [
        _historyRow('백 스쿼트', 10, '2026-01-03'),
        _historyRow('백 스쿼트', 6, '2026-03-20'),
      ];
      final rec = await service.evaluateDeloadNeed(_sampleExercises());
      expect(rec.hasTrainingData, true);
      expect(rec.signals.first.score, 0);
      expect(rec.signals[1].hasData, false);
    });

    test('모든 시그널이 낮으면 디로드 불필요', () async {
      historyRepo.historyRows = [
        _historyRow('백 스쿼트', 6, '2026-03-18'),
        _historyRow('플랫 벤치 프레스', 7, '2026-03-18'),
      ];
      deloadRepo.lastDeloadEnd = DateTime(2026, 3, 10);

      final rec = await service.evaluateDeloadNeed(_sampleExercises());
      expect(rec.shouldDeload, false);
    });

    test('종료 후 일반 운동 두 날짜가 쌓이기 전에는 추천하지 않는다', () async {
      deloadRepo.lastDeloadEnd = DateTime(2026, 3, 20, 12);
      historyRepo.historyRows = [
        _historyRow('백 스쿼트', 10, '2026-03-20'),
        _historyRow('백 스쿼트', 10, '2026-03-21'),
        _historyRow('플랫 벤치 프레스', 10, '2026-03-21'),
        {..._historyRow('백 스쿼트', 10, '2026-03-22'), 'is_deload': 1},
      ];
      expect(
          (await service.evaluateDeloadNeed(_sampleExercises())).shouldDeload,
          false);
    });

    test('일반 운동 복귀 뒤 종료 전 피로와 정체 이력을 재사용하지 않는다', () async {
      now = DateTime(2026, 3, 22);
      deloadRepo.lastDeloadEnd = DateTime(2026, 3, 20);
      historyRepo.historyRows = [
        {..._historyRow('백 스쿼트', 6, '2026-03-22'), 'weight': 85},
        _historyRow('백 스쿼트', 6, '2026-03-21'),
        _historyRow('백 스쿼트', 10, '2026-03-19'),
        _historyRow('백 스쿼트', 10, '2026-03-18'),
        _historyRow('플랫 벤치 프레스', 10, '2026-03-19'),
        _historyRow('플랫 벤치 프레스', 10, '2026-03-18'),
      ];
      final rec = await service.evaluateDeloadNeed(_sampleExercises());
      expect(rec.shouldDeload, false);
      expect(rec.signals[0].score, 0); // 종료 후 RPE만 사용
      expect(rec.signals[1].score, 0); // 종료 전 정체 제외
      expect(rec.signals[3].score, 0); // 종료 전 실패 제외
    });

    test('종료 이후 새 피로가 두 일반 운동에 쌓이면 다시 평가한다', () async {
      now = DateTime(2026, 3, 22);
      deloadRepo.lastDeloadEnd = DateTime(2026, 1, 1);
      historyRepo.historyRows = [
        _historyRow('백 스쿼트', 10, '2026-03-22'),
        _historyRow('백 스쿼트', 10, '2026-03-21'),
      ];
      expect(
          (await service.evaluateDeloadNeed(_sampleExercises())).shouldDeload,
          true);
    });

    test('RPE + 정체 + 오래된 주기 → 디로드 필요', () async {
      historyRepo.historyRows = [
        _historyRow('백 스쿼트', 10, '2026-03-18'),
        _historyRow('백 스쿼트', 10, '2026-03-16'),
        _historyRow('백 스쿼트', 10, '2026-03-14'),
        _historyRow('플랫 벤치 프레스', 10, '2026-03-18'),
        _historyRow('플랫 벤치 프레스', 10, '2026-03-16'),
      ];
      deloadRepo.lastDeloadEnd = DateTime(2026, 1, 1);

      final rec = await service.evaluateDeloadNeed(_sampleExercises());
      expect(rec.shouldDeload, true);
      expect(rec.summary, isNotEmpty);
    });

    test('최근 날짜가 모두 디로드여도 비디로드 구간 RPE로 판정한다', () async {
      now = DateTime(2026, 3, 25);
      historyRepo.historyRows = [
        {..._historyRow('백 스쿼트', 10, '2026-03-25'), 'is_deload': 1},
        {..._historyRow('백 스쿼트', 10, '2026-03-24'), 'is_deload': 1},
        {..._historyRow('백 스쿼트', 10, '2026-03-23'), 'is_deload': 1},
        {..._historyRow('백 스쿼트', 6, '2026-03-20'), 'is_deload': 0},
        {..._historyRow('플랫 벤치 프레스', 7, '2026-03-20'), 'is_deload': 0},
        {..._historyRow('플랫 벤치 프레스', 7, '2026-03-18'), 'is_deload': 0},
      ];
      deloadRepo.lastDeloadEnd = DateTime(2026, 3, 10);

      final rec = await service.evaluateDeloadNeed(_sampleExercises());
      expect(rec.shouldDeload, false);
    });
  });

  // ===========================================================================
  group('applyDeload', () {
    test('디로드 불필요 시 원본 그대로 반환', () {
      final exercises = _sampleExercises();
      final result = service.applyDeload(
        exercises,
        const DeloadRecommendation(
          shouldDeload: false,
          totalScore: 30,
          signals: [],
          reductionRatio: 1.0,
          cycleSessions: 0,
          summary: '',
        ),
      );
      expect(result.length, exercises.length);
      expect(result[0].weight, exercises[0].weight);
    });

    test('디로드 적용 시 무게가 감량됨', () {
      final exercises = _sampleExercises();
      final result = service.applyDeload(
        exercises,
        const DeloadRecommendation(
          shouldDeload: true,
          totalScore: 80,
          signals: [],
          reductionRatio: 0.6,
          cycleSessions: 3,
          summary: 'test',
        ),
      );
      expect(result[0].weight, 60.0); // 100 * 0.6
      expect(result[1].weight, 48.0); // 80 * 0.6
      expect(result[0].setWeights.every((w) => w == 60.0), true);
    });

    test('세트별 중량을 각각 줄이고 작은 중량을 올림하지 않는다', () {
      final exercise = _sampleExercises().first.copyWith(
        sets: 3,
        weight: 10.5,
        setWeights: [10.5, 8.0, 0.5],
      );
      final result = service.applyDeload(
          [exercise],
          const DeloadRecommendation(
            shouldDeload: true,
            totalScore: 80,
            signals: [],
            reductionRatio: 0.6,
            cycleSessions: 3,
            summary: 'test',
          )).single;
      expect(result.weight, 6.0);
      expect(result.setWeights, [6.0, 4.5, 0.0]);
      expect(exercise.setWeights, [10.5, 8.0, 0.5]);
    });

    test('맨몸 세트별 반복수를 줄이되 최소 한 회를 유지한다', () {
      final exercise = Exercise.initial(
        id: 'bw',
        name: '풀업',
        sets: 3,
        reps: 3,
        weight: 70,
        isBodyweight: true,
      ).copyWith(setReps: [1, 2, 3]);
      final result = service.applyDeload(
          [exercise],
          const DeloadRecommendation(
            shouldDeload: true,
            totalScore: 80,
            signals: [],
            reductionRatio: 0.6,
            cycleSessions: 3,
            summary: 'test',
          )).single;
      expect(result.setReps, [1, 1, 1]);
      expect(result.weight, 70);
    });

    test('유산소/맨몸 운동은 중량 대신 시간과 반복수를 낮춘다', () {
      final exercises = [
        Exercise.initial(
            id: '1',
            name: '런닝머신',
            sets: 1,
            reps: 30,
            weight: 0,
            isCardio: true),
        Exercise.initial(
            id: '2',
            name: '풀업',
            sets: 3,
            reps: 10,
            weight: 70,
            isBodyweight: true),
      ];
      final result = service.applyDeload(
        exercises,
        const DeloadRecommendation(
          shouldDeload: true,
          totalScore: 80,
          signals: [],
          reductionRatio: 0.6,
          cycleSessions: 3,
          summary: 'test',
        ),
      );
      expect(result[0].weight, 0);
      expect(result[1].weight, 70);
      expect(result[0].reps, 18);
      expect(result[0].setReps, [18]);
      expect(result[1].reps, 6);
      expect(result[1].setReps, [6, 6, 6]);
    });
  });

  // ===========================================================================
  group('recordDeload', () {
    test('DB에 디로드 기록 저장', () async {
      await service.recordDeload(
        const DeloadRecommendation(
          shouldDeload: true,
          totalScore: 75,
          signals: [],
          reductionRatio: 0.6,
          cycleSessions: 3,
          summary: 'test',
        ),
      );
      expect(deloadRepo.records.length, 1);
      expect(deloadRepo.records.first['fatigueScore'], 75);
    });

    test('이미 디로드 진행 중이면 중복 레코드를 삽입하지 않음', () async {
      deloadRepo.inDeload = true;
      await service.recordDeload(
        const DeloadRecommendation(
          shouldDeload: true,
          totalScore: 70,
          signals: [],
          reductionRatio: 0.6,
          cycleSessions: 3,
          summary: 'duplicate attempt',
        ),
      );
      expect(deloadRepo.records, isEmpty);
    });

    test('디로드 종료 후에는 새 레코드 삽입 가능', () async {
      deloadRepo.inDeload = false;
      await service.recordDeload(
        const DeloadRecommendation(
          shouldDeload: true,
          totalScore: 80,
          signals: [],
          reductionRatio: 0.6,
          cycleSessions: 3,
          summary: 'new cycle',
        ),
      );
      expect(deloadRepo.records.length, 1);
    });
  });

  // ===========================================================================
  test('endActiveDeload 종료 상태가 다음 서비스 인스턴스에도 유지된다', () async {
    deloadRepo.inDeload = true;
    deloadRepo.activeRecord = {
      'fatigue_score': 80.0,
      'remaining_sessions': 3,
      'reason': 'saved',
    };
    await service.endActiveDeload();
    final restarted = DeloadService(historyRepo, deloadRepo, now: () => now);
    expect(await restarted.isCurrentlyInDeload(), false);
    expect(await restarted.getActiveDeloadRecommendation(), isNull);
    expect(deloadRepo.lastDeloadEnd, isNull);
  });

  group('isCurrentlyInDeload (위임)', () {
    test('디로드 진행 중이면 true', () async {
      deloadRepo.inDeload = true;
      expect(await service.isCurrentlyInDeload(), true);
    });

    test('디로드 미진행이면 false', () async {
      deloadRepo.inDeload = false;
      expect(await service.isCurrentlyInDeload(), false);
    });
  });

  // ===========================================================================
  group('getActiveDeloadRecommendation', () {
    test('활성 디로드가 없으면 null 반환', () async {
      deloadRepo.activeRecord = null;
      final result = await service.getActiveDeloadRecommendation();
      expect(result, isNull);
    });

    test('활성 디로드 레코드가 있으면 shouldDeload=true인 Recommendation 반환', () async {
      deloadRepo.activeRecord = {
        'fatigue_score': 75.0,
        'remaining_sessions': 2,
        'reason': 'test deload',
      };
      final result = await service.getActiveDeloadRecommendation();
      expect(result, isNotNull);
      expect(result!.shouldDeload, true);
      expect(result.totalScore, 75.0);
      expect(result.hasTrainingData, isTrue);
      expect(result.cycleSessions, 2);
      expect(result.summary, 'test deload');
    });

    test('reason이 null이면 빈 문자열로 처리', () async {
      deloadRepo.activeRecord = {
        'fatigue_score': 65.0,
        'remaining_sessions': 1,
        'reason': null,
      };
      final result = await service.getActiveDeloadRecommendation();
      expect(result!.summary, '');
    });
  });
}
