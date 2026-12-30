import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/records/data/health_auto.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

void main() {
  late Database db;
  late List<Map<String, dynamic>> calls;
  late bool active;

  setUp(() async {
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    addTearDown(db.close);
    await db.execute('''CREATE TABLE body_composition_measurements (
      user_id TEXT, date TEXT, weight_kg REAL, muscle_kg REAL, kind TEXT,
      value REAL, height_cm REAL, age_years INTEGER, equation_sex TEXT,
      PRIMARY KEY(user_id,date))''');
    await db.execute('''CREATE TABLE cardio_history (
      id INTEGER PRIMARY KEY, user_id TEXT, date TEXT, cardio_name TEXT,
      duration_minutes REAL, distance_km REAL, rpe REAL, avg_heart_rate INTEGER,
      run_json TEXT, run_id TEXT, source TEXT, external_id TEXT, started_ms INTEGER,
      workout_session_id TEXT, merged_into INTEGER, calories REAL)''');
    await db.execute('''CREATE TABLE daily_activity (
      user_id TEXT, local_date TEXT, steps INTEGER, active_kcal REAL)''');
    calls = [];
    active = true;
  });

  Future<int> add(int day, {String owner = 'local'}) =>
      db.insert('daily_activity', {
        'user_id': owner,
        'local_date': '2026-06-${day.toString().padLeft(2, '0')}',
        'steps': 12345,
      });
  Future<int> change(int steps) =>
      db.update('daily_activity', {'steps': steps});
  Future<({int saved, int skipped, int pending})> tick({
    String owner = 'local',
    String account = 'account-a',
    Future<dynamic> Function(Map<String, dynamic>)? respond,
  }) =>
      syncHealthAuto(db, owner, account,
          current: () => active,
          save: (params) async {
            final input = params['p_input'] as Map<String, dynamic>;
            calls.add(input);
            if (respond != null) return respond(input);
            return {'version': (input['expected_version'] as int) + 1};
          });

  test(
      'projects all three kinds, skips malformed body rows and stores only receipts',
      () async {
    await add(1);
    await add(2, owner: 'other');
    await db.execute("""INSERT INTO body_composition_measurements
      (user_id,date,weight_kg) VALUES
      ('local','2026-05-99',65), ('local','2026-06-01',72)""");
    await db.execute("""INSERT INTO cardio_history
      (user_id,date,cardio_name,duration_minutes,run_json) VALUES
      ('local','2026-06-01','test-walk',20,'{"points":[{"lat":34}]}')""");
    expect(await tick(), (saved: 3, skipped: 1, pending: 0));
    expect(calls.map((e) => e['kind']), ['body', 'activity', 'cardio']);
    expect(calls.first['data'], {'kind': 'weightOnly', 'weight': 72});
    expect(calls[1]['id'], '2026-06-01');
    expect(calls.last['id'], matches(r'^[0-9a-f-]{36}$'));
    expect(calls.last['data'], {'activity': 'test-walk', 'minutes': 20});
    for (final row in calls) {
      expect(row['account_id'], 'account-a');
      expect(row['date'], '2026-06-01');
      expect(row['consent'], isTrue);
      expect(row['expected_version'], 0);
    }
    final rows = await db.query('health_sync_receipts');
    expect(rows, hasLength(3));
    for (final row in rows) {
      expect(row.keys,
          unorderedEquals(['scope', 'receipt', 'fingerprint', 'version']));
      for (final key in ['scope', 'receipt', 'fingerprint']) {
        expect(row[key], matches(r'^[0-9a-f-]{36}$'));
      }
    }
  });

  test('only local changes use the last confirmed version for that link',
      () async {
    await add(1);
    await add(1, owner: 'other');
    await tick();
    expect(await tick(), (saved: 0, skipped: 0, pending: 0));
    await change(42);
    await tick();
    await tick(account: 'account-b');
    await tick(owner: 'other');
    await change(12345);
    await tick();
    expect(calls.map((e) => e['expected_version']), [0, 1, 0, 0, 2]);
  });

  test('erased, conflicting and invalid content stays skipped even after edits',
      () async {
    for (int i = 1; i <= 4; i++) {
      await add(i);
    }
    final result = await tick(respond: (row) async {
      if (calls.length == 4) return {'version': 1};
      throw PostgrestException(
          message: 'rejected',
          code: ['PT409', '22023', 'PT400'][calls.length - 1]);
    });
    expect(result, (saved: 1, skipped: 3, pending: 0));
    await tick();
    expect(calls, hasLength(4));
    await change(20);
    await tick();
    expect(calls.skip(4).map((e) => e['expected_version']), [0, 0, 0, 1]);
    await change(12345);
    expect((await tick()).saved, 1);
    expect(calls.last['expected_version'], 2);
  });

  test('limits attempts, including conflicts, and drains remaining changes',
      () async {
    for (int i = 1; i <= 18; i++) {
      await add(i);
    }
    expect(
        await tick(respond: (_) async {
          throw const PostgrestException(
              message: 'record_erased', code: 'PT409');
        }),
        (saved: 0, skipped: 16, pending: 2));
    expect(calls, hasLength(16));
    expect(await tick(), (saved: 2, skipped: 0, pending: 0));
    expect(calls, hasLength(18));
  });

  test('changing links or revoking consent stops in-flight processing',
      () async {
    await add(1);
    await add(2);
    await expectLater(tick(respond: (_) async {
      active = false;
      return {'version': 1};
    }), throwsStateError);
    await expectLater(tick(), throwsStateError);
    expect(calls, hasLength(1));
    expect(await db.query('health_sync_receipts'), isEmpty);
  });

  test('malformed responses and auth errors never advance the receipt',
      () async {
    await add(1);
    await expectLater(tick(owner: ' '), throwsFormatException);
    await expectLater(tick(account: ''), throwsFormatException);
    await expectLater(
        tick(respond: (_) async => {'version': 2}), throwsFormatException);
    await expectLater(tick(respond: (_) async {
      throw const PostgrestException(message: 'denied', code: '42501');
    }), throwsA(isA<PostgrestException>()));
    expect((await tick()).saved, 1);
    expect(calls.map((e) => e['expected_version']), [0, 0, 0]);
  });
}
