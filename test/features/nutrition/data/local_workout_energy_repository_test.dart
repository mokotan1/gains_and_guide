import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/nutrition/data/local_workout_energy_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('untimed strength counts performed sets for one owner and day',
      () async {
    const date = '2026-12-08';
    const owner = 'member';
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final repo = LocalWorkoutEnergyRepository(helper);

    Future<void> addSet(String user, String day, int set,
        {int reps = 5, int? rpe, int? failed}) async {
      await db.insert('workout_history', {
        'name': 'squat',
        'sets': set,
        'reps': reps,
        'rpe': rpe,
        'is_failed': failed,
        'user_id': user,
        'date': day,
      });
    }

    await addSet(owner, '$date 09:00:00', 9, failed: 1);
    await addSet('another-member', date, 1, rpe: 10);
    await addSet(owner, '2026-12-07', 1, rpe: 10);
    await addSet(owner, date, 10, reps: 0, rpe: 10, failed: 1);

    final single = await repo.estimate(owner, date, 84);
    expect(single.app.strengthMinutes, 10);
    expect(single.app.strengthMinutesEstimated, isTrue);
    expect(single.app.strengthMet, 3.5);
    expect(single.app.strengthKcal, 35);
    expect(single.windows, isEmpty);

    for (var set = 1; set <= 40; set++) {
      await addSet(owner, date, set, rpe: 1);
    }
    final long = await repo.estimate(owner, date, 84);
    expect(long.app.strengthMinutes, 120);
    expect(long.app.strengthMet, 3.5);
    expect(long.app.strengthKcal, 420);
  });
}
