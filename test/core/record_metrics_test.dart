import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/database/record_metrics.dart';
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  const date = '2026-01-02';
  const tz = 'Asia/Seoul';
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  late Database db;
  late DatabaseHelper helper;
  late RecordMetrics store;
  setUp(() async {
    helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    db = await helper.database;
    store = RecordMetrics(db);
    addTearDown(db.close);
  });
  test(
      'day replacement isolates users, validates values and rejects stale edits',
      () async {
    expect(
        await store.saveDay('a', date, tz,
            expectedVersion: 0, waterMl: 0, foodComplete: false),
        1);
    await store.saveDay('b', date, tz, expectedVersion: 0, sleepMinutes: 415);
    await expectLater(
        store.saveDay('a', date, tz, expectedVersion: 0), throwsStateError);
    await expectLater(
        store.saveDay('a', date, tz, expectedVersion: 1, sleepMinutes: 1441),
        throwsA(isA<DatabaseException>()));
    await expectLater(store.saveDay('a', '2026-02-30', tz, expectedVersion: 1),
        throwsArgumentError);
    final rows = await db.query('daily_metrics', orderBy: 'user_id');
    expect(rows.first['water_ml'], 0);
    expect(rows.first['food_complete'], 0);
    expect(rows.last['water_ml'], isNull);
    expect(rows.last['sleep_minutes'], 415);
    expect(
        await store.saveDay('a', date, tz, expectedVersion: 1, fatigue: 0), 2);
    await expectLater(
        store.saveDay('a', date, tz, expectedVersion: 1), throwsStateError);
  });
  test(
      'activity snapshots preserve actual zero, reject stale, failed or future reads',
      () async {
    final now = DateTime(2026, 1, 2, 19);
    final win = DiaryEnergyWindow.forDate(now, now: now);
    await store.capture(
        'a', win, const DiaryHealthDay(steps: 0, deviceActiveKcal: 40), now);
    await store.capture('a', win, const DiaryHealthDay(steps: 8),
        now.subtract(const Duration(minutes: 1)));
    await store.capture(
        'a', win, const DiaryHealthDay(steps: 1, stepsReadFailed: true), now);
    await store.capture(
        'a',
        DiaryEnergyWindow.forDate(DateTime(2026, 1, 3), now: now),
        const DiaryHealthDay(steps: 10),
        now);
    final r = (await db.query('daily_activity')).single;
    expect(r['steps'], 0);
    expect(r['day_closed'], 0);
    expect(r['active_kcal'], 40);
    expect(r['total_kcal'], isNull);
  });
  test('set IDs survive migration and timing is only attached to owned rows',
      () async {
    await db.insert('workout_history', {'date': date});
    final ex =
        Exercise.initial(id: 'x', name: 'lift', sets: 1, reps: 2, weight: 20)
            .copyWith(setStatus: [true], setEndedMs: [1234]);
    expect(Exercise.fromJson(ex.toJson()).setEndedMs, [1234]);
    expect(ex.copyWith(setStatus: [false]).setEndedMs, [null]);
    await helper.commitWorkoutSession(
        userId: 'a',
        sessionId: 's',
        date: date,
        dayPlanJson: '[]',
        weightHistory: [
          {'name': 'lift', 'sets': 1, 'date': date, '_ended_ms': 1234}
        ],
        cardioRows: [],
        progressions: {},
        completeDeload: false);
    final r = (await db.query('set_timing')).single;
    expect(r['ended_ms'], 1234);
    expect(r['session_id'], 's');
    expect(r['rest_seconds'], isNull);
    expect(
        r['set_id'],
        matches(RegExp(
            r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$')));
    await db.transaction(RecordMetrics.migrate);
    expect((await db.query('set_timing')).single, r);
    await db.delete('workout_history');
    expect(await db.query('set_timing'), isEmpty);
  });
  test(
      'only exact catalog matches fill blank snapshots; editing invalidates derived data',
      () async {
    final cat = await openDatabase(inMemoryDatabasePath, singleInstance: false);
    addTearDown(cat.close);
    await cat.execute(
        "create table foods(code text,name text,unit text,basis real,kcal real,source_date text,nutrients text)");
    await cat.insert('foods', {
      'code': 'abc',
      'name': 'test',
      'unit': 'g',
      'basis': 100,
      'kcal': 25,
      'source_date': '2026-01-01',
      'nutrients': jsonEncode({'p': 5, 'f': 0})
    });
    for (final user in ['a', 'b', 'c']) {
      await db.insert('food_entries', {
        'id': '1',
        'user_id': user,
        'date': date,
        'meal': 'lunch',
        'quantity': 50,
        'food_name': 'test',
        'food_id': 'mfds:abc',
        'food_unit': 'g',
        'basis_quantity': 100,
        'basis_calories': user == 'b' ? 35 : 25,
        'food_source': '식품의약품안전처 식품영양성분DB',
        'nutrients_json': user == 'c' ? '{"p":0}' : null
      });
    }
    final original = await db.query('food_entries');
    await store.saveDay('a', date, tz, expectedVersion: 0, foodComplete: true);
    expect(await store.recoverFromCatalog(cat), 1);
    expect(await store.recoverFromCatalog(cat), 0);
    expect(await db.query('food_entries'), original);
    final resolved =
        (await NutritionRepository(helper).getEntries('a', date)).single;
    expect(resolved.recoveredNutrients!.perBasis[NutrientId.protein], 5);
    expect(resolved.food.nutrients.isEmpty, true);
    await db.update('food_entries', {'food_name': 'other'},
        where: 'user_id=?', whereArgs: ['a']);
    expect(await db.query('food_nutrient_recovery'), isEmpty);
    expect((await db.query('daily_metrics')).single['food_complete'], isNull);
  });

  // Only a private scratch copy is accepted. Never run this on the input file.
  final source = Platform.environment['GG_SNAPSHOT'];
  if (source != null) {
    test('rehearse migration on a private v31 copy', () async {
      final dir = await Directory.systemTemp.createTemp('gg-records-');
      addTearDown(() => dir.delete(recursive: true));
      final file = await File(source).copy('${dir.path}/copy.db');
      final old = await openReadOnlyDatabase(file.path);
      const tables = [
        'workout_history',
        'cardio_history',
        'food_entries',
        'body_composition_measurements'
      ];
      final before = {
        for (final t in tables) t: await old.query(t, orderBy: 'rowid')
      };
      await old.close();
      final actual =
          await (await DatabaseHelper.openForTesting(file.path)).database;
      addTearDown(actual.close);
      final cat = await openReadOnlyDatabase(
          File('build/mfds-public.sqlite').absolute.path);
      addTearDown(cat.close);
      final recovered = await RecordMetrics(actual).recoverFromCatalog(cat);
      expect(await RecordMetrics(actual).recoverFromCatalog(cat), 0);
      for (final t in tables) {
        expect(
            jsonEncode(await actual.query(t, orderBy: 'rowid')) ==
                jsonEncode(before[t]),
            true,
            reason: t);
      }
      expect(await actual.rawQuery('PRAGMA foreign_key_check'), isEmpty);
      expect(
          (await actual.rawQuery('PRAGMA integrity_check')).single.values.first,
          'ok');
      final sets = await actual.query('set_timing', columns: ['history_id']);
      final walks =
          await actual.query('review_walking_distance', columns: ['id']);
      // ignore: avoid_print
      print(
          'preserved originals; recovered=$recovered, keyed=${sets.length}, review=${walks.length}');
    });
  }
}
