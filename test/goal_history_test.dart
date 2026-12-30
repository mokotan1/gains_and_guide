import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/records/data/goal_history.dart';
import 'package:gains_and_guide/features/records/data/local_records.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('only the saved goal for the selected owner is sent', () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    const date = '1970-01-01';
    await db.insert('workout_history', {
      'user_id': 'a',
      'date': date,
      'name': 'Squat',
      'sets': 1,
      'reps': 8,
      'weight': 60,
    });
    await db.insert('nutrition_settings', {
      'user_id': 'a',
      'target_mode': 'fixedPlusExercise',
      'daily_calorie_target': 2300,
      'baseline_activity_factor': 1.3,
      'deficit_kcal': 0,
    });

    final source = await LocalRecords(helper).read('a', date);
    expect(source.map((item) => item['kind']), contains('workout'));
    expect(await goalHistory(helper, 'a'), [
      {
        'kind': 'goal',
        'id': 'goal',
        'date': date,
        'data': {
          'mode': 'fixedPlusExercise',
          'fixed': 2300,
          'factor': 1.3,
          'deficit': 0,
        },
      }
    ]);
    expect(await goalHistory(helper, 'b'), isEmpty);
    await expectLater(goalHistory(helper, ' '), throwsArgumentError);
  });
}
