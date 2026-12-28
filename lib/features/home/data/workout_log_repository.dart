import '../../../core/database/database_helper.dart';

typedef WorkoutDaySummary = ({
  String date,
  int strengthSets,
  double cardioMinutes,
  int cardioSessions,
});

typedef WorkoutDayDetails = ({
  List<Map<String, dynamic>> strength,
  List<Map<String, dynamic>> cardio,
});

class WorkoutLogRepository {
  const WorkoutLogRepository(this._helper);

  final DatabaseHelper _helper;

  // Pre-v23 sets have no owner and stay visible only in the local log.
  // The exchange adapter always requires an exact, non-empty owner.
  static const _visibleStrength =
      "(user_id = ? OR user_id IS NULL OR trim(user_id) = '')";

  Future<List<WorkoutDaySummary>> getDays(String userId) async {
    final db = await _helper.database;
    // 근력 기록 한 행은 완료한 한 세트다. sets 열에는 세트 순번이 들어간다.
    final rows = await db.rawQuery('''
      SELECT day, SUM(strength_sets) AS strength_sets,
             SUM(cardio_minutes) AS cardio_minutes, SUM(cardio_sessions) AS cardio_sessions
      FROM (
        SELECT SUBSTR(date, 1, 10) AS day, COUNT(*) AS strength_sets,
               0 AS cardio_minutes, 0 AS cardio_sessions
        FROM workout_history WHERE $_visibleStrength AND LENGTH(date) >= 10 GROUP BY day
        UNION ALL
        SELECT SUBSTR(date, 1, 10) AS day, 0, SUM(duration_minutes), COUNT(*)
        FROM cardio_history WHERE merged_into IS NULL AND user_id = ? AND LENGTH(date) >= 10 GROUP BY day
      )
      GROUP BY day ORDER BY day DESC
    ''', [userId, userId]);

    return [
      for (final row in rows)
        (
          date: row['day'] as String,
          strengthSets: row['strength_sets'] as int,
          cardioMinutes: (row['cardio_minutes'] as num).toDouble(),
          cardioSessions: row['cardio_sessions'] as int,
        ),
    ];
  }

  Future<WorkoutDayDetails> getDay(String userId, String date) async {
    final db = await _helper.database;
    final strength = await db.query('workout_history',
        where: '$_visibleStrength AND substr(date, 1, 10) = ?',
        whereArgs: [userId, date],
        orderBy: 'date, id');
    final cardio =
        await _helper.getCardioHistoryForDateRange(date, date, userId: userId);
    return (strength: strength, cardio: cardio);
  }
}
