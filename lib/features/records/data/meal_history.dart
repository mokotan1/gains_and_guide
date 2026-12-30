import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/records/data/local_records.dart';
import 'package:gains_and_guide/features/records/data/records_api.dart'
    show Transfer;

/// Uses the same resolved meal snapshots as the daily records exchange.
Future<List<Transfer>> mealHistory(DatabaseHelper helper, String owner) async {
  if (owner.trim().isEmpty) throw ArgumentError('기기 사용자를 확인해 주세요.');
  final db = await helper.database;
  final days = await db.query(
    'food_entries',
    distinct: true,
    columns: ['date'],
    where: 'user_id = ?',
    whereArgs: [owner],
    orderBy: 'date',
  );
  final local = LocalRecords(helper);
  final meals = <Transfer>[];
  for (final day in days) {
    final records = await local.read(owner, day['date'] as String);
    meals.addAll(records.where((row) => row['kind'] == 'food'));
  }
  return meals;
}
