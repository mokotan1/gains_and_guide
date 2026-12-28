import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../../features/routine/domain/exercise_catalog.dart';
import '../../features/running/data/run_store.dart';
import 'record_metrics.dart';
import '../../features/nutrition/data/catalog_filename.dart';
import '../config/records_target.dart';
import '../data/exercise_name_ko.dart';
import '../domain/health/workout_timing.dart';
import '../domain/models/cardio_catalog.dart';

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;
  final Database? _providedDatabase;
  DatabaseHelper._init() : _providedDatabase = null;

  /// 테스트에서 실제 SQL을 임시 데이터베이스로 검증한다.
  DatabaseHelper.forTesting(Database database) : _providedDatabase = database;

  // Hot reload can retain a handle opened before the upgrade callbacks existed.
  // Complete the additive schema repair before any caller can issue a query.
  static Future<Database>? _readyWithRunPlans;
  Future<Database> get database async {
    if (_providedDatabase != null) return _providedDatabase;
    return _readyWithRunPlans ??= _openReadyDatabase();
  }

  Future<Database> _openReadyDatabase() async {
    try {
      final existing = _database;
      if (existing != null && existing.isOpen) {
        await existing.transaction(_extendRecords);
        return existing;
      }
      final db = await _initDB(recordsDatabaseName);
      try {
        await RecordMetrics(db).recoverInstalledCatalog(catalogFilename);
      } on DatabaseException {
        debugPrint('Local food recovery deferred until the next open.');
      } on FileSystemException {
        debugPrint('Local food catalog unavailable.');
      }
      return _database = db;
    } catch (_) {
      _readyWithRunPlans = null;
      rethrow;
    }
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    return _openDatabaseAtPath(join(dbPath, filePath));
  }

  /// 신규 설치와 실제 버전 마이그레이션을 임시 DB에서 검증한다.
  static Future<DatabaseHelper> openForTesting(String path) async {
    final helper = DatabaseHelper._init();
    return DatabaseHelper.forTesting(await helper._openDatabaseAtPath(path));
  }

  Future<void> _extendRecords(Transaction tx) async {
    await RunStore.migrate(tx);
    await RecordMetrics.migrate(tx);
  }

  Future<Database> _openDatabaseAtPath(String path) async {
    return await openDatabase(
      path,
      version: 31,
      // The installed v31 client can share this DB with a development build.
      // Run data is an additive extension, including devices already on v31.
      onOpen: (db) => db.transaction(_extendRecords),
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
    );
  }

  // 처음 설치 시 호출
  Future _createDB(Database db, int version) async {
    await db.execute('''
      CREATE TABLE exercises (
        id TEXT PRIMARY KEY, name TEXT, sets INTEGER, reps INTEGER, 
        weight REAL, setRpe TEXT, date TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE body_profile (
        id INTEGER PRIMARY KEY, weight REAL, muscle_mass REAL,
        legacy_weight_kg REAL
      )
    ''');
    await _createWorkoutHistoryTable(db);
    await db.execute('''
      CREATE TABLE progression_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, 
        weight REAL, date TEXT
      )
    ''');
    await _createExerciseCatalogTable(db);
    await _createCardioCatalogTable(db);
    await _createFavoriteExercisesTable(db);
    await _createRoutineTables(db);
    await _createDeloadHistoryTable(db);
    await _createWeeklyReportsTable(db);
    await _createUserProfileTable(db);
    await _createCardioHistoryTable(db);
    await _createNutritionTables(db);
    await _addEnergyBudgetSettingsColumns(db);
    await _createFavoriteFoodsTable(db);
    await _createBodyCompositionTable(db);
    await _createWorkoutDayPlansTable(db);
    await _createWorkoutSessionCommitsTable(db);
    await _createWorkoutSessionReviewsTable(db);
    await _createCalendarExerciseAliasesTable(db);
  }

  Future<void> _createWorkoutSessionReviewsTable(Database db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS workout_session_reviews (
      user_id TEXT NOT NULL, date TEXT NOT NULL, review_json TEXT NOT NULL,
      PRIMARY KEY(user_id, date)
    )''');
  }

  Future<void> _createBodyCompositionTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS body_composition_measurements (
        user_id TEXT NOT NULL,
        date TEXT NOT NULL,
        weight_kg REAL,
        muscle_kg REAL,
        kind TEXT,
        value REAL,
        height_cm REAL,
        age_years INTEGER,
        equation_sex TEXT,
        PRIMARY KEY (user_id, date)
      )
    ''');
  }

  Future<void> _createWorkoutHistoryTable(Database db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS workout_history (
      id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, sets INTEGER,
      reps INTEGER, weight REAL, rpe INTEGER, date TEXT,
      is_deload INTEGER NOT NULL DEFAULT 0, is_failed INTEGER,
      is_bodyweight INTEGER, user_id TEXT
    )''');
  }

  Future<void> _createCalendarExerciseAliasesTable(Database db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS calendar_exercise_aliases (
      user_id TEXT NOT NULL, alias TEXT NOT NULL, catalog_id INTEGER NOT NULL,
      is_cardio INTEGER NOT NULL, PRIMARY KEY(user_id, alias)
    )''');
  }

  Future<void> saveSessionReview(
      String userId, String date, String reviewJson) async {
    final db = await database;
    await db.transaction((txn) async {
      final changed = await txn.update(
          'workout_session_reviews', {'review_json': reviewJson},
          where: 'user_id = ? AND date = ?', whereArgs: [userId, date]);
      if (changed == 0) {
        await txn.insert('workout_session_reviews', {
          'user_id': userId,
          'date': date,
          'review_json': reviewJson,
        });
      }
    });
  }

  Future<String?> getSessionReview(String userId, String date) async {
    final db = await database;
    final rows = await db.query('workout_session_reviews',
        columns: ['review_json'],
        where: 'user_id = ? AND date = ?',
        whereArgs: [userId, date],
        limit: 1);
    return rows.isEmpty ? null : rows.first['review_json'] as String;
  }

  Future<String?> getLatestSessionReview(String userId) async {
    final db = await database;
    final rows = await db.query('workout_session_reviews',
        columns: ['review_json'],
        where: 'user_id = ?',
        whereArgs: [userId],
        orderBy: 'date DESC',
        limit: 1);
    return rows.isEmpty ? null : rows.first['review_json'] as String;
  }

  Future _createWorkoutSessionCommitsTable(Database db) async {
    await db.execute('''CREATE TABLE IF NOT EXISTS workout_session_commits (
      user_id TEXT NOT NULL, session_id TEXT NOT NULL, date TEXT NOT NULL,
      activity_timing_json TEXT,
      PRIMARY KEY(user_id, session_id)
    )''');
  }

  Future<bool> hasCommittedWorkoutOnDate(String userId, String date) async {
    final db = await database;
    final rows = await db.query('workout_session_commits',
        columns: ['session_id'],
        where: 'user_id = ? AND date = ?',
        whereArgs: [userId, date],
        limit: 1);
    return rows.isNotEmpty;
  }

  Future<bool> isWorkoutSessionCommitted(
      String userId, String sessionId) async {
    final db = await database;
    final rows = await db.query('workout_session_commits',
        columns: ['session_id'],
        where: 'user_id = ? AND session_id = ?',
        whereArgs: [userId, sessionId],
        limit: 1);
    return rows.isNotEmpty;
  }

  /// Commit every durable effect once; replay after prefs cleanup failure is safe.
  Future<bool> commitWorkoutSession({
    required String userId,
    required String sessionId,
    required String date,
    required String dayPlanJson,
    required List<Map<String, dynamic>> weightHistory,
    required List<Map<String, dynamic>> cardioRows,
    required Map<String, double> progressions,
    required bool completeDeload,
    WorkoutTiming? timing,
    Future<void> Function(Transaction txn)? onRecorded,
  }) async {
    if (userId.trim().isEmpty || sessionId.trim().isEmpty) {
      throw ArgumentError('A workout commit needs an account and session ID.');
    }
    final db = await database;
    return db.transaction((txn) async {
      final existing = await txn.query('workout_session_commits',
          columns: ['session_id'],
          where: 'user_id = ? AND session_id = ?',
          whereArgs: [userId, sessionId],
          limit: 1);
      if (existing.isNotEmpty) return false;
      final changed = await txn.update(
          'workout_day_plans', {'exercises_json': dayPlanJson},
          where: 'user_id = ? AND date = ?', whereArgs: [userId, date]);
      if (changed == 0) {
        await txn.insert('workout_day_plans',
            {'user_id': userId, 'date': date, 'exercises_json': dayPlanJson});
      }
      for (final row in weightHistory) {
        final values = {...row, 'user_id': userId};
        final ended = values.remove('_ended_ms');
        final id = await txn.insert('workout_history', values);
        await txn.update('set_timing', {'session_id':sessionId,'ended_ms':ended},
          where:'history_id=?',whereArgs:[id]);
      }
      for (final row in cardioRows) {
        await RunStore.insert(txn, {
          ...row,
          'user_id': userId,
          if (timing != null) 'workout_session_id': sessionId,
        });
      }
      if (cardioRows.any((r) => r['run_json'] != null)) {
        await RunStore.reconcile(txn, userId, date, date);
      }
      for (final entry in progressions.entries) {
        await txn.insert('progression_history', {
          'name': ExerciseNameKo.canonicalProgressionName(entry.key),
          'weight': entry.value,
          'date': date,
        });
      }
      if (completeDeload) {
        final completedAt = DateTime.now().toIso8601String();
        final closed = await txn.update(
            'deload_history',
            {
              'remaining_sessions': 0,
              'end_date': completedAt,
            },
            where: 'remaining_sessions > 0 AND user_id = ?',
            whereArgs: [userId]);
        if (closed == 0) {
          // The owned session snapshot can survive a missing active marker.
          // Preserve its actual completion so recovery cannot bypass cooldown.
          // Completed records consume only end_date; 0 is a schema placeholder,
          // explicitly labelled unknown rather than an inferred fatigue score.
          await txn.insert('deload_history', {
            'user_id': userId,
            'start_date': date,
            'end_date': completedAt,
            'reason': '복구한 회복 운동 완료 (당시 피로도 미상)',
            'fatigue_score': 0,
            'remaining_sessions': 0,
          });
        }
      }
      await txn.insert('workout_session_commits', {
        'user_id': userId,
        'session_id': sessionId,
        'date': date,
        if (timing != null) 'activity_timing_json': jsonEncode(timing.toJson()),
      });
      await onRecorded?.call(txn);
      return true;
    });
  }

  Future _createWorkoutDayPlansTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS workout_day_plans (
        user_id TEXT NOT NULL, date TEXT NOT NULL, exercises_json TEXT NOT NULL,
        PRIMARY KEY(user_id, date)
      )
    ''');
  }

  Future _createNutritionTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS food_entries (
        user_id TEXT NOT NULL, id TEXT NOT NULL, date TEXT NOT NULL,
        meal TEXT NOT NULL, quantity REAL NOT NULL CHECK(quantity > 0),
        food_id TEXT NOT NULL, food_name TEXT NOT NULL, food_unit TEXT NOT NULL,
        food_source TEXT NOT NULL, basis_quantity REAL NOT NULL CHECK(basis_quantity > 0),
        basis_calories REAL NOT NULL CHECK(basis_calories >= 0),
        manufacturer TEXT, source_date TEXT, food_serving_json TEXT,
        nutrients_json TEXT, PRIMARY KEY(user_id, id)
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_food_entries_user_date ON food_entries(user_id, date)');
    await _createNutritionSettingsTable(db);
  }

  Future<void> _createNutritionSettingsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS nutrition_settings (
        user_id TEXT PRIMARY KEY,
        daily_calorie_target INTEGER CHECK(daily_calorie_target IS NULL OR daily_calorie_target > 0)
      )
    ''');
  }

  Future<void> _addEnergyBudgetSettingsColumns(Database db) async {
    final columns = await db.rawQuery('PRAGMA table_info(nutrition_settings)');
    final existing = columns.map((column) => column['name']).toSet();
    const additions = {
      'target_mode': "TEXT NOT NULL DEFAULT 'expenditureMinusDeficit'",
      'deficit_kcal': 'INTEGER NOT NULL DEFAULT 300 '
          'CHECK(deficit_kcal BETWEEN 0 AND 1000)',
      'baseline_activity_factor': 'REAL NOT NULL DEFAULT 1.3 '
          'CHECK(baseline_activity_factor BETWEEN 1.0 AND 1.6)',
    };
    for (final column in additions.entries) {
      if (!existing.contains(column.key)) {
        await db.execute('ALTER TABLE nutrition_settings ADD COLUMN '
            '${column.key} ${column.value}');
      }
    }
  }

  Future<void> _createFavoriteFoodsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS favorite_foods (
        user_id TEXT NOT NULL, food_id TEXT NOT NULL, food_name TEXT NOT NULL,
        food_unit TEXT NOT NULL, food_source TEXT NOT NULL,
        basis_quantity REAL NOT NULL CHECK(basis_quantity > 0),
        basis_calories REAL NOT NULL CHECK(basis_calories >= 0),
        manufacturer TEXT, source_date TEXT, food_serving_json TEXT,
        food_group_mask INTEGER NOT NULL, food_store_mask INTEGER NOT NULL,
        nutrients_json TEXT,
        PRIMARY KEY(user_id, food_id)
      )
    ''');
  }

  Future _createCardioHistoryTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS cardio_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id TEXT NOT NULL,
        cardio_name TEXT NOT NULL,
        duration_minutes REAL NOT NULL,
        distance_km REAL,
        calories REAL,
        rpe REAL,
        date TEXT NOT NULL,
        avg_heart_rate INTEGER,
        max_heart_rate INTEGER,
        source TEXT NOT NULL DEFAULT 'manual',
        external_id TEXT,
        synced_at TEXT,
        workout_session_id TEXT
      )
    ''');
  }

  Future _createWeeklyReportsTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS weekly_reports (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        week_start TEXT NOT NULL,
        week_end TEXT NOT NULL,
        report_json TEXT NOT NULL,
        generated_at TEXT NOT NULL,
        UNIQUE(week_start)
      )
    ''');
  }

  Future _createDeloadHistoryTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS deload_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id TEXT,
        start_date TEXT NOT NULL,
        end_date TEXT NOT NULL,
        reason TEXT,
        fatigue_score REAL NOT NULL,
        remaining_sessions INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  Future _createRoutineTables(Database db) async {
    await db.execute('''
      CREATE TABLE routine (
        _id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        description TEXT NOT NULL DEFAULT '',
        created_at TEXT NOT NULL,
        custom_weekdays TEXT
      )
    ''');
    await db.execute('''
      CREATE TABLE routine_exercises (
        _id INTEGER PRIMARY KEY AUTOINCREMENT,
        routine_id INTEGER NOT NULL,
        exercise_id TEXT NOT NULL,
        name TEXT NOT NULL,
        sets INTEGER NOT NULL DEFAULT 3,
        reps INTEGER NOT NULL DEFAULT 10,
        weight REAL NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0,
        is_bodyweight INTEGER NOT NULL DEFAULT 0,
        is_cardio INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (routine_id) REFERENCES routine(_id) ON DELETE CASCADE
      )
    ''');
    await db.execute('''
      CREATE TABLE weekly_schedule (
        _id INTEGER PRIMARY KEY AUTOINCREMENT,
        routine_id INTEGER NOT NULL,
        weekday INTEGER NOT NULL,
        FOREIGN KEY (routine_id) REFERENCES routine(_id) ON DELETE CASCADE
      )
    ''');
  }

  Future _createExerciseCatalogTable(Database db) async {
    await db.execute('''
      CREATE TABLE exercise_catalog (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT,
        category TEXT,
        equipment TEXT,
        primary_muscles TEXT,
        secondary_muscles TEXT,
        instructions TEXT,
        level TEXT,
        force_type TEXT,
        mechanic TEXT
      )
    ''');
  }

  Future _createCardioCatalogTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS cardio_catalog (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        equipment TEXT NOT NULL DEFAULT '',
        instructions TEXT NOT NULL DEFAULT '',
        level TEXT NOT NULL DEFAULT ''
      )
    ''');
  }

  Future _createUserProfileTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS user_profile (
        id INTEGER PRIMARY KEY DEFAULT 1,
        goal TEXT NOT NULL,
        level TEXT NOT NULL,
        frequency TEXT NOT NULL,
        equipment TEXT NOT NULL,
        created_at TEXT NOT NULL,
        birth_year INTEGER
      )
    ''');
  }

  Future _createFavoriteExercisesTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS favorite_exercises (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        exercise_catalog_id INTEGER NOT NULL,
        is_cardio INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        UNIQUE(exercise_catalog_id, is_cardio)
      )
    ''');
  }

  // 이미 설치된 상태에서 버전이 올라갔을 때 호출
  Future _upgradeDB(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS workout_history (
          id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, sets INTEGER, 
          reps INTEGER, weight REAL, rpe INTEGER, date TEXT
        )
      ''');
    }
    if (oldVersion < 3) {
      await db.execute('''
        CREATE TABLE IF NOT EXISTS progression_history (
          id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, 
          weight REAL, date TEXT
        )
      ''');
    }
    if (oldVersion < 4) {
      await _createExerciseCatalogTable(db);
    }
    if (oldVersion < 5) {
      await _createRoutineTables(db);
    }
    if (oldVersion < 6) {
      await _createDeloadHistoryTable(db);
    }
    // Creation helpers above build the current schema. Only alter tables that
    // existed on the device before this upgrade.
    if (oldVersion == 6) {
      await db.execute('''
        ALTER TABLE deload_history
        ADD COLUMN remaining_sessions INTEGER NOT NULL DEFAULT 0
      ''');
    }
    if (oldVersion < 8) {
      await _createWeeklyReportsTable(db);
    }
    if (oldVersion >= 4 && oldVersion < 9) {
      await db.execute(
          'ALTER TABLE exercise_catalog ADD COLUMN secondary_muscles TEXT');
      await db.execute('ALTER TABLE exercise_catalog ADD COLUMN level TEXT');
      await db
          .execute('ALTER TABLE exercise_catalog ADD COLUMN force_type TEXT');
      await db.execute('ALTER TABLE exercise_catalog ADD COLUMN mechanic TEXT');
      await db.execute('DELETE FROM exercise_catalog');
    }
    if (oldVersion < 10) {
      await _createCardioCatalogTable(db);
      await _createFavoriteExercisesTable(db);
      await db.execute('''
        INSERT INTO cardio_catalog (name, equipment, instructions, level)
        SELECT name, equipment, instructions, level
        FROM exercise_catalog
        WHERE LOWER(category) = 'cardio'
      ''');
      await db.execute('''
        DELETE FROM exercise_catalog WHERE LOWER(category) = 'cardio'
      ''');
    }
    if (oldVersion < 11) {
      await _createUserProfileTable(db);
    }
    if (oldVersion < 12) {
      // remaining_sessions > 0 인 행이 여러 개면 최신 id 하나만 남기고 나머지는 종료 처리
      await db.rawUpdate('''
        UPDATE deload_history
        SET remaining_sessions = 0
        WHERE remaining_sessions > 0
          AND id NOT IN (
            SELECT id FROM (
              SELECT id FROM deload_history
              WHERE remaining_sessions > 0
              ORDER BY id DESC
              LIMIT 1
            )
          )
      ''');
    }
    if (oldVersion < 13) {
      await db.execute('''
        ALTER TABLE workout_history
        ADD COLUMN is_deload INTEGER NOT NULL DEFAULT 0
      ''');
    }
    if (oldVersion < 14) {
      await _createCardioHistoryTable(db);
    }
    if (oldVersion == 14) {
      await db.execute('''
        ALTER TABLE cardio_history ADD COLUMN avg_heart_rate INTEGER
      ''');
      await db.execute('''
        ALTER TABLE cardio_history ADD COLUMN max_heart_rate INTEGER
      ''');
    }
    if (oldVersion >= 14 && oldVersion < 16) {
      await db.execute('''
        ALTER TABLE cardio_history ADD COLUMN source TEXT NOT NULL DEFAULT 'manual'
      ''');
      await db.execute('''
        ALTER TABLE cardio_history ADD COLUMN external_id TEXT
      ''');
      await db.execute('''
        ALTER TABLE cardio_history ADD COLUMN synced_at TEXT
      ''');
      await db.rawUpdate('''
        UPDATE cardio_history
        SET source = 'health'
        WHERE cardio_name LIKE 'HealthSync|%'
      ''');
    }
    if (oldVersion < 16) {
      await db.execute('''
        CREATE UNIQUE INDEX IF NOT EXISTS idx_cardio_history_user_external
        ON cardio_history (user_id, external_id)
        WHERE external_id IS NOT NULL
      ''');
    }
    if (oldVersion >= 11 && oldVersion < 17) {
      await db.execute('''
        ALTER TABLE user_profile ADD COLUMN birth_year INTEGER
      ''');
    }
    if (oldVersion < 18) {
      // 과거 RPE만으로 성공/실패를 확정할 수 없어 기존 행은 NULL로 유지한다.
      await db
          .execute('ALTER TABLE workout_history ADD COLUMN is_failed INTEGER');
    }
    if (oldVersion < 19) {
      await _createNutritionTables(db);
      await _createWorkoutDayPlansTable(db);
    }
    if (oldVersion < 20) {
      await _createWorkoutSessionCommitsTable(db);
    }
    if (oldVersion < 21) {
      final historyColumns =
          await db.rawQuery('PRAGMA table_info(workout_history)');
      if (historyColumns.isEmpty) {
        await _createWorkoutHistoryTable(db);
      } else if (!historyColumns
          .any((column) => column['name'] == 'is_bodyweight')) {
        await db.execute(
            'ALTER TABLE workout_history ADD COLUMN is_bodyweight INTEGER');
      }
      await _createDeloadHistoryTable(db);
      final deloadColumns =
          await db.rawQuery('PRAGMA table_info(deload_history)');
      if (!deloadColumns.any((column) => column['name'] == 'user_id')) {
        await db.execute('ALTER TABLE deload_history ADD COLUMN user_id TEXT');
      }
      await _createWorkoutSessionReviewsTable(db);
    }
    if (oldVersion < 22) {
      final foodColumns = await db.rawQuery('PRAGMA table_info(food_entries)');
      if (foodColumns.isEmpty) {
        await _createNutritionTables(db);
      } else if (!foodColumns
          .any((column) => column['name'] == 'food_serving_json')) {
        await db.execute(
            'ALTER TABLE food_entries ADD COLUMN food_serving_json TEXT');
      }
    }
    if (oldVersion < 23) {
      await _createCalendarExerciseAliasesTable(db);
      final historyColumns =
          await db.rawQuery('PRAGMA table_info(workout_history)');
      if (historyColumns.isEmpty) {
        await _createWorkoutHistoryTable(db);
      } else if (!historyColumns.any((column) => column['name'] == 'user_id')) {
        await db.execute('ALTER TABLE workout_history ADD COLUMN user_id TEXT');
      }
    }
    if (oldVersion < 24) {
      await _createFavoriteFoodsTable(db);
    }
    if (oldVersion < 25) {
      await _createBodyCompositionTable(db);
    } else if (oldVersion < 26) {
      await db.execute(
          'ALTER TABLE body_composition_measurements ADD COLUMN height_cm REAL');
      await db.execute(
          'ALTER TABLE body_composition_measurements ADD COLUMN age_years INTEGER');
      await db.execute(
          'ALTER TABLE body_composition_measurements ADD COLUMN equation_sex TEXT');
    }
    if (oldVersion < 27) {
      final commits =
          await db.rawQuery('PRAGMA table_info(workout_session_commits)');
      if (commits.isEmpty) {
        await _createWorkoutSessionCommitsTable(db);
      } else if (!commits.any((row) => row['name'] == 'activity_timing_json')) {
        await db.execute('ALTER TABLE workout_session_commits '
            'ADD COLUMN activity_timing_json TEXT');
      }
      final cardio = await db.rawQuery('PRAGMA table_info(cardio_history)');
      if (cardio.isEmpty) {
        await _createCardioHistoryTable(db);
      } else if (!cardio.any((row) => row['name'] == 'workout_session_id')) {
        await db.execute(
            'ALTER TABLE cardio_history ADD COLUMN workout_session_id TEXT');
      }
    }
    if (oldVersion < 28) {
      final routines = await db.rawQuery('PRAGMA table_info(routine)');
      if (routines.isNotEmpty &&
          !routines.any((row) => row['name'] == 'custom_weekdays')) {
        await db.execute('ALTER TABLE routine ADD COLUMN custom_weekdays TEXT');
        await db.execute("""
          UPDATE routine SET custom_weekdays = COALESCE((
            SELECT GROUP_CONCAT(weekday) FROM (
              SELECT DISTINCT weekday FROM weekly_schedule
              WHERE weekly_schedule.routine_id = routine._id ORDER BY weekday
            )
          ), '')
          WHERE NOT (name GLOB 'Routine [0-9]* (*)'
            AND description GLOB '[0-9]*개 운동')
        """);
      }
    }
    if (oldVersion < 29) {
      await _createNutritionSettingsTable(db);
      await _addEnergyBudgetSettingsColumns(db);
    }
    if (oldVersion < 30) {
      for (final table in ['food_entries', 'favorite_foods']) {
        final columns = await db.rawQuery('PRAGMA table_info($table)');
        if (columns.isNotEmpty &&
            !columns.any((column) => column['name'] == 'nutrients_json')) {
          await db.execute('ALTER TABLE $table ADD COLUMN nutrients_json TEXT');
        }
      }
    }
    if (oldVersion < 31) {
      final columns = await db.rawQuery('PRAGMA table_info(body_profile)');
      if (columns.isNotEmpty &&
          !columns.any((column) => column['name'] == 'legacy_weight_kg')) {
        await db.execute(
            'ALTER TABLE body_profile ADD COLUMN legacy_weight_kg REAL');
      }
    }
  }

  // 운동 카탈로그 시딩
  /// Insert only missing catalog additions. Never replace rows: favorites and
  /// other catalog references must retain their existing IDs and edited notes.
  Future<void> addMissingCatalogEntries({
    required List<Map<String, dynamic>> strength,
    required List<Map<String, dynamic>> cardio,
  }) async {
    final db = await database;
    await db.transaction((txn) async {
      for (final group in {
        'exercise_catalog': strength,
        'cardio_catalog': cardio,
      }.entries) {
        if (group.value.isEmpty) continue;
        final existing = (await txn.query(group.key, columns: ['name']))
            .map((row) => (row['name'] as String? ?? '').trim().toLowerCase())
            .toSet();
        for (final row in group.value) {
          final name = (row['name'] as String).trim().toLowerCase();
          if (existing.add(name)) await txn.insert(group.key, row);
        }
      }
    });
  }

  Future<void> seedExerciseCatalog(List<Map<String, dynamic>> exercises) async {
    final db = await instance.database;
    final batch = db.batch();
    for (var exercise in exercises) {
      batch.insert('exercise_catalog', exercise);
    }
    await batch.commit(noResult: true);
  }

  // 운동 카탈로그가 비어있는지 확인
  Future<bool> isExerciseCatalogEmpty() async {
    final db = await instance.database;
    final count = Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM exercise_catalog'));
    return count == 0;
  }

  /// 전체 운동 카탈로그 조회 (부위별 선택용)
  Future<List<Map<String, dynamic>>> getExerciseCatalogAll() async {
    final db = await instance.database;
    return db.query('exercise_catalog');
  }

  // 운동 카탈로그 검색
  Future<List<ExerciseCatalog>> searchCatalogExercises(String keyword) async {
    final db = await instance.database;
    final res = await db.query(
      'exercise_catalog',
      where: 'name LIKE ?',
      whereArgs: ['%$keyword%'],
    );
    return res.map((map) => ExerciseCatalog.fromMap(map)).toList();
  }

  // ---------------------------------------------------------------------------
  // Cardio catalog
  // ---------------------------------------------------------------------------

  Future<void> seedCardioCatalog(List<Map<String, dynamic>> exercises) async {
    final db = await instance.database;
    final batch = db.batch();
    for (var exercise in exercises) {
      batch.insert('cardio_catalog', exercise);
    }
    await batch.commit(noResult: true);
  }

  Future<bool> isCardioCatalogEmpty() async {
    final db = await instance.database;
    final count = Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM cardio_catalog'));
    return count == 0;
  }

  Future<List<CardioCatalog>> getCardioCatalogAll() async {
    final db = await instance.database;
    final res = await db.query('cardio_catalog', orderBy: 'name ASC');
    return res.map((m) => CardioCatalog.fromMap(m)).toList();
  }

  Future<List<CardioCatalog>> searchCardioCatalog(String keyword) async {
    final db = await instance.database;
    final res = await db.query(
      'cardio_catalog',
      where: 'name LIKE ?',
      whereArgs: ['%$keyword%'],
      orderBy: 'name ASC',
    );
    return res.map((m) => CardioCatalog.fromMap(m)).toList();
  }

  // ---------------------------------------------------------------------------
  // Exercise catalog — advanced search
  // ---------------------------------------------------------------------------

  /// 부위 + 장비 필터 검색. SQL LIKE로 primary_muscles와 equipment를 필터링.
  Future<List<ExerciseCatalog>> searchCatalogWithFilters({
    String keyword = '',
    List<String> muscleKeys = const [],
    String? equipment,
  }) async {
    final db = await instance.database;
    final where = <String>[];
    final args = <dynamic>[];

    if (keyword.isNotEmpty) {
      where.add('name LIKE ?');
      args.add('%$keyword%');
    }
    if (muscleKeys.isNotEmpty) {
      final muscleWhere =
          muscleKeys.map((_) => 'LOWER(primary_muscles) LIKE ?').join(' OR ');
      where.add('($muscleWhere)');
      args.addAll(muscleKeys.map((k) => '%$k%'));
    }
    if (equipment != null && equipment.isNotEmpty) {
      where.add('LOWER(equipment) LIKE ?');
      args.add('%${equipment.toLowerCase()}%');
    }

    final res = await db.query(
      'exercise_catalog',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'name ASC',
    );
    return res.map((m) => ExerciseCatalog.fromMap(m)).toList();
  }

  // ---------------------------------------------------------------------------
  // Favorite exercises
  // ---------------------------------------------------------------------------

  Future<void> addFavorite(int catalogId, {bool isCardio = false}) async {
    final db = await instance.database;
    await db.insert(
      'favorite_exercises',
      {
        'exercise_catalog_id': catalogId,
        'is_cardio': isCardio ? 1 : 0,
        'created_at': DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> removeFavorite(int catalogId, {bool isCardio = false}) async {
    final db = await instance.database;
    await db.delete(
      'favorite_exercises',
      where: 'exercise_catalog_id = ? AND is_cardio = ?',
      whereArgs: [catalogId, isCardio ? 1 : 0],
    );
  }

  Future<Set<int>> getFavoriteIds({bool isCardio = false}) async {
    final db = await instance.database;
    final res = await db.query(
      'favorite_exercises',
      columns: ['exercise_catalog_id'],
      where: 'is_cardio = ?',
      whereArgs: [isCardio ? 1 : 0],
    );
    return res.map((r) => r['exercise_catalog_id'] as int).toSet();
  }

  Future<List<ExerciseCatalog>> getFavoriteExercises() async {
    final db = await instance.database;
    final res = await db.rawQuery('''
      SELECT ec.* FROM exercise_catalog ec
      INNER JOIN favorite_exercises fe
        ON ec.id = fe.exercise_catalog_id AND fe.is_cardio = 0
      ORDER BY fe.created_at DESC
    ''');
    return res.map((m) => ExerciseCatalog.fromMap(m)).toList();
  }

  Future<List<CardioCatalog>> getFavoriteCardioExercises() async {
    final db = await instance.database;
    final res = await db.rawQuery('''
      SELECT cc.* FROM cardio_catalog cc
      INNER JOIN favorite_exercises fe
        ON cc.id = fe.exercise_catalog_id AND fe.is_cardio = 1
      ORDER BY fe.created_at DESC
    ''');
    return res.map((m) => CardioCatalog.fromMap(m)).toList();
  }

  // ---------------------------------------------------------------------------
  // Recent exercises (from workout_history)
  // ---------------------------------------------------------------------------

  /// 가장 최근에 수행한 운동 이름을 중복 없이 N개 반환한다.
  Future<List<String>> getRecentExerciseNames({int limit = 5}) async {
    final db = await instance.database;
    final res = await db.rawQuery('''
      SELECT name, MAX(date) AS last_date
      FROM workout_history
      GROUP BY name
      ORDER BY last_date DESC
      LIMIT ?
    ''', [limit]);
    return res.map((r) => r['name'] as String).toList();
  }

  // 증량 기록 저장 및 최신 무게 가져오기
  Future<void> saveProgression(String name, double weight) async {
    final db = await database;
    final key = ExerciseNameKo.canonicalProgressionName(name);
    await db.insert('progression_history', {
      'name': key,
      'weight': weight,
      'date': DateTime.now().toString().split(' ')[0], // YYYY-MM-DD 형식으로 통일
    });
  }

  Future<double?> getLatestWeight(String name) async {
    final aliases = ExerciseNameKo.progressionLookupAliases(name);
    if (aliases.isEmpty) return null;
    final db = await database;
    final placeholders = List.filled(aliases.length, '?').join(',');
    final res = await db.rawQuery(
      '''
      SELECT weight FROM progression_history
      WHERE name IN ($placeholders)
      ORDER BY date DESC, id DESC
      LIMIT 1
      ''',
      aliases,
    );
    if (res.isEmpty) return null;
    final w = res.first['weight'];
    if (w == null) return null;
    return (w as num).toDouble();
  }

  // 운동 삭제
  Future<int> deleteExercise(String id) async {
    final db = await instance.database;
    return await db.delete('exercises', where: 'id = ?', whereArgs: [id]);
  }

  // 프로필 저장/가져오기
  Future<int> saveProfile(Map<String, dynamic> p) async {
    final db = await database;
    return db.transaction((txn) => writeBodyProfile(txn, p));
  }

  Future<Map<String, dynamic>?> getProfile() async {
    final db = await database;
    final res = await db.query('body_profile', limit: 1);
    return res.isNotEmpty ? res.first : null;
  }

  static Future<int> writeBodyProfile(
      DatabaseExecutor db, Map<String, Object?> values) async {
    final id = values['id'] ?? 1;
    if (values.containsKey('weight')) {
      // Freeze the previous undated estimate on the first weight edit. Zero
      // records that there was no prior weight; NULL means no edit yet.
      await db.rawUpdate('''
        UPDATE body_profile SET legacy_weight_kg = COALESCE(weight, 0)
        WHERE id = ? AND legacy_weight_kg IS NULL AND weight IS NOT ?
      ''', [id, values['weight']]);
    }
    final updated = await db
        .update('body_profile', values, where: 'id = ?', whereArgs: [id]);
    if (updated != 0) return updated;
    return db.insert('body_profile', {
      'id': id,
      if (values.containsKey('weight')) 'legacy_weight_kg': 0,
      ...values,
    });
  }

  // 운동 기록 저장
  Future<void> saveWorkoutHistory(List<Map<String, dynamic>> history) async {
    final db = await database;
    final batch = db.batch();
    for (var h in history) {
      batch.insert('workout_history', h);
    }
    await batch.commit(noResult: true);
  }

  // 모든 기록 가져오기 (CSV용)
  Future<List<Map<String, dynamic>>> getAllHistory() async {
    final db = await database;
    return await db.query('workout_history', orderBy: 'date DESC');
  }

  /// 특정 운동의 최근 N개 세션 날짜별 기록 조회 (디로드 분석용).
  /// [excludeDeload] 가 true 이면 is_deload = 0 인 행만으로 세션일을 잡는다.
  Future<List<Map<String, dynamic>>> getRecentSessionsByExercise(
    String exerciseName,
    int sessionLimit, {
    bool excludeDeload = false,
    String? userId,
  }) async {
    final db = await database;
    final deloadClause = excludeDeload ? ' AND is_deload = 0' : '';
    final owner = userId == null ? '' : ' AND user_id = ?';
    final dates = await db.rawQuery('''
      SELECT DISTINCT SUBSTR(date, 1, 10) AS session_date
      FROM workout_history
      WHERE name = ?$owner$deloadClause
      ORDER BY session_date DESC
      LIMIT ?
    ''', [exerciseName, if (userId != null) userId, sessionLimit]);

    if (dates.isEmpty) return [];

    final dateList = dates.map((d) => d['session_date'] as String).toList();
    final placeholders = List.filled(dateList.length, '?').join(',');

    return db.rawQuery('''
      SELECT * FROM workout_history
      WHERE name = ?$owner AND SUBSTR(date, 1, 10) IN ($placeholders)$deloadClause
      ORDER BY date DESC
    ''', [exerciseName, if (userId != null) userId, ...dateList]);
  }

  /// 최근 N개 세션의 전체 기록 조회 (세션 = 고유 날짜).
  /// [excludeDeload] 가 true 이면 비디로드 세션일만 카운트한다.
  Future<List<Map<String, dynamic>>> getRecentSessions(
    int sessionLimit, {
    bool excludeDeload = false,
    String? userId,
  }) async {
    final db = await database;
    final filter = [
      if (userId != null) 'user_id = ?',
      if (excludeDeload) 'is_deload = 0',
    ].map((clause) => ' AND $clause').join();
    final dates = await db.rawQuery('''
      SELECT DISTINCT SUBSTR(date, 1, 10) AS session_date
      FROM workout_history WHERE 1=1$filter
      ORDER BY session_date DESC
      LIMIT ?
    ''', [if (userId != null) userId, sessionLimit]);

    if (dates.isEmpty) return [];

    final dateList = dates.map((d) => d['session_date'] as String).toList();
    final placeholders = List.filled(dateList.length, '?').join(',');

    return db.rawQuery('''
      SELECT * FROM workout_history
      WHERE SUBSTR(date, 1, 10) IN ($placeholders)$filter
      ORDER BY date DESC
    ''', [...dateList, if (userId != null) userId]);
  }

  /// 운동이 있었던 날짜 목록 (최신순, UI용)
  Future<List<String>> getDistinctWorkoutSessionDates() async {
    final db = await instance.database;
    final res = await db.rawQuery('''
      SELECT DISTINCT SUBSTR(date, 1, 10) AS session_date
      FROM workout_history
      ORDER BY session_date DESC
    ''');
    return res.map((r) => r['session_date'] as String).toList();
  }

  /// 특정 운동의 최근 프로그레션 이력 조회
  Future<List<Map<String, dynamic>>> getRecentProgressions(
    String exerciseName,
    int limit,
  ) async {
    final aliases = ExerciseNameKo.progressionLookupAliases(exerciseName);
    if (aliases.isEmpty) return [];
    final db = await database;
    final placeholders = List.filled(aliases.length, '?').join(',');
    return db.rawQuery(
      '''
      SELECT * FROM progression_history
      WHERE name IN ($placeholders)
      ORDER BY date DESC, id DESC
      LIMIT ?
      ''',
      [...aliases, limit],
    );
  }

  // ---------------------------------------------------------------------------
  // Deload history
  // ---------------------------------------------------------------------------

  Future<void> saveDeloadRecord({
    required String startDate,
    required String endDate,
    required String reason,
    required double fatigueScore,
    required int remainingSessions,
    String? userId,
  }) async {
    final db = await database;
    await db.insert('deload_history', {
      'user_id': userId,
      'start_date': startDate,
      'end_date': endDate,
      'reason': reason,
      'fatigue_score': fatigueScore,
      'remaining_sessions': remainingSessions,
    });
  }

  /// 마지막으로 종료된 디로드 사이클 (remaining_sessions = 0, id 최신)
  Future<Map<String, dynamic>?> getLastCompletedDeloadRecord(
      {String? userId}) async {
    final db = await database;
    final res = await db.query(
      'deload_history',
      where: 'remaining_sessions = 0 AND user_id IS ?',
      whereArgs: [userId],
      orderBy: 'id DESC',
      limit: 1,
    );
    return res.isNotEmpty ? res.first : null;
  }

  Future<bool> isCurrentlyInDeload({String? userId}) async {
    final db = await database;
    final res = await db.rawQuery('''
      SELECT COUNT(*) AS cnt FROM deload_history
      WHERE remaining_sessions > 0 AND user_id IS ?
    ''', [userId]);
    final count = Sqflite.firstIntValue(res) ?? 0;
    return count > 0;
  }

  /// 한 번 선택한 디로드 운동을 완료한다. 구버전 다회차/중복 활성 행도 함께 닫는다.
  /// 기존 호출 호환을 위해 이름을 유지하며 실제 종료 시점을 원자적으로 저장한다.
  Future<void> decrementDeloadSession({String? userId}) async {
    final db = await database;
    await db.update(
      'deload_history',
      {
        'remaining_sessions': 0,
        'end_date': DateTime.now().toIso8601String(),
      },
      where: 'remaining_sessions > 0 AND user_id IS ?',
      whereArgs: [userId],
    );
  }

  /// 미완료 디로드를 취소한다. 완료 이력을 만들지 않아 회복 쿨다운도 시작하지 않는다.
  Future<void> endActiveDeload({String? userId}) async {
    final db = await database;
    await db.delete('deload_history',
        where: 'remaining_sessions > 0 AND user_id IS ?', whereArgs: [userId]);
  }

  // ---------------------------------------------------------------------------
  // Workout history — date range queries (주간 레포트용)
  // ---------------------------------------------------------------------------

  /// 날짜 범위 내의 모든 운동 기록 조회
  Future<List<Map<String, dynamic>>> getHistoryForDateRange(
    String startDate,
    String endDate, {
    String? userId,
  }) async {
    final db = await database;
    return db.rawQuery('''
      SELECT * FROM workout_history
      WHERE SUBSTR(date, 1, 10) >= ? AND SUBSTR(date, 1, 10) <= ?
        ${userId == null ? '' : 'AND user_id = ?'}
      ORDER BY date ASC
    ''', [startDate, endDate, if (userId != null) userId]);
  }

  /// 최근 N주간의 주별 총 볼륨 리스트 반환 (최신순, 이번 주 제외)
  Future<List<double>> getWeeklyVolumes(int weekCount) async {
    final db = await instance.database;
    final now = DateTime.now();

    final results = <double>[];
    for (int i = 1; i <= weekCount; i++) {
      final weekEnd =
          now.subtract(Duration(days: 7 * i - (7 - now.weekday % 7)));
      final weekStart = weekEnd.subtract(const Duration(days: 6));
      final startStr = _dateStr(weekStart);
      final endStr = _dateStr(weekEnd);

      final rows = await db.rawQuery('''
        SELECT COALESCE(SUM(weight * reps), 0) AS volume
        FROM workout_history
        WHERE SUBSTR(date, 1, 10) >= ? AND SUBSTR(date, 1, 10) <= ?
      ''', [startStr, endStr]);

      final volume = (rows.first['volume'] as num?)?.toDouble() ?? 0;
      results.add(volume);
    }
    return results;
  }

  /// 유산소 기록 일괄 저장
  Future<void> saveCardioHistory(List<Map<String, dynamic>> rows) async {
    final db = await database;
    final batch = db.batch();
    for (final r in rows) {
      batch.insert('cardio_history', r);
    }
    await batch.commit(noResult: true);
  }

  /// [source] 가 일치하는 행만 삭제 (예: [kCardioSourceHealth] 로 웨어러블 동기화 구간 초기화).
  /// [startDate], [endDate] 는 'YYYY-MM-DD'.
  Future<void> deleteCardioBySourceInDateRange(
    String userId,
    String startDate,
    String endDate,
    String source,
  ) async {
    final db = await instance.database;
    await db.delete(
      'cardio_history',
      where:
          'user_id = ? AND SUBSTR(date, 1, 10) >= ? AND SUBSTR(date, 1, 10) <= ? AND source = ?',
      whereArgs: [userId, startDate, endDate, source],
    );
  }

  Future<void> updateCardioSyncedAtByExternalIds(
    List<String> externalIds,
    String syncedAtIso,
  ) async {
    if (externalIds.isEmpty) return;
    final db = await instance.database;
    final batch = db.batch();
    for (final id in externalIds) {
      batch.update(
        'cardio_history',
        {'synced_at': syncedAtIso},
        where: 'external_id = ?',
        whereArgs: [id],
      );
    }
    await batch.commit(noResult: true);
  }

  /// 날짜 범위 내 유산소 기록 (주간 레포트용)
  Future<List<Map<String, dynamic>>> getCardioHistoryForDateRange(
    String startDate,
    String endDate, {
    String? userId,
  }) async {
    final db = await database;
    return db.rawQuery('''
      SELECT * FROM cardio_history
      WHERE merged_into IS NULL AND SUBSTR(date, 1, 10) >= ? AND SUBSTR(date, 1, 10) <= ?
        ${userId == null ? '' : 'AND user_id = ?'}
      ORDER BY date ASC, id ASC
    ''', [startDate, endDate, if (userId != null) userId]);
  }

  /// 최근 N주간의 주별 유산소 급성 부하 합계 (duration_minutes × max(rpe,1)) — 최신순, 이번 주 제외
  /// [getWeeklyVolumes] 와 동일한 롤링 주간 윈도우.
  Future<List<double>> getWeeklyCardioLoads(int weekCount) async {
    final db = await instance.database;
    final now = DateTime.now();

    final results = <double>[];
    for (int i = 1; i <= weekCount; i++) {
      final weekEnd =
          now.subtract(Duration(days: 7 * i - (7 - now.weekday % 7)));
      final weekStart = weekEnd.subtract(const Duration(days: 6));
      final startStr = _dateStr(weekStart);
      final endStr = _dateStr(weekEnd);

      final rows = await db.rawQuery('''
        SELECT COALESCE(SUM(
          duration_minutes * (CASE WHEN COALESCE(rpe, 0) < 1 THEN 1.0 ELSE rpe END)
        ), 0) AS load_sum
        FROM cardio_history
        WHERE merged_into IS NULL AND SUBSTR(date, 1, 10) >= ? AND SUBSTR(date, 1, 10) <= ?
      ''', [startStr, endStr]);

      final load = (rows.first['load_sum'] as num?)?.toDouble() ?? 0;
      results.add(load);
    }
    return results;
  }

  static String _dateStr(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  // ---------------------------------------------------------------------------
  // Weekly reports
  // ---------------------------------------------------------------------------

  Future<void> saveWeeklyReport({
    required String weekStart,
    required String weekEnd,
    required String reportJson,
    required String generatedAt,
  }) async {
    final db = await instance.database;
    await db.insert(
      'weekly_reports',
      {
        'week_start': weekStart,
        'week_end': weekEnd,
        'report_json': reportJson,
        'generated_at': generatedAt,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<Map<String, dynamic>?> getWeeklyReport(String weekStart) async {
    final db = await instance.database;
    final res = await db.query(
      'weekly_reports',
      where: 'week_start = ?',
      whereArgs: [weekStart],
      limit: 1,
    );
    return res.isNotEmpty ? res.first : null;
  }

  Future<List<Map<String, dynamic>>> getRecentWeeklyReports(int limit) async {
    final db = await instance.database;
    return db.query(
      'weekly_reports',
      orderBy: 'week_start DESC',
      limit: limit,
    );
  }

  // ---------------------------------------------------------------------------
  // User profile (온보딩 설문)
  // ---------------------------------------------------------------------------

  Future<void> saveUserProfile(Map<String, dynamic> profile) async {
    final db = await instance.database;
    final existing = await getUserProfile();
    if (existing != null) {
      final merged = Map<String, dynamic>.from(existing);
      merged.addAll(profile);
      await db.insert(
        'user_profile',
        merged,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } else {
      await db.insert(
        'user_profile',
        profile,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
  }

  Future<Map<String, dynamic>?> getUserProfile() async {
    final db = await instance.database;
    final res = await db.query('user_profile', limit: 1);
    return res.isNotEmpty ? res.first : null;
  }

  Future<bool> hasUserProfile() async {
    final db = await instance.database;
    final count = Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM user_profile'));
    return (count ?? 0) > 0;
  }

  /// remaining_sessions > 0인 활성 디로드 레코드 반환 (없으면 null)
  Future<Map<String, dynamic>?> getActiveDeloadRecord({String? userId}) async {
    final db = await database;
    final res = await db.query(
      'deload_history',
      where: 'remaining_sessions > 0 AND user_id IS ?',
      whereArgs: [userId],
      orderBy: 'id DESC',
      limit: 1,
    );
    return res.isNotEmpty ? res.first : null;
  }
}
