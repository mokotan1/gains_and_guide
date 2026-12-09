import '../database/database_helper.dart';
import '../domain/repositories/deload_repository.dart';
import '../auth/user_identity.dart';

/// DeloadRepository 구현 (DatabaseHelper에만 의존)
class DeloadRepositoryImpl implements DeloadRepository {
  final DatabaseHelper _db;
  final String _userId;

  DeloadRepositoryImpl(this._db, {required UserIdentity userIdentity})
      : _userId = userIdentity.userId;

  @override
  Future<DateTime?> getLastDeloadEndDate() async {
    final record = await _db.getLastCompletedDeloadRecord(userId: _userId);
    if (record == null) return null;
    return DateTime.tryParse(record['end_date'] as String);
  }

  @override
  Future<void> saveDeloadRecord({
    required DateTime startDate,
    required DateTime endDate,
    required String reason,
    required double fatigueScore,
    required int cycleSessions,
  }) async {
    await _db.saveDeloadRecord(
      startDate: startDate.toIso8601String(),
      endDate: endDate.toIso8601String(),
      reason: reason,
      fatigueScore: fatigueScore,
      remainingSessions: cycleSessions,
      userId: _userId,
    );
  }

  @override
  Future<bool> isCurrentlyInDeload() =>
      _db.isCurrentlyInDeload(userId: _userId);

  @override
  Future<void> decrementDeloadSession() =>
      _db.decrementDeloadSession(userId: _userId);

  @override
  Future<void> endActiveDeload() => _db.endActiveDeload(userId: _userId);

  @override
  Future<Map<String, dynamic>?> getActiveDeloadRecord() =>
      _db.getActiveDeloadRecord(userId: _userId);
}
