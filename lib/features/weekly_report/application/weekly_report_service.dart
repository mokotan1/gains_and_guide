import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/report_constants.dart';
import '../../../core/domain/repositories/cardio_history_repository.dart';
import '../../../core/domain/repositories/exercise_catalog_repository.dart';
import '../../../core/domain/repositories/workout_history_repository.dart';
import '../../../core/providers/repository_providers.dart';
import '../domain/models/weekly_report.dart';
import '../domain/repositories/weekly_report_repository.dart';
import '../domain/weekly_metrics_calculator.dart';
import '../domain/weekly_report_generator.dart';

/// Rebuilds an assessment from local records. Stored legacy AI fields are never
/// merged back into an assessment, including after a record is changed/deleted.
class WeeklyReportService {
  final WorkoutHistoryRepository _historyRepo;
  final CardioHistoryRepository _cardioHistoryRepo;
  final ExerciseCatalogRepository _catalogRepo;
  final WeeklyReportRepository _reportRepo;
  final String? _accountId;

  WeeklyReportService(this._historyRepo, this._cardioHistoryRepo,
      this._catalogRepo, this._reportRepo,
      {String? accountId})
      : _accountId = accountId;

  Future<List<Map<String, dynamic>>> _weightRows(
      String start, String end) async {
    final rows = await _historyRepo.getHistoryForDateRange(start, end);
    final account = _accountId;
    return account == null
        ? rows
        : rows
            .where((row) => row['user_id'] == account)
            .toList(growable: false);
  }

  Future<WeeklyReport> getOrGenerateReport({DateTime? weekStart}) async {
    final monday = weekStart ?? _thisMonday();
    final report =
        await _generateReport(monday, monday.add(const Duration(days: 6)));
    final cached = await _reportRepo.getReport(_dateStr(monday));
    if (cached != null && _content(cached) == _content(report)) return cached;
    await _reportRepo.saveReport(report);
    return report;
  }

  static String _content(WeeklyReport report) {
    final json = jsonDecode(report.toJsonString()) as Map<String, dynamic>;
    json.remove('generatedAt');
    return jsonEncode(json);
  }

  Future<WeeklyReport> regenerateReport({DateTime? weekStart}) async {
    final monday = weekStart ?? _thisMonday();
    final report =
        await _generateReport(monday, monday.add(const Duration(days: 6)));
    await _reportRepo.saveReport(report);
    return report;
  }

  Future<List<WeeklyReport>> getRecentReports({int limit = 8}) async {
    final stored = await _reportRepo.getRecentReports(limit);
    final reports = <WeeklyReport>[];
    for (final report in stored) {
      reports.add(await getOrGenerateReport(weekStart: report.weekStart));
    }
    return reports;
  }

  Future<bool> hasReportForCurrentWeek() async =>
      await _reportRepo.getReport(_dateStr(_thisMonday())) != null;

  Future<WeeklyReport> _generateReport(
    DateTime monday,
    DateTime sunday,
  ) async {
    final mondayStr = _dateStr(monday);
    final sundayStr = _dateStr(sunday);

    final currentWeekRows = await _weightRows(mondayStr, sundayStr);

    final prevMonday = monday.subtract(const Duration(days: 7));
    final prevSunday = prevMonday.add(const Duration(days: 6));
    final prevWeekRows = await _weightRows(
      _dateStr(prevMonday),
      _dateStr(prevSunday),
    );

    final currentCardioRows = await _cardioHistoryRepo.getHistoryForDateRange(
      mondayStr,
      sundayStr,
    );
    final chronicVolumes = <double>[];
    final chronicCardioLoads = <double>[];
    final chronicCardioCoverage = <bool>[];
    for (var offset = 1;
        offset <= ReportConstants.chronicWindowWeeks;
        offset++) {
      final start = monday.subtract(Duration(days: 7 * offset));
      final end = start.add(const Duration(days: 6));
      final weightRows = offset == 1
          ? prevWeekRows
          : await _weightRows(_dateStr(start), _dateStr(end));
      final cardioRows = await _cardioHistoryRepo.getHistoryForDateRange(
          _dateStr(start), _dateStr(end));
      // Use the same pure calculations for the selected week's baseline;
      // querying a rolling "now" window corrupts historical comparisons.
      final week = WeeklyMetricsCalculator.calculate(
        currentWeekRows: weightRows,
        currentCardioRows: cardioRows,
        chronicWeeklyVolumes: const [],
        chronicWeeklyCardioLoads: const [],
        prevWeekRows: const [],
        muscleMap: const {},
        weekStart: start,
        weekEnd: end,
      );
      chronicVolumes.add(week.totalVolume);
      chronicCardioLoads.add(week.acuteCardioLoad);
      chronicCardioCoverage
          .add(cardioRows.isEmpty || week.hasCompleteCardioRpe);
    }

    final muscleMap = await _buildMuscleMap();

    final metrics = WeeklyMetricsCalculator.calculate(
      currentWeekRows: currentWeekRows,
      currentCardioRows: currentCardioRows,
      chronicWeeklyVolumes: chronicVolumes,
      chronicWeeklyCardioLoads: chronicCardioLoads,
      chronicCardioRpeCoverage: chronicCardioCoverage,
      prevWeekRows: prevWeekRows,
      muscleMap: muscleMap,
      weekStart: monday,
      weekEnd: sunday,
    );

    return WeeklyReportGenerator.generate(metrics);
  }

  /// exercise_catalog 에서 운동명 → primary_muscles 매핑 생성
  Future<Map<String, String>> _buildMuscleMap() async {
    final all = await _catalogRepo.getAll();
    final map = <String, String>{};
    for (final row in all) {
      final name = row['name'] as String? ?? '';
      final muscles = row['primary_muscles'] as String? ?? 'other';
      if (name.isNotEmpty) {
        map[name] = muscles;
      }
    }
    return map;
  }

  static DateTime _thisMonday() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1));
  }

  static String _dateStr(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

final weeklyReportServiceProvider = Provider<WeeklyReportService>((ref) {
  return WeeklyReportService(
    ref.watch(workoutHistoryRepositoryProvider),
    ref.watch(cardioHistoryRepositoryProvider),
    ref.watch(exerciseCatalogRepositoryProvider),
    ref.watch(weeklyReportRepositoryProvider),
    accountId: ref.watch(userIdentityProvider).userId,
  );
});
