import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/weekly_report/domain/models/recommended_routine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart' as http_testing;

import 'package:gains_and_guide/core/config/app_config.dart';
import 'package:gains_and_guide/core/domain/repositories/cardio_history_repository.dart';
import 'package:gains_and_guide/core/domain/repositories/exercise_catalog_repository.dart';
import 'package:gains_and_guide/core/domain/repositories/workout_history_repository.dart';
import 'package:gains_and_guide/core/network/api_client.dart';
import 'package:gains_and_guide/features/routine/domain/exercise_catalog.dart';
import 'package:gains_and_guide/features/weekly_report/application/weekly_report_service.dart';
import 'package:gains_and_guide/features/weekly_report/domain/models/weekly_report.dart';
import 'package:gains_and_guide/features/weekly_report/domain/repositories/weekly_report_repository.dart';

// =============================================================================
// Fake repositories
// =============================================================================

class FakeWorkoutHistoryRepository implements WorkoutHistoryRepository {
  List<Map<String, dynamic>> rows = [];

  @override
  Future<List<Map<String, dynamic>>> getAllHistory() async => rows;

  @override
  Future<void> saveWorkoutHistory(List<Map<String, dynamic>> history) async {}

  @override
  Future<List<Map<String, dynamic>>> getRecentSessionsByExercise(
    String exerciseName,
    int sessionLimit, {
    bool excludeDeload = false,
  }) async =>
      rows.where((r) => r['name'] == exerciseName).toList();

  @override
  Future<List<Map<String, dynamic>>> getRecentSessions(
    int sessionLimit, {
    bool excludeDeload = false,
  }) async =>
      rows;

  @override
  Future<List<String>> getDistinctWorkoutSessionDates() async {
    final dates = rows
        .map((r) => (r['date'] as String).substring(0, 10))
        .toSet()
        .toList()
      ..sort((a, b) => b.compareTo(a));
    return dates;
  }

  @override
  Future<List<Map<String, dynamic>>> getHistoryForDateRange(
    String startDate,
    String endDate,
  ) async {
    return rows.where((r) {
      final date = (r['date'] as String).substring(0, 10);
      return date.compareTo(startDate) >= 0 && date.compareTo(endDate) <= 0;
    }).toList();
  }

  @override
  Future<List<double>> getWeeklyVolumes(int weekCount) async {
    return List.filled(weekCount, 2000.0);
  }
}

class FakeCardioHistoryRepository implements CardioHistoryRepository {
  List<Map<String, dynamic>> rows = [];

  @override
  Future<void> saveCardioHistory(List<Map<String, dynamic>> history) async {}

  @override
  Future<List<Map<String, dynamic>>> getHistoryForDateRange(
    String startDate,
    String endDate,
  ) async {
    return rows.where((r) {
      final date = (r['date'] as String).substring(0, 10);
      return date.compareTo(startDate) >= 0 && date.compareTo(endDate) <= 0;
    }).toList();
  }

  @override
  Future<List<double>> getWeeklyCardioLoads(int weekCount) async {
    return List.filled(weekCount, 100.0);
  }

  @override
  Future<void> replaceCardioBySourceInDateRange(
    String userId,
    String startDate,
    String endDate,
    String source,
    List<Map<String, dynamic>> rows,
  ) async {}

  @override
  Future<void> updateSyncedAtForExternalIds(
    List<String> externalIds,
    String syncedAtIso,
  ) async {}
}

class FakeExerciseCatalogRepository implements ExerciseCatalogRepository {
  List<Map<String, dynamic>> catalogRows = [];

  @override
  Future<List<ExerciseCatalog>> search(String keyword) async => [];

  @override
  Future<List<Map<String, dynamic>>> getAll() async => catalogRows;

  @override
  Future<List<ExerciseCatalog>> searchWithFilters({
    String keyword = '',
    List<String> muscleKeys = const [],
    String? equipment,
  }) async =>
      [];

  @override
  Future<List<String>> getRecentExerciseNames({int limit = 5}) async => [];
}

class FakeWeeklyReportRepository implements WeeklyReportRepository {
  final Map<String, WeeklyReport> _store = {};
  int saves = 0;

  @override
  Future<WeeklyReport?> getReport(String weekStart) async => _store[weekStart];

  @override
  Future<void> saveReport(WeeklyReport report) async {
    saves++;
    final key =
        '${report.weekStart.year}-${report.weekStart.month.toString().padLeft(2, '0')}-${report.weekStart.day.toString().padLeft(2, '0')}';
    _store[key] = report;
  }

  @override
  Future<List<WeeklyReport>> getRecentReports(int limit) async {
    final sorted = _store.entries.toList()
      ..sort((a, b) => b.key.compareTo(a.key));
    return sorted.take(limit).map((e) => e.value).toList();
  }
}

// =============================================================================
// Tests
// =============================================================================

void main() {
  late FakeWorkoutHistoryRepository historyRepo;
  late FakeCardioHistoryRepository cardioRepo;
  late FakeExerciseCatalogRepository catalogRepo;
  late FakeWeeklyReportRepository reportRepo;
  late WeeklyReportService service;

  final monday = DateTime(2026, 3, 23);

  const testConfig = AppConfig(
    apiBaseUrl: 'http://localhost:0',
    defaultTimeout: Duration(seconds: 5),
    supabaseUrl: '',
    supabaseAnonKey: '',
  );

  setUp(() {
    historyRepo = FakeWorkoutHistoryRepository();
    cardioRepo = FakeCardioHistoryRepository();
    catalogRepo = FakeExerciseCatalogRepository();
    reportRepo = FakeWeeklyReportRepository();
    service =
        WeeklyReportService(historyRepo, cardioRepo, catalogRepo, reportRepo);
  });

  Map<String, dynamic> historyRow({
    required String name,
    required double weight,
    required int reps,
    int rpe = 8,
    required String date,
  }) =>
      {'name': name, 'weight': weight, 'reps': reps, 'rpe': rpe, 'date': date};

  test('생성·새로고침·과거 조회는 HTTP 요청을 전혀 하지 않는다', () async {
    var requests = 0;
    final client = http_testing.MockClient((_) async {
      requests++;
      return http.Response('{}', 200);
    });
    addTearDown(client.close);
    final container = ProviderContainer(overrides: [
      workoutHistoryRepositoryProvider.overrideWithValue(historyRepo),
      cardioHistoryRepositoryProvider.overrideWithValue(cardioRepo),
      exerciseCatalogRepositoryProvider.overrideWithValue(catalogRepo),
      weeklyReportRepositoryProvider.overrideWithValue(reportRepo),
      apiClientProvider
          .overrideWithValue(ApiClient(testConfig, httpClient: client)),
    ]);
    addTearDown(container.dispose);
    final localService = container.read(weeklyReportServiceProvider);
    await localService.getOrGenerateReport(weekStart: monday);
    await localService.regenerateReport(weekStart: monday);
    await localService.getRecentReports();
    expect(requests, 0);
  });

  test('이번 주 또는 기준 주 RPE가 빠지면 유산소 시간은 유지하고 부하 비교는 보류한다', () async {
    cardioRepo.rows = [
      {'date': '2026-03-17', 'duration_minutes': 30, 'rpe': 8},
      {'date': '2026-03-24', 'duration_minutes': 60, 'rpe': null},
    ];
    final missingCurrent = await service.getOrGenerateReport(weekStart: monday);
    expect(missingCurrent.metrics.totalCardioMinutes, 60);
    expect(missingCurrent.metrics.cardioLoadChangePercent, isNull);
    expect(missingCurrent.metrics.cardioAcwr, 0);
    cardioRepo.rows[0]['rpe'] = null;
    cardioRepo.rows[1]['rpe'] = 8;
    final missingPrevious =
        await service.getOrGenerateReport(weekStart: monday);
    expect(missingPrevious.metrics.acuteCardioLoad, 480);
    expect(missingPrevious.metrics.hasCompleteCardioBaseline, isFalse);
    expect(missingPrevious.metrics.cardioLoadChangePercent, isNull);
    expect(missingPrevious.metrics.cardioAcwr, 0);
  });

  test('과거 주 비교는 선택한 주 직전 기록을 기준으로 한다', () async {
    historyRepo.rows = [
      historyRow(name: '스쿼트', weight: 100, reps: 5, date: '2026-03-24'),
      historyRow(name: '스쿼트', weight: 80, reps: 5, date: '2026-03-17'),
      historyRow(name: '스쿼트', weight: 999, reps: 10, date: '2026-12-01'),
    ];
    final report = await service.getOrGenerateReport(weekStart: monday);
    expect(report.metrics.prevWeekVolume, 400);
    expect(report.metrics.totalVolume, 500);
    expect(report.metrics.volumeChangePercent, 25);
    expect(report.metrics.acwr, 5);
  });

  test('구형 AI 캐시를 읽어도 변경된 기록과 로컬 평가만 저장한다', () async {
    historyRepo.rows = [
      historyRow(name: '스쿼트', weight: 100, reps: 5, date: '2026-03-24')
    ];
    final first = await service.getOrGenerateReport(weekStart: monday);
    final legacy = first.copyWith(
        aiComment: '구형 AI 댓글',
        recommendedRoutine: RecommendedRoutine(
            title: '다음 주 루틴 교체',
            rationale: '구형 추천',
            exercises: const [],
            generatedAt: monday));
    // Old JSON stays readable, but its generated fields cannot return.
    await reportRepo
        .saveReport(WeeklyReport.fromJsonString(legacy.toJsonString()));
    historyRepo.rows.clear();
    final updated = await service.getOrGenerateReport(weekStart: monday);
    expect(updated.metrics.totalVolume, 0);
    expect(updated.aiComment, isNull);
    expect(updated.recommendedRoutine, isNull);
    final recent = await service.getRecentReports();
    expect(recent.single.aiComment, isNull);
    expect(recent.single.recommendedRoutine, isNull);
    expect((await reportRepo.getReport('2026-03-23'))!.aiComment, isNull);
  });

  group('getOrGenerateReport', () {
    test('자료와 평가가 같으면 캐시를 재사용하고 다시 쓰지 않는다', () async {
      final first = await service.getOrGenerateReport(weekStart: monday);
      final second = await service.getOrGenerateReport(weekStart: monday);
      expect(reportRepo.saves, 1);
      expect(second.generatedAt, first.generatedAt);
    });
    test('데이터가 없으면 빈 레포트를 반환한다', () async {
      final report = await service.getOrGenerateReport(weekStart: monday);

      expect(report.metrics.totalSessions, 0);
      expect(report.headline.text, contains('기록이 없습니다'));
    });

    test('운동 데이터로 정상적인 레포트를 생성한다', () async {
      historyRepo.rows = [
        historyRow(
            name: '스쿼트', weight: 100, reps: 5, rpe: 8, date: '2026-03-24'),
        historyRow(
            name: '스쿼트', weight: 100, reps: 5, rpe: 9, date: '2026-03-24'),
        historyRow(
            name: '벤치프레스', weight: 80, reps: 5, rpe: 8, date: '2026-03-26'),
      ];
      cardioRepo.rows = [
        {
          'cardio_name': '러닝',
          'duration_minutes': 30.0,
          'rpe': 6.0,
          'date': '2026-03-24',
          'distance_km': 3.0,
        },
      ];
      catalogRepo.catalogRows = [
        {'name': '스쿼트', 'primary_muscles': 'quadriceps'},
        {'name': '벤치프레스', 'primary_muscles': 'chest'},
      ];

      final report = await service.getOrGenerateReport(weekStart: monday);

      expect(report.metrics.totalSessions, greaterThan(0));
      expect(report.metrics.totalVolume, greaterThan(0));
      expect(report.metrics.volumeByMuscle, isNotEmpty);
      expect(report.metrics.totalCardioMinutes, greaterThan(0));
    });

    test('두 번째 호출도 변경된 실제 기록으로 갱신한다', () async {
      historyRepo.rows = [
        historyRow(
            name: '스쿼트', weight: 100, reps: 5, rpe: 8, date: '2026-03-24'),
      ];

      final first = await service.getOrGenerateReport(weekStart: monday);
      historyRepo.rows.clear();
      final second = await service.getOrGenerateReport(weekStart: monday);
      expect(first.metrics.totalVolume, greaterThan(0));
      expect(second.metrics.totalVolume, 0);
    });
  });

  group('regenerateReport', () {
    test('캐시를 무시하고 새로 생성한다', () async {
      historyRepo.rows = [
        historyRow(
            name: '스쿼트', weight: 100, reps: 5, rpe: 8, date: '2026-03-24'),
      ];

      final first = await service.getOrGenerateReport(weekStart: monday);

      // 데이터 추가 후 재생성
      historyRepo.rows.add(
        historyRow(
            name: '데드리프트', weight: 120, reps: 5, rpe: 9, date: '2026-03-25'),
      );

      final regenerated = await service.regenerateReport(weekStart: monday);

      expect(regenerated.metrics.totalVolume,
          greaterThan(first.metrics.totalVolume));
    });
  });

  group('getRecentReports', () {
    test('저장된 레포트 목록을 반환한다', () async {
      historyRepo.rows = [
        historyRow(
            name: '스쿼트', weight: 100, reps: 5, rpe: 8, date: '2026-03-24'),
      ];

      await service.getOrGenerateReport(weekStart: monday);

      final reports = await service.getRecentReports();
      expect(reports, hasLength(1));
    });
  });

  group('ACWR 경고 시나리오', () {
    test('높은 기록 강도는 평가하되 다음 회차 액션은 생성하지 않는다', () async {
      // 이번 주 많은 볼륨
      historyRepo.rows = List.generate(
        20,
        (i) => historyRow(
          name: '스쿼트',
          weight: 100,
          reps: 10,
          rpe: 9,
          date: '2026-03-24',
        ),
      );

      // chronic 볼륨을 낮게 설정 (ACWR 올리기)
      historyRepo = FakeWorkoutHistoryRepository()..rows = historyRepo.rows;
      final lowChronicRepo = _LowChronicHistoryRepo(historyRepo);

      service = WeeklyReportService(
          lowChronicRepo, cardioRepo, catalogRepo, reportRepo);
      final report = await service.getOrGenerateReport(weekStart: monday);

      expect(report.warnings, isNotEmpty);
      expect(report.actionItems, isEmpty);
    });
  });
}

/// chronic 볼륨을 의도적으로 낮게 반환하는 래퍼
class _LowChronicHistoryRepo implements WorkoutHistoryRepository {
  final FakeWorkoutHistoryRepository _inner;
  _LowChronicHistoryRepo(this._inner);

  @override
  Future<List<Map<String, dynamic>>> getAllHistory() => _inner.getAllHistory();
  @override
  Future<void> saveWorkoutHistory(List<Map<String, dynamic>> h) =>
      _inner.saveWorkoutHistory(h);
  @override
  Future<List<Map<String, dynamic>>> getRecentSessionsByExercise(
    String n,
    int l, {
    bool excludeDeload = false,
  }) =>
      _inner.getRecentSessionsByExercise(n, l, excludeDeload: excludeDeload);
  @override
  Future<List<Map<String, dynamic>>> getRecentSessions(
    int l, {
    bool excludeDeload = false,
  }) =>
      _inner.getRecentSessions(l, excludeDeload: excludeDeload);
  @override
  Future<List<Map<String, dynamic>>> getHistoryForDateRange(
          String s, String e) =>
      _inner.getHistoryForDateRange(s, e);

  @override
  Future<List<String>> getDistinctWorkoutSessionDates() =>
      _inner.getDistinctWorkoutSessionDates();

  @override
  Future<List<double>> getWeeklyVolumes(int weekCount) async =>
      List.filled(weekCount, 2000.0);
}
