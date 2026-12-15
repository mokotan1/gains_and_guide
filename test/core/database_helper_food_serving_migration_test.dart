import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('version 21 food records survive addition of optional serving data',
      () async {
    final directory = await Directory.systemTemp.createTemp('food-serving-');
    final path = '${directory.path}/legacy.db';
    addTearDown(() async {
      await deleteDatabase(path);
      await directory.delete();
    });
    final old = await openDatabase(path, version: 21, onCreate: (db, _) async {
      await db.execute('''CREATE TABLE food_entries (
        user_id TEXT NOT NULL, id TEXT NOT NULL, date TEXT NOT NULL,
        meal TEXT NOT NULL, quantity REAL NOT NULL,
        food_id TEXT NOT NULL, food_name TEXT NOT NULL, food_unit TEXT NOT NULL,
        food_source TEXT NOT NULL, basis_quantity REAL NOT NULL,
        basis_calories REAL NOT NULL, manufacturer TEXT, source_date TEXT,
        PRIMARY KEY(user_id, id))''');
      await db.insert('food_entries', {
        'user_id': 'existing-owner',
        'id': 'meal-1',
        'date': '2026-12-07',
        'meal': 'lunch',
        'quantity': 250.0,
        'food_id': 'mfds:fixture',
        'food_name': '기존 음식',
        'food_unit': 'g',
        'food_source': '식약처',
        'basis_quantity': 100.0,
        'basis_calories': 140.0,
      });
    });
    await old.close();
    final helper = await DatabaseHelper.openForTesting(path);
    final db = await helper.database;
    addTearDown(db.close);
    expect(await db.getVersion(), 31);
    final columns = await db.rawQuery('PRAGMA table_info(food_entries)');
    expect(
        columns.any((column) => column['name'] == 'food_serving_json'), isTrue);
    final row = (await db.query('food_entries')).single;
    expect(row['user_id'], 'existing-owner');
    expect(row['quantity'], 250.0);
    expect(row['basis_calories'], 140.0);
    expect(row['food_serving_json'], isNull);
  });

  test('v22 to v23 preserves serving JSON, history IDs and owned snapshots',
      () async {
    final directory = await Directory.systemTemp.createTemp('calendar-v23-');
    final path = '${directory.path}/v22.db';
    addTearDown(() async {
      await deleteDatabase(path);
      await directory.delete();
    });
    const serving = '{"quantity":150,"unit":"g","label":"한 공기"}';
    const planA = '[ { "id": "calendar_import_existing_A", "sets": 2, '
        '"setWeights": [35, 40], "setReps": [5, 8] } ]';
    const planB = '[{"id":"manual_B","sets":1,"weight":70}]';
    final old = await openDatabase(path, version: 22, onCreate: (db, _) async {
      await db.execute('''CREATE TABLE food_entries (
        user_id TEXT NOT NULL, id TEXT NOT NULL, date TEXT NOT NULL,
        meal TEXT NOT NULL, quantity REAL NOT NULL,
        food_id TEXT NOT NULL, food_name TEXT NOT NULL, food_unit TEXT NOT NULL,
        food_source TEXT NOT NULL, basis_quantity REAL NOT NULL,
        basis_calories REAL NOT NULL, manufacturer TEXT, source_date TEXT,
        food_serving_json TEXT, PRIMARY KEY(user_id, id))''');
      await db.execute('''CREATE TABLE workout_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, sets INTEGER,
        reps INTEGER, weight REAL, rpe INTEGER, date TEXT,
        is_deload INTEGER NOT NULL DEFAULT 0, is_failed INTEGER,
        is_bodyweight INTEGER, legacy_note TEXT)''');
      await db.execute('''CREATE TABLE workout_day_plans (
        user_id TEXT NOT NULL, date TEXT NOT NULL, exercises_json TEXT NOT NULL,
        PRIMARY KEY(user_id, date))''');
      await db.execute('''CREATE TABLE workout_session_commits (
        user_id TEXT NOT NULL, session_id TEXT NOT NULL, date TEXT NOT NULL,
        PRIMARY KEY(user_id, session_id))''');
      await db.execute('''CREATE TABLE nutrition_settings (
        user_id TEXT PRIMARY KEY, daily_calorie_target INTEGER)''');
      await db.execute('''CREATE TABLE user_profile (
        id INTEGER PRIMARY KEY, goal TEXT, birth_year INTEGER)''');
      for (final owner in ['A', 'B']) {
        await db.insert('food_entries', {
          'user_id': owner,
          'id': 'same-meal-id',
          'date': '2026-12-06',
          'meal': 'lunch',
          'quantity': owner == 'A' ? 150.0 : 200.0,
          'food_id': 'rice',
          'food_name': '밥',
          'food_unit': 'g',
          'food_source': '기존 출처',
          'basis_quantity': 100.0,
          'basis_calories': 140.0,
          'manufacturer': '기존 제조사',
          'source_date': '2026-11-01',
          'food_serving_json': owner == 'A' ? serving : null,
        });
        await db.insert('workout_day_plans', {
          'user_id': owner,
          'date': '2026-12-06',
          'exercises_json': owner == 'A' ? planA : planB,
        });
        await db.insert('workout_session_commits', {
          'user_id': owner,
          'session_id': 'same-session-id',
          'date': '2026-12-06',
        });
        await db.insert('nutrition_settings', {
          'user_id': owner,
          'daily_calorie_target': owner == 'A' ? 1900 : 2400,
        });
      }
      await db.insert(
          'user_profile', {'id': 1, 'goal': 'strength', 'birth_year': 1993});
      await db.insert('workout_history', {
        'id': 42,
        'name': '기존 스쿼트',
        'sets': 1,
        'reps': 8,
        'weight': 40.0,
        'rpe': 10,
        'date': '2026-12-06',
        'is_deload': 0,
        'is_failed': null,
        'is_bodyweight': null,
        'legacy_note': 'keep unknown',
      });
      await db.insert('workout_history', {
        'id': 900,
        'name': '기존 디로드',
        'sets': 3,
        'reps': 5,
        'weight': 25.0,
        'date': '2026-12-05',
        'is_deload': 1,
        'is_failed': 0,
        'is_bodyweight': 0,
        'legacy_note': 'keep ID and ordinal',
      });
      await db.execute('CREATE TABLE history_audit (record_id INTEGER)');
      await db.execute('''CREATE TRIGGER existing_history_insert
        AFTER INSERT ON workout_history
        BEGIN INSERT INTO history_audit(record_id) VALUES (NEW.id); END''');
    });
    final preservedTables = [
      'food_entries',
      'workout_day_plans',
      'workout_session_commits',
      'nutrition_settings',
      'user_profile',
    ];
    final before = {
      for (final table in preservedTables)
        table: await old.query(table, orderBy: 'rowid'),
    };
    final historyBefore = await old.query('workout_history', orderBy: 'id');
    final triggerBefore = await old.rawQuery(
        "SELECT sql FROM sqlite_master WHERE type = 'trigger' AND name = 'existing_history_insert'");
    expect(await old.getVersion(), 22);
    await old.close();

    final helper = await DatabaseHelper.openForTesting(path);
    final db = await helper.database;
    addTearDown(db.close);
    expect(await db.getVersion(), 31);
    for (final table in preservedTables) {
      final expected = before[table]!;
      expect(
          await db.query(table, orderBy: 'rowid'),
          switch (table) {
            'food_entries' => [
                for (final row in expected) {...row, 'nutrients_json': null},
              ],
            'workout_session_commits' => [
                for (final row in expected)
                  {...row, 'activity_timing_json': null},
              ],
            'nutrition_settings' => [
                for (final row in expected)
                  {
                    ...row,
                    'target_mode': 'expenditureMinusDeficit',
                    'deficit_kcal': 300,
                    'baseline_activity_factor': 1.3,
                  },
              ],
            _ => expected,
          },
          reason: table);
    }
    final historyAfter = await db.query('workout_history', orderBy: 'id');
    expect(historyAfter, [
      for (final row in historyBefore) {...row, 'user_id': null}
    ]);
    expect(
        await db.rawQuery(
            "SELECT sql FROM sqlite_master WHERE type = 'trigger' AND name = 'existing_history_insert'"),
        triggerBefore);
    expect(
        (await db.rawQuery('PRAGMA table_info(workout_history)'))
            .where((row) => row['name'] == 'user_id'),
        hasLength(1));
    expect(
        await db.rawQuery('PRAGMA foreign_key_list(calendar_exercise_aliases)'),
        isEmpty);
    for (final owner in ['A', 'B']) {
      await db.insert('calendar_exercise_aliases', {
        'user_id': owner,
        'alias': '스쿼트',
        'catalog_id': 7,
        'is_cardio': owner == 'B' ? 1 : 0,
      });
    }
    expect(await db.query('calendar_exercise_aliases'), hasLength(2));
    final nextId =
        await db.insert('workout_history', {'name': '새 기록', 'user_id': 'A'});
    expect(nextId, 901);
    expect((await db.query('history_audit')).single['record_id'], 901);
  });

  test('v22 with additive columns already present keeps their owned values',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('calendar-v23-guard-');
    final path = '${directory.path}/partial.db';
    addTearDown(() async {
      await deleteDatabase(path);
      await directory.delete();
    });
    final old = await openDatabase(path, version: 22, onCreate: (db, _) async {
      await db.execute('''CREATE TABLE workout_history (
        id INTEGER PRIMARY KEY, name TEXT, user_id TEXT)''');
      await db.execute('''CREATE TABLE calendar_exercise_aliases (
        user_id TEXT NOT NULL, alias TEXT NOT NULL, catalog_id INTEGER NOT NULL,
        is_cardio INTEGER NOT NULL, PRIMARY KEY(user_id, alias))''');
      await db
          .insert('workout_history', {'id': 17, 'name': '보존', 'user_id': 'A'});
      await db.insert('calendar_exercise_aliases', {
        'user_id': 'B',
        'alias': '러닝',
        'catalog_id': 7,
        'is_cardio': 1,
      });
    });
    await old.close();
    final helper = await DatabaseHelper.openForTesting(path);
    final db = await helper.database;
    addTearDown(db.close);
    expect(await db.getVersion(), 31);
    expect((await db.query('workout_history')).single,
        {'id': 17, 'name': '보존', 'user_id': 'A'});
    expect((await db.query('calendar_exercise_aliases')).single,
        {'user_id': 'B', 'alias': '러닝', 'catalog_id': 7, 'is_cardio': 1});
    expect(
        (await db.rawQuery('PRAGMA table_info(workout_history)'))
            .where((row) => row['name'] == 'user_id'),
        hasLength(1));
  });

  test(
      'v29 keeps existing entries and favorites when adding nullable nutrients',
      () async {
    final directory = await Directory.systemTemp.createTemp('food-v30-');
    final path = '${directory.path}/legacy.db';
    addTearDown(() async {
      await deleteDatabase(path);
      await directory.delete();
    });
    const foodSchema = '''
      user_id TEXT NOT NULL, food_id TEXT NOT NULL, food_name TEXT NOT NULL,
      food_unit TEXT NOT NULL, food_source TEXT NOT NULL,
      basis_quantity REAL NOT NULL CHECK(basis_quantity > 0),
      basis_calories REAL NOT NULL CHECK(basis_calories >= 0),
      manufacturer TEXT, source_date TEXT, food_serving_json TEXT
    ''';
    const food = {
      'user_id': 'owner',
      'food_id': 'mfds:old',
      'food_name': '기존 음식',
      'food_unit': 'g',
      'food_source': '식약처',
      'basis_quantity': 100.0,
      'basis_calories': 110.0,
      'manufacturer': '제조사',
      'source_date': '2026-12-01',
      'food_serving_json':
          '{"quantity":200,"description":"200g","source":"user"}',
    };
    const date = '2026-12-08';
    const entry = {
      ...food,
      'id': 'old',
      'date': date,
      'meal': 'dinner',
      'quantity': 100.0
    };
    const favorite = {...food, 'food_group_mask': 1, 'food_store_mask': 0};
    final old = await openDatabase(path, version: 29, onCreate: (db, _) async {
      await db.execute('''CREATE TABLE food_entries (
        id TEXT NOT NULL, date TEXT NOT NULL, meal TEXT NOT NULL,
        quantity REAL NOT NULL CHECK(quantity > 0), $foodSchema,
        PRIMARY KEY(user_id, id))''');
      await db.execute(
          'CREATE INDEX idx_food_entries_user_date ON food_entries(user_id, date)');
      await db.execute('''CREATE TABLE favorite_foods (
        $foodSchema, food_group_mask INTEGER NOT NULL,
        food_store_mask INTEGER NOT NULL, PRIMARY KEY(user_id, food_id))''');
      await db.insert('food_entries', entry);
      await db.insert('favorite_foods', favorite);
    });
    await old.close();

    final helper = await DatabaseHelper.openForTesting(path);
    final db = await helper.database;
    addTearDown(db.close);
    final repo = NutritionRepository(helper);
    expect(await db.getVersion(), 31);
    expect((await db.query('food_entries')).single,
        {...entry, 'nutrients_json': null});
    expect((await db.query('favorite_foods')).single,
        {...favorite, 'nutrients_json': null});
    expect((await repo.getEntries('owner', date)).single.food.nutrients.isEmpty,
        isTrue);
    expect((await repo.getFavoriteFoods('owner')).single.nutrients.isEmpty,
        isTrue);

    final fresh =
        FoodReference.custom(name: '새 음식', calories: 200, protein: 10);
    await repo.saveEntry(
        'owner',
        FoodEntry(
            id: 'new', date: date, meal: 'dinner', food: fresh, quantity: 2));
    await repo.setFavoriteFood('owner', fresh, true);
    expect(
        (await repo.getEntries('owner', date))
            .last
            .nutrientAmount(NutrientId.protein),
        20);
    expect((await repo.getFavoriteFoods('owner')).first.nutrients.toJson(),
        {'p': 10});
  });
}
