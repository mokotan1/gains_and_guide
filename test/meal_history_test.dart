import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/records/data/meal_history.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('meal history returns each owned snapshot once and excludes goals',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    await db.insert('nutrition_settings', {'user_id': 'mine'});
    for (final (owner, id, day, quantity) in [
      ('mine', 'c', '2026-03-07', 200),
      ('mine', 'a', '2026-03-01', 100),
      ('mine', 'b', '2026-03-01', 150),
      ('other', 'a', '2026-03-01', 999),
      ('other', 'd', '2026-03-09', 300),
    ]) {
      await db.insert('food_entries', {
        'user_id': owner,
        'id': id,
        'date': day,
        'meal': 'snack',
        'quantity': quantity,
        'food_id': 'barcode:12345678',
        'food_name': '테스트 우유',
        'food_unit': 'ml',
        'food_source': 'test',
        'basis_quantity': 100,
        'basis_calories': 70,
        'nutrients_json': '{"p":5.5}',
      });
    }

    final meals = await mealHistory(helper, 'mine');
    expect(meals.map((m) => m['kind']), everyElement('food'));
    expect(meals.map((m) => m['id']), ['a', 'b', 'c']);
    expect(meals.map((m) => m['date']),
        ['2026-03-01', '2026-03-01', '2026-03-07']);
    expect(meals.map((m) => m['data']['quantity']), [100, 150, 200]);
    final food = meals.first['data']['food'];
    expect(food['barcode'], '12345678');
    expect(food['nutrients']['p'], 5.5);
    expect(await mealHistory(helper, 'unknown'), isEmpty);
    await expectLater(mealHistory(helper, ' '), throwsArgumentError);
  });
}
