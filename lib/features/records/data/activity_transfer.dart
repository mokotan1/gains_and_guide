import 'package:gains_and_guide/core/constants/cardio_source.dart';
import 'package:gains_and_guide/core/constants/health_sync_constants.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:sqflite/sqflite.dart';

/// One sparse web Activity per local day. A recorded zero differs from a
/// missing field. Only the projections below can enter the transfer.
Future<List<({String date, Map<String, Object> data})>> readActivityEntries(
    DatabaseExecutor db, String owner) async {
  if (owner.trim().isEmpty) throw ArgumentError('기기 사용자를 확인해 주세요.');
  final tables = (await db.rawQuery("""
    SELECT name FROM sqlite_master WHERE type='table'
    AND name IN ('daily_metrics','daily_activity','cardio_history')
  """)).map((row) => row['name']).toSet();
  final days = <String, Map<String, Object>>{};
  void add(Map<String, Object?> row, String key, int max,
      {bool integer = false}) {
    final value = row[key];
    final date = row['local_date'];
    if (date is! String ||
        value is! num ||
        !value.isFinite ||
        value < 0 ||
        value > max ||
        (integer && value % 1 != 0) ||
        (key == 'fastingWeight' && value == 0)) {
      return;
    }
    if (!days.containsKey(date)) {
      try {
        validateNutritionDate(date);
      } on ArgumentError {
        return;
      }
    }
    (days[date] ??= {})[key] = integer ? value.toInt() : value;
  }

  if (tables.contains('daily_metrics')) {
    final rows = await db.rawQuery('''
      SELECT local_date, fasting_weight_kg AS fastingWeight,
        sleep_minutes AS sleep, water_ml AS water, caffeine_mg AS caffeine,
        alcohol_g AS alcohol, fatigue, soreness
      FROM daily_metrics WHERE user_id=?
    ''', [owner]);
    for (final row in rows) {
      add(row, 'fastingWeight', 1000);
      add(row, 'sleep', 1440, integer: true);
      add(row, 'water', 100000, integer: true);
      add(row, 'caffeine', 100000);
      add(row, 'alcohol', 10000);
      add(row, 'fatigue', 10, integer: true);
      add(row, 'soreness', 10, integer: true);
    }
  }
  if (tables.contains('daily_activity')) {
    final rows = await db.rawQuery('''
      SELECT local_date, steps, active_kcal AS life
      FROM daily_activity WHERE user_id=?
    ''', [owner]);
    for (final row in rows) {
      add(row, 'steps', 2147483647, integer: true);
      add(row, 'life', 1000000);
    }
  }
  if (tables.contains('cardio_history')) {
    final rows = await db.rawQuery('''
      SELECT substr(date,1,10) AS local_date, sum(calories) AS exercise
      FROM cardio_history WHERE user_id=? AND source=? AND merged_into IS NULL
        AND cardio_name NOT LIKE ? AND duration_minutes>0
        AND typeof(calories) IN ('integer','real') AND calories BETWEEN 0 AND 1000000
      GROUP BY substr(date,1,10)
    ''', [owner, kCardioSourceManual, '$kHealthSyncCardioPrefix%']);
    for (final row in rows) {
      add(row, 'exercise', 1000000);
    }
  }
  // The web adds life and exercise. Treat measured active energy as inclusive
  // of logged cardio, never as resting-inclusive total energy.
  for (final data in days.values) {
    final active = data['life'];
    final exercise = data['exercise'];
    if (active is num && exercise is num) {
      data['life'] = (active - exercise).clamp(0, active);
    }
  }
  return [
    for (final date in days.keys.toList()..sort())
      (date: date, data: days[date]!),
  ];
}
