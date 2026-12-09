import '../../../core/database/database_helper.dart';
import '../domain/calendar_catalog_matcher.dart';

/// Confirmed vocabulary belongs to the current user, not the whole device.
class CalendarAliasRepository {
  CalendarAliasRepository(this._helper);
  final DatabaseHelper _helper;

  Future<Map<String, String>> getAliases(String userId) async {
    if (userId.trim().isEmpty) throw ArgumentError('사용자 정보가 필요합니다.');
    final rows = await (await _helper.database).query(
      'calendar_exercise_aliases',
      where: 'user_id = ?',
      whereArgs: [userId],
    );
    return {
      for (final row in rows)
        row['alias'] as String:
            '${row['is_cardio'] == 1 ? 'cardio' : 'strength'}:${row['catalog_id']}',
    };
  }

  Future<void> remember(String userId, String alias,
      {required int catalogId, required bool isCardio}) async {
    final normalized = CalendarCatalogMatcher.normalize(alias);
    if (userId.trim().isEmpty ||
        normalized.isEmpty ||
        normalized.length > 200 ||
        catalogId <= 0) {
      throw ArgumentError('확인한 운동 이름과 사용자 정보가 필요합니다.');
    }
    final db = await _helper.database;
    await db.transaction((txn) async {
      final target = await txn.query(
        isCardio ? 'cardio_catalog' : 'exercise_catalog',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [catalogId],
        limit: 1,
      );
      if (target.isEmpty) throw StateError('선택한 운동이 카탈로그에서 변경됐습니다.');
      final values = {'catalog_id': catalogId, 'is_cardio': isCardio ? 1 : 0};
      final changed = await txn.update('calendar_exercise_aliases', values,
          where: 'user_id = ? AND alias = ?', whereArgs: [userId, normalized]);
      if (changed == 0) {
        await txn.insert('calendar_exercise_aliases',
            {'user_id': userId, 'alias': normalized, ...values});
      }
    });
  }
}
