import '../auth/user_identity.dart';
import '../database/database_helper.dart';
import '../domain/repositories/workout_history_repository.dart';
import 'workout_remote_sync.dart';

class WorkoutHistoryRepositoryImpl implements WorkoutHistoryRepository {
  final DatabaseHelper _db;
  final UserIdentity? _identity;
  final WorkoutRemoteSync? _remoteSync;

  WorkoutHistoryRepositoryImpl(this._db,
      {UserIdentity? userIdentity, WorkoutRemoteSync? remoteSync})
      : _identity = userIdentity,
        _remoteSync = remoteSync;

  @override
  Future<List<Map<String, dynamic>>> getAllHistory() => _db.getAllHistory();

  @override
  Future<void> saveWorkoutHistory(List<Map<String, dynamic>> history) async {
    final owner = _identity?.userId;
    if (owner == null || owner.trim().isEmpty) {
      return _db.saveWorkoutHistory(history);
    }
    if (history.any((r) => r['user_id'] != null && r['user_id'] != owner)) {
      throw ArgumentError('현재 계정과 다른 근력 기록은 저장할 수 없습니다');
    }
    await _db.saveWorkoutHistory([
      for (final row in history) {...row, 'user_id': owner},
    ]);
    requestWorkoutSync(_remoteSync, owner);
  }

  @override
  Future<List<Map<String, dynamic>>> getRecentSessionsByExercise(
    String exerciseName,
    int sessionLimit, {
    bool excludeDeload = false,
  }) =>
      _db.getRecentSessionsByExercise(
        exerciseName,
        sessionLimit,
        excludeDeload: excludeDeload,
        userId: _identity?.userId,
      );

  @override
  Future<List<Map<String, dynamic>>> getRecentSessions(
    int sessionLimit, {
    bool excludeDeload = false,
  }) =>
      _db.getRecentSessions(sessionLimit,
          excludeDeload: excludeDeload, userId: _identity?.userId);

  @override
  Future<List<String>> getDistinctWorkoutSessionDates() =>
      _db.getDistinctWorkoutSessionDates();

  @override
  Future<List<Map<String, dynamic>>> getHistoryForDateRange(
    String startDate,
    String endDate,
  ) =>
      _db.getHistoryForDateRange(startDate, endDate, userId: _identity?.userId);

  @override
  Future<List<double>> getWeeklyVolumes(int weekCount) =>
      _db.getWeeklyVolumes(weekCount);
}
