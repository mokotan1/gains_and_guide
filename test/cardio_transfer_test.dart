import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/records/data/cardio_transfer.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  setUp(() async {
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    addTearDown(db.close);
    await db.execute('''CREATE TABLE cardio_history (
      id INTEGER PRIMARY KEY AUTOINCREMENT, user_id TEXT, date TEXT,
      cardio_name TEXT, duration_minutes REAL, distance_km REAL,
      rpe REAL, avg_heart_rate INTEGER, run_json TEXT, run_id TEXT,
      source TEXT, external_id TEXT, started_ms INTEGER,
      workout_session_id TEXT, merged_into INTEGER)''');
  });
  Future<int> add([Map<String, Object?> values = const {}]) =>
      db.insert('cardio_history', {
        'user_id': 'owner',
        'date': '2026-04-04T00:30:00+09:00',
        'cardio_name': '걷기',
        'duration_minutes': 15,
        ...values,
      });

  test('uses local dates, owner and visible sessions only', () async {
    await add();
    await add();
    await add({'user_id': 'other'});
    await add({'user_id': ''});
    await add({'merged_into': 1});
    await add({
      'date': '2026-04-03',
      'cardio_name': 'HealthSync|러닝',
      'distance_km': 2.55,
      'rpe': 6.5,
      'avg_heart_rate': 131,
      'run_id': 'private-run',
      'run_json': '{"course":" 공원 ","points":[{"lat":37}],"note":"private"}',
    });
    final entries = await readCardioEntries(db, 'owner');
    expect(
        entries.map((e) => e.date), ['2026-04-03', '2026-04-04', '2026-04-04']);
    expect(entries.map((e) => e.id).toSet(), hasLength(3));
    expect(entries.first.data, {
      'activity': '러닝',
      'minutes': 15,
      'distance': 2.55,
      'course': '공원',
      'rpe': 6.5,
      'heartRate': 131,
    });
    expect(entries.last.data, {'activity': '걷기', 'minutes': 15});
    await expectLater(readCardioEntries(db, ' '), throwsFormatException);
  });

  test('wearable replacement preserves opaque account-scoped IDs', () async {
    Future<List<String>> refresh(String owner) async {
      await db.delete('cardio_history');
      for (final external in ['private-record', null]) {
        await add({
          'source': 'health',
          'started_ms': 42,
          'external_id': external,
          'user_id': owner
        });
      }
      return (await readCardioEntries(db, owner)).map((e) => e.id).toList();
    }

    final ids = await refresh('owner');
    expect(ids.toSet(), hasLength(2));
    expect(ids, everyElement(matches(r'^[0-9a-f-]{36}$')));
    expect(await refresh('owner'), ids);
    expect(await refresh('other'), everyElement(isNot(isIn(ids))));
  });

  test('keeps valid measures only, rejects invalid days and empty summaries',
      () async {
    await add({'date': '2026-02-29'});
    await add({'cardio_name': 'HealthSync| '});
    await add({'duration_minutes': 1441, 'distance_km': 0});
    await add({
      'duration_minutes': 0,
      'distance_km': 0.001,
      'rpe': 11,
      'avg_heart_rate': 301,
      'run_json': '{bad'
    });
    await add({
      'duration_minutes': 1440,
      'distance_km': 2000,
      'rpe': 1,
      'avg_heart_rate': 300
    });
    final entries = await readCardioEntries(db, 'owner');
    expect(entries.map((e) => e.data), [
      {'activity': '걷기', 'distance': 0.001},
      {
        'activity': '걷기',
        'minutes': 1440,
        'distance': 2000,
        'rpe': 1,
        'heartRate': 300
      },
    ]);
  });
}
