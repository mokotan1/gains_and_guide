import '../../../core/database/database_helper.dart';
import 'local_records.dart';
import 'records_api.dart' show Transfer;

/// Read the full local history independently of the automatic sync queue.
Future<List<Transfer>> strengthHistory(
    DatabaseHelper helper, String owner) async {
  if (owner.trim().isEmpty) throw ArgumentError('기기 사용자를 확인해 주세요.');
  final db = await helper.database;
  final days = await db.rawQuery('''
    SELECT DISTINCT substr(date, 1, 10) AS day
    FROM workout_history WHERE user_id = ? ORDER BY day
  ''', [owner]);
  final records = LocalRecords(helper);
  final sessions = <String, Transfer>{};
  for (final row in days) {
    final day = row['day'];
    if (day is! String || day.length != 10) continue;
    final date = DateTime.tryParse('${day}T00:00:00Z');
    if (date == null ||
        date.year < 1 ||
        !date.toIso8601String().startsWith(day)) {
      continue;
    }
    // LocalRecords preserves native session IDs and groups pre-v31 sets by day.
    for (final item in await records.read(owner, day)) {
      if (item['kind'] != 'workout' || !_validWorkout(item)) continue;
      sessions.putIfAbsent(item['id'] as String, () => item);
    }
  }
  return sessions.values.toList();
}

// Keep the entire session intact. One invalid set must not turn into a
// permanently incomplete workout under the same immutable server ID.
bool _validWorkout(Transfer item) {
  bool text(Object? value, int limit) =>
      value is String &&
      value.trim().isNotEmpty &&
      value.runes.length <= limit &&
      !value.contains('\x00');

  final sets = item['data']['sets'] as List;
  if (!text(item['id'], 128) || sets.isEmpty || sets.length > 500) return false;
  for (final set in sets) {
    final kg = set['kg'], reps = set['reps'];
    if (!text(set['id'], 128) ||
        !text(set['exercise_id'], 256) ||
        !text(set['name'], 256) ||
        kg is! num ||
        !kg.isFinite ||
        kg < 0 ||
        kg > 9999.999 ||
        double.parse(kg.toStringAsFixed(3)) != kg ||
        reps is! int ||
        reps < 1 ||
        reps > 9999) {
      return false;
    }
  }
  return true;
}
