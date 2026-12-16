import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../data/routine_repository.dart';
import '../domain/exercise.dart';
import '../domain/routine.dart';
import '../../../core/domain/repositories/cardio_history_repository.dart';
import '../../../core/domain/repositories/progression_repository.dart';
import '../../../core/domain/repositories/workout_history_repository.dart';
import '../../../core/providers/repository_providers.dart';
import '../../../core/auth/user_identity.dart';
import '../../../core/domain/health/workout_timing.dart';

/// One snapshot keeps the chosen load and the original prescription together.
class WorkoutSessionSnapshot {
  final List<Exercise> exercises;
  final List<Exercise>? beforeDeload;
  final bool declinedDeload;
  final bool legacy;
  final String? sessionId;
  final String? sessionDate;
  final WorkoutTimer? timer;

  const WorkoutSessionSnapshot(
    this.exercises, {
    this.beforeDeload,
    this.declinedDeload = false,
    this.legacy = false,
    this.sessionId,
    this.sessionDate,
    this.timer,
  });
}

class WorkoutService {
  final RoutineRepository _repository;
  final WorkoutHistoryRepository _historyRepo;
  final CardioHistoryRepository _cardioHistoryRepo;
  final ProgressionRepository _progressionRepo;
  final String _userId;
  final DateTime Function() _now;

  WorkoutService(
    this._repository,
    this._historyRepo,
    this._cardioHistoryRepo,
    this._progressionRepo, {
    UserIdentity? userIdentity,
    DateTime Function()? now,
  })  : _userId = userIdentity?.userId ?? 'local_device',
        _now = now ?? DateTime.now;

  static const String _sessionKey = 'current_workout_session';
  static const String _lastDateKey = 'last_session_date';
  static const String _routineFlexPromptKey = 'routine_flex_prompt_date';
  String _accountKey(String key) => '${key}_v2_${Uri.encodeComponent(_userId)}';

  // ---------------------------------------------------------------------------
  // Weekly program (SQLite)
  // ---------------------------------------------------------------------------

  Future<Map<int, List<Exercise>>> loadWeeklyProgram() =>
      _repository.getWeeklyProgram();

  Future<void> saveDayPlan(
          String userId, String date, List<Exercise> exercises) =>
      _repository.saveDayPlan(userId, date, exercises);

  Future<List<Exercise>?> loadDayPlan(String userId, String date) =>
      _repository.loadDayPlan(userId, date);

  Future<String?> getDayPlanJson(String userId, String date) =>
      _repository.getDayPlanJson(userId, date);

  Future<int> importDayPlans(String userId, Map<String, List<Exercise>> plans,
          {required Map<String, String?> expectedPlans}) =>
      _repository.importDayPlans(userId, plans, expectedPlans: expectedPlans);

  Future<int> importCalendarWorkouts(
    String userId,
    Map<String, List<Exercise>> planned,
    Map<String, List<Exercise>> completed, {
    required Map<String, String?> expectedPlans,
  }) {
    if (userId != _userId) {
      throw StateError('계정이 바뀌었습니다. 현재 계정에서 다시 확인해 주세요.');
    }
    return _repository.importCalendarWorkouts(userId, planned, completed,
        expectedPlans: expectedPlans);
  }

  Future<void> setMissingStartingWeights(Map<String, double> weights) =>
      _repository.setMissingStartingWeights(weights);

  Future<void> saveWeeklyProgram(Map<int, List<Exercise>> weeklyRoutine) async {
    final now = _now().toString().split(' ')[0];

    final Map<String, List<int>> groupedByExercises = {};
    weeklyRoutine.forEach((day, exercises) {
      final key = exercises.map((e) => e.id).join(',');
      groupedByExercises.putIfAbsent(key, () => []);
      groupedByExercises[key]!.add(day);
    });

    final List<Routine> routines = [];
    int index = 0;
    for (final entry in groupedByExercises.entries) {
      final weekdays = entry.value;
      final exercises = weeklyRoutine[weekdays.first]!;
      final dayLabels = weekdays.map(Routine.weekdayLabel).join('/');

      routines.add(Routine(
        name: 'Routine ${index + 1} ($dayLabels)',
        description: '${exercises.length}개 운동',
        createdAt: now,
        exercises: exercises,
        assignedWeekdays: weekdays,
      ));
      index++;
    }

    await _repository.replaceWeeklyProgram(routines);

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_accountKey(_lastDateKey), now);
  }

  // ---------------------------------------------------------------------------
  // Session management (SharedPreferences - ephemeral data)
  // ---------------------------------------------------------------------------

  Future<WorkoutSessionSnapshot?> loadCurrentSession() async {
    final prefs = await SharedPreferences.getInstance();
    // Global v1 caches have no owner. Keep them untouched for recovery, but never
    // attribute another account's unfinished workout to the current account.
    final savedSession = prefs.getString(_accountKey(_sessionKey));
    if (savedSession != null) {
      List<Exercise> decodeExercises(List<dynamic> rows) => rows
          .map((row) => Exercise.fromJson(row as Map<String, dynamic>))
          .toList();
      final decoded = jsonDecode(savedSession);
      if (decoded is List) {
        return WorkoutSessionSnapshot(decodeExercises(decoded), legacy: true);
      }
      return WorkoutSessionSnapshot(
        decodeExercises(decoded['exercises']),
        beforeDeload: decoded['beforeDeload'] == null
            ? null
            : decodeExercises(decoded['beforeDeload']),
        declinedDeload: decoded['declinedDeload'] == true,
        sessionId: decoded['sessionId'] as String?,
        sessionDate: decoded['sessionDate'] as String?,
        timer: WorkoutTimer.fromJson(decoded['timer']),
      );
    }
    return null;
  }

  Future<void> saveCurrentSession(
    List<Exercise> state,
    bool isFinished, {
    List<Exercise>? beforeDeload,
    bool declinedDeload = false,
    String? sessionId,
    String? sessionDate,
    WorkoutTimer? timer,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setString(
      _accountKey(_sessionKey),
      jsonEncode({
        'exercises': state.map((e) => e.toJson(includePoints: true)).toList(),
        'beforeDeload': beforeDeload,
        'declinedDeload': declinedDeload,
        'sessionId': sessionId,
        'sessionDate': sessionDate,
        if (timer != null) 'timer': timer.toJsonAt(_now()),
      }),
    );
    if (!saved) throw StateError('운동 세션을 보관하지 못했습니다.');
    if (!await prefs.setBool(_accountKey('is_workout_finished'), isFinished)) {
      throw StateError('운동 종료 상태를 보관하지 못했습니다.');
    }
  }

  Future<void> clearSession() async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.remove(_accountKey(_sessionKey))) {
      throw StateError('운동 세션을 정리하지 못했습니다.');
    }
    await prefs.setBool(_accountKey('is_workout_finished'), false);
  }

  Future<String?> getLastDate() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_accountKey(_lastDateKey));
  }

  Future<void> updateLastDate(String date) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_accountKey(_lastDateKey), date);
  }

  Future<bool> getIsFinished() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_accountKey('is_workout_finished')) ?? false;
  }

  // ---------------------------------------------------------------------------
  // Delegated repository calls
  // ---------------------------------------------------------------------------

  Future<bool> hasCommittedWorkoutOnDate(String userId, String date) =>
      _repository.hasCommittedWorkoutOnDate(userId, date);

  Future<bool> isWorkoutSessionCommitted(String userId, String sessionId) =>
      _repository.isWorkoutSessionCommitted(userId, sessionId);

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
  }) =>
      _repository.commitWorkoutSession(
          userId: userId,
          sessionId: sessionId,
          date: date,
          exercises: exercises,
          weightHistory: weightHistory,
          cardioRows: cardioRows,
          progressions: progressions,
          timing: timing,
          completeDeload: completeDeload);

  Future<double?> getLatestWeight(String name) =>
      _progressionRepo.getLatestWeight(name);

  Future<void> saveWorkoutHistory(List<Map<String, dynamic>> historyData) =>
      _historyRepo.saveWorkoutHistory(historyData);

  Future<void> saveCardioHistory(List<Map<String, dynamic>> rows) =>
      _cardioHistoryRepo.saveCardioHistory(rows);

  Future<void> saveProgression(String name, double weight) =>
      _progressionRepo.saveProgression(name, weight);

  Future<List<Map<String, dynamic>>> getAllHistory() =>
      _historyRepo.getAllHistory();

  /// 가장 최근 운동 기록 날짜(로컬 자정 기준). 없으면 null.
  Future<DateTime?> getLatestWorkoutHistoryDate() async {
    final h = await _historyRepo.getAllHistory();
    if (h.isEmpty) return null;
    final raw = h.first['date'];
    if (raw == null) return null;
    final s = raw.toString().trim().split(' ').first;
    if (s.length < 10) return null;
    return DateTime.tryParse(s.substring(0, 10));
  }

  Future<String?> getRoutineFlexPromptDate() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_accountKey(_routineFlexPromptKey));
  }

  Future<void> setRoutineFlexPromptDate(String ymd) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_accountKey(_routineFlexPromptKey), ymd);
  }
}

final workoutServiceProvider = Provider<WorkoutService>((ref) {
  return WorkoutService(
    ref.watch(routineRepositoryProvider),
    ref.watch(workoutHistoryRepositoryProvider),
    ref.watch(cardioHistoryRepositoryProvider),
    ref.watch(progressionRepositoryProvider),
    userIdentity: ref.watch(userIdentityProvider),
  );
});
