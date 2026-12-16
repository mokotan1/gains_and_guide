import '../auth/user_identity.dart';
import '../../features/running/data/run_store.dart';
import '../database/database_helper.dart';
import '../domain/repositories/cardio_history_repository.dart';

class CardioHistoryRepositoryImpl implements CardioHistoryRepository {
  final DatabaseHelper _db;
  final UserIdentity _identity;

  CardioHistoryRepositoryImpl(this._db, {required UserIdentity userIdentity})
      : _identity = userIdentity;

  String get _userId {
    final userId = _identity.userId;
    if (userId.trim().isEmpty) throw StateError('사용자 식별 정보가 없습니다');
    return userId;
  }

  @override
  Future<void> saveCardioHistory(List<Map<String, dynamic>> rows) async {
    final userId = _userId;
    if (rows.any((row) => row['user_id'] != null && row['user_id'] != userId)) {
      throw ArgumentError('현재 계정과 다른 유산소 기록은 저장할 수 없습니다');
    }
    await _db.saveCardioHistory([
      for (final row in rows) {...row, 'user_id': userId},
    ]);
  }

  @override
  Future<List<Map<String, dynamic>>> getHistoryForDateRange(
    String startDate,
    String endDate,
  ) async =>
      _db.getCardioHistoryForDateRange(startDate, endDate, userId: _userId);

  @override
  Future<List<double>> getWeeklyCardioLoads(int weekCount) async {
    final userId = _userId;
    final db = await _db.database;
    final now = DateTime.now();
    final loads = <double>[];
    for (var i = 1; i <= weekCount; i++) {
      final end = now.subtract(Duration(days: 7 * i - (7 - now.weekday % 7)));
      final start = end.subtract(const Duration(days: 6));
      final rows = await db.rawQuery('''
        SELECT COALESCE(SUM(
          duration_minutes * (CASE WHEN COALESCE(rpe, 0) < 1 THEN 1.0 ELSE rpe END)
        ), 0) AS load_sum
        FROM cardio_history
        WHERE merged_into IS NULL AND user_id = ? AND SUBSTR(date, 1, 10) >= ? AND SUBSTR(date, 1, 10) <= ?
      ''', [userId, _date(start), _date(end)]);
      loads.add((rows.single['load_sum'] as num?)?.toDouble() ?? 0);
    }
    return loads;
  }

  @override
  Future<void> replaceCardioBySourceInDateRange(
    String userId,
    String startDate,
    String endDate,
    String source,
    List<Map<String, dynamic>> rows,
  ) async {
    final currentUserId = _userId;
    if (userId != currentUserId ||
        rows.any((row) =>
            row['user_id'] != currentUserId || row['source'] != source)) {
      throw ArgumentError('동기화할 계정이나 유산소 기록의 출처가 일치하지 않습니다');
    }
    final db = await _db.database;
    await db.transaction((txn) async {
      await txn.delete('cardio_history',
          where:
              'user_id = ? AND SUBSTR(date, 1, 10) >= ? AND SUBSTR(date, 1, 10) <= ? AND source = ?',
          whereArgs: [currentUserId, startDate, endDate, source]);
      final batch = txn.batch();
      for (final row in rows) {
        batch.insert('cardio_history', row);
      }
      await batch.commit(noResult: true);
      if (source == 'health') {
        await RunStore.reconcile(txn, currentUserId, startDate, endDate);
      }
    });
  }

  @override
  Future<void> updateSyncedAtForExternalIds(
    List<String> externalIds,
    String syncedAtIso,
  ) async {
    final userId = _userId;
    if (externalIds.isEmpty) return;
    final db = await _db.database;
    final batch = db.batch();
    for (final externalId in externalIds) {
      batch.update('cardio_history', {'synced_at': syncedAtIso},
          where: 'user_id = ? AND external_id = ?',
          whereArgs: [userId, externalId]);
    }
    await batch.commit(noResult: true);
  }

  static String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';
}
