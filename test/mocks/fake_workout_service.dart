import 'dart:convert';

import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/domain/health/workout_timing.dart';
import 'package:gains_and_guide/core/domain/repositories/cardio_history_repository.dart';
import 'package:gains_and_guide/core/domain/repositories/progression_repository.dart';
import 'package:gains_and_guide/core/domain/repositories/workout_history_repository.dart';
import 'package:gains_and_guide/features/routine/application/workout_service.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';

/// [WorkoutService] 의 테스트용 Fake.
///
/// 모든 public 메서드를 오버라이드하므로 super 의 DB/SharedPreferences
/// 호출은 절대 발생하지 않는다.
class FakeWorkoutService extends WorkoutService {
  Map<int, List<Exercise>> weeklyProgram = {};
  List<Exercise>? currentSession;
  List<Exercise>? beforeDeload;
  bool declinedDeload = false;
  bool legacy = true;
  String? sessionId;
  String? sessionDate;
  WorkoutTimer? timer;
  WorkoutTiming? savedTiming;
  final Set<String> committedSessionIds = {};
  final Set<String> committedDates = {};
  int savedDeloadCompletions = 0;
  Future<void> Function()? completeDeloadForTest;
  List<Map<String, dynamic>> savedCardioRows = [];
  String? lastDate;
  bool isFinished = false;
  Map<String, double> latestWeights = {};
  List<Map<String, dynamic>> history = [];

  List<Map<String, dynamic>> savedHistoryData = [];
  Map<String, double> savedProgressions = {};
  Map<int, List<Exercise>>? savedWeeklyProgram;
  final Map<String, List<Exercise>> dayPlans = {};

  @override
  Future<String?> getDayPlanJson(String userId, String date) async {
    final plan = dayPlans['$userId/$date'];
    return plan == null
        ? null
        : jsonEncode(plan.map((e) => e.toJson()).toList());
  }

  @override
  Future<int> importDayPlans(String userId, Map<String, List<Exercise>> plans,
      {required Map<String, String?> expectedPlans}) async {
    final updates = <String, List<Exercise>>{};
    for (final entry in plans.entries) {
      final key = '$userId/${entry.key}';
      final previous = await getDayPlanJson(userId, entry.key);
      if (!expectedPlans.containsKey(entry.key) ||
          previous != expectedPlans[entry.key]) {
        throw StateError('stale preview');
      }
      if (committedDates.contains(key) ||
          (dayPlans[key]?.any((e) =>
                  e.setStatus.contains(true) ||
                  e.setFailed.contains(true) ||
                  e.setRpe.any((value) => value != null) ||
                  e.setActualReps.any((value) => value != null)) ??
              false)) {
        throw StateError('recorded session');
      }
      final snapshot = jsonEncode(entry.value.map((e) => e.toJson()).toList());
      if (snapshot != previous) updates[key] = List.of(entry.value);
    }
    dayPlans.addAll(updates);
    return updates.length;
  }

  @override
  Future<List<Exercise>?> loadDayPlan(String userId, String date) async =>
      dayPlans['$userId/$date'];

  @override
  Future<void> saveDayPlan(
      String userId, String date, List<Exercise> exercises) async {
    dayPlans['$userId/$date'] = List.of(exercises);
  }

  FakeWorkoutService()
      : super(
          RoutineRepository(DatabaseHelper.instance),
          _NoopHistoryRepo(),
          _NoopCardioRepo(),
          _NoopProgressionRepo(),
        );

  @override
  Future<Map<int, List<Exercise>>> loadWeeklyProgram() async => weeklyProgram;

  @override
  Future<void> saveWeeklyProgram(Map<int, List<Exercise>> wr) async {
    savedWeeklyProgram = wr;
  }

  @override
  Future<WorkoutSessionSnapshot?> loadCurrentSession() async =>
      currentSession == null
          ? null
          : WorkoutSessionSnapshot(currentSession!,
              beforeDeload: beforeDeload,
              declinedDeload: declinedDeload,
              legacy: legacy,
              sessionId: sessionId,
              sessionDate: sessionDate,
              timer: timer);

  @override
  Future<void> saveCurrentSession(
    List<Exercise> state,
    bool fin, {
    List<Exercise>? beforeDeload,
    bool declinedDeload = false,
    String? sessionId,
    String? sessionDate,
    WorkoutTimer? timer,
  }) async {
    currentSession = state;
    this.sessionId = sessionId;
    this.sessionDate = sessionDate;
    this.timer = timer;
    this.beforeDeload = beforeDeload;
    this.declinedDeload = declinedDeload;
    legacy = false;
    isFinished = fin;
  }

  @override
  Future<void> clearSession() async {
    currentSession = null;
    timer = null;
    beforeDeload = null;
    declinedDeload = false;
    isFinished = false;
  }

  @override
  Future<bool> hasCommittedWorkoutOnDate(String userId, String date) async =>
      committedDates.contains('$userId/$date');

  @override
  Future<bool> isWorkoutSessionCommitted(
          String userId, String sessionId) async =>
      committedSessionIds.contains('$userId/$sessionId');

  @override
  Future<bool> commitWorkoutSession({
    required String userId,
    required String sessionId,
    required String date,
    required List<Exercise> exercises,
    required List<Map<String, dynamic>> weightHistory,
    required List<Map<String, dynamic>> cardioRows,
    required Map<String, double> progressions,
    required bool completeDeload,
    WorkoutTiming? timing,
  }) async {
    final key = '$userId/$sessionId';
    if (committedSessionIds.contains(key)) return false;
    final oldHistory = List<Map<String, dynamic>>.of(savedHistoryData);
    final oldCardio = List<Map<String, dynamic>>.of(savedCardioRows);
    final oldProgressions = Map<String, double>.of(savedProgressions);
    try {
      if (weightHistory.isNotEmpty) await saveWorkoutHistory(weightHistory);
      if (cardioRows.isNotEmpty) await saveCardioHistory(cardioRows);
      for (final entry in progressions.entries) {
        await saveProgression(entry.key, entry.value);
      }
      await saveDayPlan(userId, date, exercises);
      if (completeDeload) {
        await completeDeloadForTest?.call();
        savedDeloadCompletions++;
      }
      committedSessionIds.add(key);
      committedDates.add('$userId/$date');
      savedTiming = timing;
      return true;
    } catch (_) {
      savedHistoryData = oldHistory;
      savedCardioRows = oldCardio;
      savedProgressions = oldProgressions;
      rethrow;
    }
  }

  @override
  Future<void> saveCardioHistory(List<Map<String, dynamic>> rows) async {
    savedCardioRows.addAll(rows);
  }

  @override
  Future<String?> getLastDate() async => lastDate;

  @override
  Future<void> updateLastDate(String date) async => lastDate = date;

  @override
  Future<bool> getIsFinished() async => isFinished;

  @override
  Future<double?> getLatestWeight(String name) async => latestWeights[name];

  @override
  Future<void> saveWorkoutHistory(List<Map<String, dynamic>> data) async {
    savedHistoryData.addAll(data);
  }

  @override
  Future<void> saveProgression(String name, double weight) async {
    savedProgressions[name] = weight;
  }

  @override
  Future<List<Map<String, dynamic>>> getAllHistory() async => history;
}

class _NoopHistoryRepo implements WorkoutHistoryRepository {
  @override
  Future<List<Map<String, dynamic>>> getAllHistory() async => [];

  @override
  Future<void> saveWorkoutHistory(List<Map<String, dynamic>> history) async {}

  @override
  Future<List<Map<String, dynamic>>> getRecentSessionsByExercise(
    String exerciseName,
    int sessionLimit, {
    bool excludeDeload = false,
  }) async =>
      [];

  @override
  Future<List<Map<String, dynamic>>> getRecentSessions(
    int sessionLimit, {
    bool excludeDeload = false,
  }) async =>
      [];

  @override
  Future<List<String>> getDistinctWorkoutSessionDates() async => [];

  @override
  Future<List<Map<String, dynamic>>> getHistoryForDateRange(
    String startDate,
    String endDate,
  ) async =>
      [];

  @override
  Future<List<double>> getWeeklyVolumes(int weekCount) async => [];
}

class _NoopCardioRepo implements CardioHistoryRepository {
  @override
  Future<void> saveCardioHistory(List<Map<String, dynamic>> rows) async {}

  @override
  Future<List<Map<String, dynamic>>> getHistoryForDateRange(
    String startDate,
    String endDate,
  ) async =>
      [];

  @override
  Future<List<double>> getWeeklyCardioLoads(int weekCount) async => [];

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

class _NoopProgressionRepo implements ProgressionRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
