import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/records/data/records_outbox.dart';
import 'package:gains_and_guide/features/records/data/strength_history.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late DatabaseHelper helper;
  late Database db;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    db = await helper.database;
    addTearDown(db.close);
  });

  Map<String, dynamic> row(String day, {int reps = 8, double kg = 0}) =>
      {'date': day, 'name': 'Pushups', 'weight': kg, 'reps': reps};

  Future<bool> commit(String id, List<Map<String, dynamic>> sets,
          {String owner = 'a'}) =>
      helper.commitWorkoutSession(
          userId: owner,
          sessionId: id,
          date: '2026-12-23',
          dayPlanJson: '[]',
          weightHistory: sets,
          cardioRows: [],
          progressions: {},
          completeDeload: false);

  test('returns each owned session once with stable legacy IDs, sync on or off',
      () async {
    const day = '2026-12-23';
    for (final stamp in ['2013-01-02', '2013-01-02T00:12:00+09:00']) {
      await db.insert('workout_history', {...row(stamp), 'user_id': 'a'});
    }
    await commit('first', [row(day), row(day, kg: 2.125)]);
    await commit('second', [row(day)]);
    await commit('other', [row(day)], owner: 'b');
    await db.insert('nutrition_settings', {'user_id': 'a'});

    final result = await strengthHistory(helper, 'a');
    expect(result.map((r) => r['kind']), everyElement('workout'));
    expect(result.map((r) => r['date']), ['2013-01-02', day, day]);
    final legacySets = result.first['data']['sets'] as List;
    expect(legacySets, hasLength(2));
    expect(result.first['id'], 'legacy-${legacySets.first['id']}');
    expect(result.skip(1).map((r) => r['id']), ['first', 'second']);
    expect(result[1]['data']['sets'], hasLength(2));
    expect(await strengthHistory(helper, 'unknown'), isEmpty);

    await RecordsOutbox(helper, 'a', 'account').enable(includeHistory: false);
    expect(await strengthHistory(helper, 'a'), result);
    expect(await db.query('sync_items'), isEmpty);
  });

  test('skips unusable days and incomplete or invalid sessions', () async {
    const day = '2026-12-23';
    await db.insert('workout_history', {...row('2019-02-29'), 'user_id': 'a'});
    await commit('empty', [row(day, reps: 0)]);
    await commit('invalid', [row(day), row(day, kg: -1)]);
    await commit('valid', [row(day)]);
    expect((await strengthHistory(helper, 'a')).single['id'], 'valid');
    await expectLater(strengthHistory(helper, ' '), throwsArgumentError);
  });
}
