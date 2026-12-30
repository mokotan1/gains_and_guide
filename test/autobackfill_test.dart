import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/records/data/local_records.dart';
import 'package:gains_and_guide/features/records/data/records_api.dart';
import 'package:gains_and_guide/features/records/data/records_outbox.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  const day = '2026-12-23';
  late DatabaseHelper helper;
  late Database db;
  late RecordsOutbox queue;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    db = await helper.database;
    addTearDown(db.close);
    queue = RecordsOutbox(helper, 'a', 'account');
  });

  Future<int> addSet(String date, {String owner = 'a', int reps = 8}) =>
      db.insert('workout_history', {
        'user_id': owner,
        'date': date,
        'name': 'Pushups',
        'weight': 0,
        'reps': reps,
      });

  test('linked empty queue backfills each readable session exactly once',
      () async {
    await addSet('2019-02-29');
    await addSet(day, owner: 'b');
    await addSet(day, reps: 0);
    await addSet(day);
    final second = await addSet('${day}T20:00:00+09:00');
    await db.update('set_timing', {'session_id': ' \t '},
        where: 'history_id=?', whereArgs: [second]);
    for (final id in ['session', ' session ']) {
      await helper.commitWorkoutSession(
          userId: 'a',
          sessionId: id,
          date: day,
          dayPlanJson: '[]',
          weightHistory: [
            {'date': day, 'name': 'Squat', 'weight': 60, 'reps': 8, 'sets': 1}
          ],
          cardioRows: [],
          progressions: {},
          completeDeload: false);
    }
    await queue.enable(includeHistory: false);
    expect(await queue.linked(), isTrue);
    expect(await db.query('sync_items'), isEmpty);
    final expected = await LocalRecords(helper).read('a', day);
    expect(expected, hasLength(3));
    expect(expected.first['data']['sets'], hasLength(2));
    await queue.enable(includeHistory: true);
    await queue.enable(includeHistory: true);
    expect(await db.query('sync_items'), hasLength(3));
    final sent = <Transfer>[];
    await queue.flush(
        active: () => true,
        read: (date) async {
          expect(date, day);
          return [];
        },
        save: (item, version) async {
          expect(version, 0);
          sent.add(item);
        });
    expect(sent, unorderedEquals(expected));
    await queue.enable(includeHistory: true);
    await queue.flush(
        active: () => true,
        read: (_) async => fail('already acknowledged'),
        save: (_, __) async => fail('duplicate'));
  });

  test('rescanning keeps confirmed versions, conflicts and pending revisions',
      () async {
    await db.insert('nutrition_settings', {'user_id': 'a'});
    await NutritionRepository(helper).saveEntry(
        'a',
        FoodEntry(
            id: 'meal',
            date: day,
            meal: 'lunch',
            quantity: 1,
            food: FoodReference.custom(name: 'Rice', calories: 200)));
    await addSet(day);
    await queue.enable(includeHistory: true);
    final remote = await LocalRecords(helper).read('a', day);
    await queue.flush(
        active: () => true,
        read: (_) async => [
              for (final item in remote)
                {
                  ...item,
                  'version': 4,
                  if (item['kind'] == 'workout') 'data': {}
                }
            ],
        save: (_, __) async => fail('would overwrite existing data'));
    await db.update('food_entries', {'quantity': 2},
        where: 'user_id=? AND id=?', whereArgs: ['a', 'meal']);
    final before = await db.query('sync_items', orderBy: 'kind');
    expect(before.map((row) => row['state']), ['pending', 'done', 'conflict']);
    expect(before.map((row) => row['confirmed']), [4, 4, 0]);
    expect(before.first['revision'], 2);
    await queue.enable(includeHistory: true);
    expect(await db.query('sync_items', orderBy: 'kind'), before);
  });

  test('an invalid day left by an old queue cannot block valid history',
      () async {
    await addSet(day);
    await queue.enable(includeHistory: true);
    await db.insert('sync_items', {
      'owner': 'a',
      'account': 'account',
      'kind': 'workout',
      'item': 'old',
      'day': '2027-02-29',
    });
    var uploads = 0;
    final result = await queue.flush(
        active: () => true,
        read: (date) async {
          expect(date, day);
          return [];
        },
        save: (_, __) async {
          uploads++;
        });
    expect(uploads, 1);
    expect(result, (pending: 0, conflict: '2027-02-29'));
    expect(await db.query('sync_items'), hasLength(2));
  });
}
