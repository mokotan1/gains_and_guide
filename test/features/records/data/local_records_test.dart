import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/domain/health/workout_timing.dart';
import 'package:gains_and_guide/features/home/data/workout_log_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';
import 'package:gains_and_guide/features/records/data/local_records.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gains_and_guide/features/records/data/records_outbox.dart';
import 'package:gains_and_guide/features/records/data/records_api.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show SupabaseClient, AuthClientOptions;

const date = '2026-12-23';
const earlier = '2026-12-22';
const goal = <String, dynamic>{
  'kind': 'goal',
  'id': 'goal',
  'date': '1970-01-01',
  'data': {
    'mode': 'fixedPlusExercise',
    'fixed': 2300,
    'factor': 1.3,
    'deficit': 0
  }
};
const meal = <String, dynamic>{
  'kind': 'food',
  'id': 'm1',
  'date': date,
  'data': {
    'meal': 'snack',
    'quantity': 150,
    'food': {
      'name': '테스트 우유',
      'id': 'barcode:04006381333931',
      'barcode': '4006381333931',
      'source': '직접 입력',
      'custom': true,
      'basis': 100,
      'unit': 'ml',
      'kcal': 70,
      'portion': 200,
      'manufacturer': '테스트',
      'sourceDate': '2026-12-01',
      'nutrients': {
        'na': 0,
        'p': 5.5,
        '_e': {
          'ca': [200, 120, 230, 11, '분류', 'm']
        },
        '_r': {
          'kcal': [0.8, 1.2]
        },
        '_rs': '분류',
      }
    },
  },
};
const set1 = {
  'id': 's1',
  'name': '푸시업',
  'exercise_id': 'Pushups',
  'kg': 0,
  'reps': 12
};
const set2 = {
  'id': 's2',
  'name': '푸시업',
  'exercise_id': 'Pushups',
  'kg': 2.125,
  'reps': 11
};
Map<String, dynamic> workout(String id, List<Object> sets) => {
      'kind': 'workout',
      'date': date,
      'id': id,
      'data': {'started_at': '2026-12-22T23:00:02.123456Z', 'sets': sets}
    };
Map<String, dynamic> cloud(Map<String, dynamic> record) =>
    jsonDecode(jsonEncode({...record, 'version': 1})) as Map<String, dynamic>;

void main() {
  late DatabaseHelper helper;
  late Database db;
  late LocalRecords local;
  late NutritionRepository nutrition;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    db = await helper.database;
    local = LocalRecords(helper);
    nutrition = NutritionRepository(helper);
  });
  tearDown(() => db.close());

  test(
      'queue preserves existing records, retries lost responses, isolates users and protects conflicts',
      () async {
    await local.importRecord('a', cloud(meal));
    final q = RecordsOutbox(helper, 'a', 'one');
    final sent = <String, Transfer>{};
    var calls = 0;
    Future<void> write(Transfer row, int expected) async {
      calls++;
      sent[recordKey(row)] = {...row, 'version': expected + 1};
      if (calls == 1) throw StateError('lost response');
    }

    Future<List<Transfer>> read(String day) async => sent.values.toList();
    Future<void> flush() async {
      await q.flush(active: () => true, read: read, save: write);
    }

    await q.enable(includeHistory: false);
    await flush();
    expect(sent, isEmpty);
    await local.importRecord('a', cloud(goal));
    await expectLater(flush(), throwsStateError);
    await flush();
    expect(calls, 1);
    await q.enable(includeHistory: true);
    await flush();
    expect(calls, 2);
    await db.update('food_entries', {'quantity': 190},
        where: 'id=?', whereArgs: ['m1']);
    await flush();
    expect(sent['food:m1']!['version'], 2);
    sent['food:m1']!['version'] = 3;
    await db.update('food_entries', {'quantity': 210},
        where: 'id=?', whereArgs: ['m1']);
    final result = await q.flush(active: () => true, read: read, save: write);
    expect(result.conflict, date);
    expect(calls, 3);
    expect((await nutrition.getEntries('a', date)).single.quantity, 210);
    await q.disable();
    final b = RecordsOutbox(helper, 'a', 'two');
    await b.enable(includeHistory: false);
    await b.flush(active: () => true, read: read, save: write);
    expect(calls, 3);
    await local.importRecord('b', cloud(meal));
    await b.flush(active: () => true, read: read, save: write);
    expect(calls, 3);
  });

  test('native workout queues atomically and stale account cannot send it',
      () async {
    final q = RecordsOutbox(helper, 'a', 'one');
    await q.enable(includeHistory: false);
    await helper.commitWorkoutSession(
        userId: 'a',
        sessionId: 's',
        date: date,
        dayPlanJson: '[]',
        weightHistory: [
          {'date': date, 'name': 'Squat', 'weight': 60, 'reps': 8, 'sets': 1}
        ],
        cardioRows: [],
        progressions: {},
        completeDeload: false);
    var active = true;
    await q.flush(
        active: () => active,
        read: (day) async {
          active = false;
          return [];
        },
        save: (_, __) async => fail('changed session'));
    var count = 0;
    await q.flush(
        active: () => true,
        read: (_) async => [],
        save: (item, version) async {
          count++;
          expect(item['id'], 's');
          expect(version, 0);
        });
    expect(count, 1);
    await q.flush(
        active: () => true,
        read: (_) async => [],
        save: (_, __) async => fail('duplicate'));
  });

  if (const bool.fromEnvironment('LOCAL_SYNC_TEST')) {
    test('native SQLite to local records API', () async {
      const worker = bool.fromEnvironment('LOCAL_WORKER_TEST');
      expect(localRecordsMode, isTrue);
      expect(recordsUrl,
          worker ? 'http://127.0.0.1:55331' : 'http://127.0.0.1:55321');
      final client = SupabaseClient(recordsUrl, recordsKey,
          authOptions:
              AuthClientOptions(pkceAsyncStorage: RecordsAuthStorage()));
      addTearDown(client.dispose);
      final email = 'sync-${DateTime.now().microsecondsSinceEpoch}@example.com';
      final response =
          await client.auth.signUp(email: email, password: 'Synthetic-Test-8!');
      final pinned = SupabaseClient(recordsUrl, recordsKey,
          accessToken: () async => response.session!.accessToken);
      addTearDown(pinned.dispose);
      final queue = RecordsOutbox(helper, 'a', response.user!.id);
      await queue.enable(includeHistory: false);
      await helper.commitWorkoutSession(
          userId: 'a',
          sessionId: 'app',
          date: date,
          dayPlanJson: '[]',
          weightHistory: [
            {
              'date': date,
              'name': 'Barbell Squat',
              'weight': 60,
              'reps': 8,
              'sets': 1
            }
          ],
          cardioRows: [],
          progressions: {},
          completeDeload: false);
      await local.importRecord('a', cloud(meal));
      await local.importRecord('a', cloud(goal));
      final result = await queue.flush(
          active: () => true,
          read: (d) => readRecords(pinned, d),
          save: (r, v) => sendRecord(pinned, r, v));
      expect(result.conflict, isNull);
      expect(result.pending, 0);
      expect((await readRecords(client, date)).length, 3);
    });
  }

  test(
      'web meal preserves units, zero, estimates and barcode; stale edits cannot overwrite it',
      () async {
    await local.importRecord('a', cloud(meal), expectedLocal: {});
    expect(await local.read('a', date), [meal]);
    expect(await local.read('a', earlier), isEmpty);
    expect(await local.read('b', date), isEmpty);
    final entry = (await nutrition.getEntries('a', date)).single;
    expect(entry.calories, 105);
    expect(entry.food.serving?.quantity, 200);
    expect(entry.nutrientAmount(NutrientId.sodium), 0);
    expect(entry.nutrientAmount(NutrientId.fat), isNull);
    expect(entry.nutrientEstimate(NutrientId.calcium)?.value, 300);
    await local.importRecord('b', cloud(meal));
    final changed = cloud(meal);
    changed['data']['quantity'] = 250;
    await local.importRecord('a', changed, expectedLocal: meal);
    await expectLater(local.importRecord('a', cloud(meal), expectedLocal: meal),
        throwsStateError);
    await expectLater(local.importRecord('a', cloud(meal), expectedLocal: {}),
        throwsStateError);
    await expectLater(
        local.importRecord('a', {...cloud(meal), 'date': earlier}),
        throwsStateError);
    expect((await nutrition.getEntries('a', date)).single.quantity, 250);
    expect(await local.read('b', date), [meal]);
    await nutrition.deleteEntry('a', 'm1');
    expect((await db.query('exchange_food')).single['user_id'], 'b');
  });

  test(
      'exports recovered local nutrients, without unrelated body or user fields',
      () async {
    await nutrition.saveEntry(
        'a',
        FoodEntry(
            id: 'm1',
            date: date,
            meal: 'lunch',
            quantity: 1,
            food: FoodReference.custom(name: '쌀밥', calories: 200)));
    await db.insert('food_nutrient_recovery', {
      'user_id': 'a',
      'entry_id': 'm1',
      'nutrients_json': '{"p":3.5,"na":0}'
    });
    await db.insert('body_composition_measurements',
        {'user_id': 'a', 'date': date, 'weight_kg': 70});
    final snapshot = (await local.read('a', date)).single;
    expect(snapshot.keys, unorderedEquals(['id', 'kind', 'date', 'data']));
    final food = snapshot['data']['food'] as Map;
    expect(food['nutrients'], {'p': 3.5, 'na': 0});
    expect(food['custom'], true);
    expect(food['unit'], '회');
    expect(food.values, isNot(contains(null)));
    await db.insert('daily_metrics', {
      'user_id': 'a',
      'local_date': date,
      'tz': 'Asia/Seoul',
      'food_complete': 1,
    });
    await local.importRecord('a', cloud(snapshot), expectedLocal: snapshot);
    expect((await db.query('food_nutrient_recovery')).length, 1);
    expect((await db.query('daily_metrics')).single['food_complete'], 1);
    expect(await local.read('b', date), isEmpty);
  });

  test(
      'goals are global, owner scoped, and omitted fixed is distinct from zero',
      () async {
    await local.importRecord('a', cloud(goal), expectedLocal: {});
    expect(await local.read('a', date), [goal]);
    expect(await local.read('b', earlier), isEmpty);
    final before = (await local.read('a', earlier)).single;
    final replacement = {
      ...goal,
      'data': {'factor': 1.6, 'mode': 'expenditureMinusDeficit', 'deficit': 250}
    };
    await local.importRecord('a', cloud(replacement), expectedLocal: before);
    expect(
        (await nutrition.getEnergyBudgetSettings('a')).fixedTargetKcal, isNull);
    expect(await local.read('a', date), [replacement]);
    await expectLater(
        local.importRecord('a', cloud(goal), expectedLocal: before),
        throwsStateError);
    final invalid = cloud(goal);
    invalid['data']['fixed'] = 0;
    await expectLater(local.importRecord('a', invalid), throwsFormatException);
    expect(await local.read('a', date), [replacement]);
  });

  test(
      'imported workouts retain exact UTC time, local date and ordinals without modifying plans',
      () async {
    final original = workout('workout1', [set1, set2]);
    await db.insert('workout_day_plans',
        {'user_id': 'a', 'date': date, 'exercises_json': '[]'});
    await local.importRecord('a', cloud(original), expectedLocal: {});
    expect(await local.read('a', date), [original]);
    expect(await local.read('a', earlier), isEmpty);
    expect(await local.read('b', date), isEmpty);
    final log = WorkoutLogRepository(helper);
    final day = await log.getDay('a', date);
    expect(day.strength.map((s) => s['sets']), [1, 2]);
    expect(day.strength.map((s) => s['weight']), [0, 2.125]);
    expect((await log.getDays('b')), isEmpty);
    expect(
        (await db.query('workout_day_plans')).single['exercises_json'], '[]');
    expect(await db.query('progression_history'), isEmpty);
    await expectLater(
        local.importRecord('a', cloud(original)), throwsStateError);
    await expectLater(local.importRecord('b', cloud(original)),
        throwsA(isA<DatabaseException>()));
    expect((await db.query('workout_history')).length, 2);
    expect((await db.query('workout_session_commits')).length, 1);
  });

  test(
      'invalid late set, repeated set ID and injected owner roll back atomically',
      () async {
    for (final bad in [
      {'reps': 0},
      {'kg': -1},
      {'kg': 0.0001},
      {'user_id': 'b'}
    ]) {
      final record = workout('bad', [
        set1,
        {...set2, ...bad}
      ]);
      await expectLater(
          local.importRecord('a', cloud(record)), throwsFormatException);
    }
    await expectLater(
        local.importRecord('a', cloud(workout('bad', [set1, set1]))),
        throwsA(isA<DatabaseException>()));
    await expectLater(local.importRecord('a', {...cloud(meal), 'user_id': 'b'}),
        throwsFormatException);
    await expectLater(
        local.importRecord(' ', cloud(meal)), throwsArgumentError);
    await expectLater(local.read('a', '2026-02-30'), throwsArgumentError);
    expect(await db.query('workout_history'), isEmpty);
    expect(await db.query('set_timing'), isEmpty);
    expect(await db.query('workout_session_commits'), isEmpty);
    expect(await local.read('a', date), isEmpty);
  });

  test(
      'native sessions and legacy sets stay distinct and anonymous rows are not sent',
      () async {
    final start = DateTime.utc(2026, 12, 23, 8);
    const row = {
      'date': date,
      'name': 'Barbell Squat',
      'weight': 60.5,
      'reps': 8,
      'sets': 1
    };
    await helper.commitWorkoutSession(
        userId: 'a',
        sessionId: 'session',
        date: date,
        dayPlanJson: '[]',
        weightHistory: [row],
        cardioRows: [],
        progressions: {},
        completeDeload: false,
        timing: WorkoutTiming(
            start: start,
            end: start.add(const Duration(minutes: 20)),
            elapsedSeconds: 1200));
    await helper.saveWorkoutHistory([
      row,
      {...row, 'user_id': 'b'},
      {...row, 'user_id': 'a'},
      {...row, 'user_id': 'a', 'sets': 2},
      {...row, 'user_id': 'a', 'reps': 0},
      {...row, 'user_id': 'a', 'date': earlier},
    ]);
    final snapshot = await local.read('a', date);
    expect(snapshot.length, 2);
    expect(snapshot.first['id'], 'session');
    expect(snapshot.first['data']['started_at'], start.toIso8601String());
    expect(
        snapshot.first['data']['sets'].single['exercise_id'], 'Barbell Squat');
    expect(snapshot.last['data']['sets'].length, 2);
    await expectLater(
        local.importRecord('a', cloud(workout(snapshot.last['id'], [set1]))),
        throwsStateError);
    expect(await local.read('a', date), snapshot);
    expect((await local.read('b', date)).length, 1);
  });
}
