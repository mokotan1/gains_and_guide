import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../../features/nutrition/domain/daily_energy.dart';
import '../../features/nutrition/domain/food_entry.dart';
import '../../features/nutrition/domain/food_nutrients.dart';

/// Additive v31 extension. Older installs can still read every original table.
class RecordMetrics {
  const RecordMetrics(this.db);
  final Database db;

  static Future<void> migrate(DatabaseExecutor tx) async {
    await tx.execute('''CREATE TABLE IF NOT EXISTS daily_metrics (
      user_id TEXT NOT NULL CHECK(length(trim(user_id))>0), local_date TEXT NOT NULL,
      tz TEXT NOT NULL CHECK(length(trim(tz))>0),
      fasting_weight_kg REAL CHECK(fasting_weight_kg > 0 AND fasting_weight_kg <= 1000),
      body_fat_pct REAL CHECK(body_fat_pct BETWEEN 0 AND 100),
      sleep_minutes INTEGER CHECK(sleep_minutes BETWEEN 0 AND 1440),
      food_complete INTEGER CHECK(food_complete IN (0,1)),
      fatigue INTEGER CHECK(fatigue BETWEEN 0 AND 10),
      soreness INTEGER CHECK(soreness BETWEEN 0 AND 10),
      water_ml INTEGER CHECK(water_ml BETWEEN 0 AND 100000),
      caffeine_mg REAL CHECK(caffeine_mg BETWEEN 0 AND 100000),
      alcohol_g REAL CHECK(alcohol_g BETWEEN 0 AND 10000),
      version INTEGER NOT NULL DEFAULT 1 CHECK(version>0),
      PRIMARY KEY(user_id,local_date)
    )''');
    await tx.execute('''CREATE TABLE IF NOT EXISTS daily_activity (
      user_id TEXT NOT NULL, local_date TEXT NOT NULL, utc_offset_minutes INTEGER NOT NULL,
      observed_ms INTEGER NOT NULL, day_closed INTEGER NOT NULL CHECK(day_closed IN (0,1)),
      steps INTEGER CHECK(steps>=0), step_source TEXT,
      active_kcal REAL CHECK(active_kcal>=0), total_kcal REAL CHECK(total_kcal>=0),
      PRIMARY KEY(user_id,local_date)
    )''');
    final tables =
        (await tx.rawQuery("SELECT name FROM sqlite_master WHERE type='table'"))
            .map((row) => row['name'])
            .toSet();
    if (tables.contains('workout_history')) {
      await tx.execute('''CREATE TABLE IF NOT EXISTS set_timing (
        history_id INTEGER PRIMARY KEY REFERENCES workout_history(id) ON DELETE CASCADE,
        set_id TEXT NOT NULL UNIQUE, session_id TEXT,
        started_ms INTEGER, ended_ms INTEGER, rest_seconds INTEGER CHECK(rest_seconds BETWEEN 0 AND 86400),
        CHECK(started_ms IS NULL OR ended_ms IS NULL OR ended_ms >= started_ms)
      )''');
      // A local ID is not an account claim. Only owned rows get a web key.
      const uuid = """lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) ||
        '-4' || substr(hex(randomblob(2)),2) || '-' ||
        substr('89ab',1+(random() & 3),1) || substr(hex(randomblob(2)),2)
        || '-' || hex(randomblob(6)))""";
      await tx.execute('''INSERT INTO set_timing(history_id,set_id)
        SELECT h.id,$uuid FROM workout_history h
        WHERE length(trim(h.user_id))>0 AND NOT EXISTS
        (SELECT 1 FROM set_timing s WHERE s.history_id=h.id)''');
      await tx.execute('''CREATE TRIGGER IF NOT EXISTS create_set_timing
        AFTER INSERT ON workout_history WHEN length(trim(NEW.user_id))>0
        BEGIN INSERT INTO set_timing(history_id,set_id) VALUES(NEW.id,$uuid); END''');
    }
    if (tables.contains('food_entries')) {
      await tx.execute('''CREATE TABLE IF NOT EXISTS food_nutrient_recovery (
        user_id TEXT NOT NULL, entry_id TEXT NOT NULL,
        catalog_date TEXT, nutrients_json TEXT NOT NULL,
        PRIMARY KEY(user_id,entry_id),
        FOREIGN KEY(user_id,entry_id) REFERENCES food_entries(user_id,id) ON DELETE CASCADE
      )''');
      await tx
          .execute('''CREATE TRIGGER IF NOT EXISTS discard_changed_food_recovery
        AFTER UPDATE ON food_entries BEGIN
        DELETE FROM food_nutrient_recovery WHERE user_id=OLD.user_id AND entry_id=OLD.id;
        END''');
      // A changed meal invalidates earlier confirmation on both affected days.
      for (final event in ['INSERT', 'UPDATE', 'DELETE']) {
        final affected = [
          if (event != 'INSERT')
            '(user_id=OLD.user_id AND local_date=OLD.date)',
          if (event != 'DELETE') '(user_id=NEW.user_id AND local_date=NEW.date)'
        ].join(' OR ');
        await tx.execute(
            '''CREATE TRIGGER IF NOT EXISTS reset_food_completion_$event
          AFTER $event ON food_entries BEGIN
          UPDATE daily_metrics SET food_complete=NULL,version=version+1
          WHERE food_complete IS NOT NULL AND ($affected);
          END''');
      }
      await tx.execute('''CREATE VIEW IF NOT EXISTS resolved_food_entries AS
        SELECT f.*,coalesce(f.nutrients_json,r.nutrients_json) AS effective_nutrients_json,
        r.catalog_date AS recovered_from FROM food_entries f
        LEFT JOIN food_nutrient_recovery r ON f.user_id=r.user_id AND f.id=r.entry_id''');
    }
    if (tables.contains('cardio_history')) {
      await tx.execute('''CREATE VIEW IF NOT EXISTS review_walking_distance AS
        SELECT user_id,id,date,distance_km,duration_minutes,
        60.0*distance_km/duration_minutes AS speed_kmh FROM cardio_history
        WHERE merged_into IS NULL AND source='health' AND cardio_name='HealthSync|걷기'
        AND duration_minutes>0 AND distance_km*60.0>=10*duration_minutes''');
    }
  }

  /// Keep the original meal immutable, including zeroes and category estimates.
  /// Never request food codes over the network during a migration.
  Future<int> recoverFromCatalog(Database catalog) async {
    final missing = await db.rawQuery("""
      SELECT * FROM resolved_food_entries WHERE effective_nutrients_json IS NULL
      AND food_id GLOB 'mfds:?*' AND food_source='식품의약품안전처 식품영양성분DB'
    """);
    if (missing.isEmpty) return 0;
    final codes = missing
        .map((r) => (r['food_id'] as String).substring(5))
        .toSet()
        .toList();
    final matches = <String, Map<String, Object?>>{};
    for (var i = 0; i < codes.length; i += 500) {
      final batch = codes.skip(i).take(500).toList();
      for (final row in await catalog.query('foods',
          where: "code IN (${List.filled(batch.length, '?').join(',')})",
          whereArgs: batch)) {
        matches['mfds:${row['code']}'] = row;
      }
    }
    return db.transaction((tx) async {
      var count = 0;
      for (final f in missing) {
        final row = matches[f['food_id']];
        if (row == null ||
            row['name'] != f['food_name'] ||
            row['unit'] != f['food_unit'] ||
            row['basis'] != f['basis_quantity'] ||
            row['kcal'] != f['basis_calories'] ||
            (f['manufacturer'] != null &&
                row['manufacturer'] != f['manufacturer'])) {
          continue;
        }
        final nutrients = FoodNutrients.fromJsonText(row['nutrients']);
        if (nutrients.isEmpty) continue;
        count += await tx.rawUpdate(
            '''INSERT OR IGNORE INTO food_nutrient_recovery
          (user_id,entry_id,catalog_date,nutrients_json)
          SELECT user_id,id,?,? FROM food_entries WHERE user_id=? AND id=?
          AND food_id=? AND food_name=? AND food_unit=? AND basis_quantity=? AND basis_calories=?
          AND manufacturer IS ? AND food_source=? AND nutrients_json IS NULL''',
            [
              row['source_date'],
              jsonEncode(nutrients.toJson()),
              f['user_id'],
              f['id'],
              f['food_id'],
              f['food_name'],
              f['food_unit'],
              f['basis_quantity'],
              f['basis_calories'],
              f['manufacturer'],
              f['food_source']
            ]);
      }
      return count;
    });
  }

  Future<void> recoverInstalledCatalog(String filename) async {
    final file = path.join(path.dirname(db.path), filename);
    if (!await File(file).exists()) return;
    final catalog = await openReadOnlyDatabase(file, singleInstance: false);
    try {
      await recoverFromCatalog(catalog);
    } finally {
      await catalog.close();
    }
  }

  /// Full replacement, including explicit nulls. A stale writer must reload.
  Future<int> saveDay(
    String userId,
    String date,
    String tz, {
    required int expectedVersion,
    double? fastingWeightKg,
    double? bodyFatPct,
    int? sleepMinutes,
    bool? foodComplete,
    int? fatigue,
    int? soreness,
    int? waterMl,
    double? caffeineMg,
    double? alcoholG,
  }) async {
    validateNutritionDate(date);
    if (userId.trim().isEmpty ||
        tz.trim().isEmpty ||
        expectedVersion < 0 ||
        [fastingWeightKg, bodyFatPct, caffeineMg, alcoholG]
            .any((x) => x != null && !x.isFinite)) {
      throw ArgumentError('Invalid daily record');
    }
    final values = <String, Object?>{
      'tz': tz,
      'fasting_weight_kg': fastingWeightKg,
      'body_fat_pct': bodyFatPct,
      'sleep_minutes': sleepMinutes,
      'food_complete': foodComplete == null
          ? null
          : foodComplete
              ? 1
              : 0,
      'fatigue': fatigue,
      'soreness': soreness,
      'water_ml': waterMl,
      'caffeine_mg': caffeineMg,
      'alcohol_g': alcoholG,
      'version': expectedVersion + 1,
    };
    return db.transaction((tx) async {
      if (expectedVersion == 0) {
        if ((await tx.query('daily_metrics',
                columns: ['version'],
                where: 'user_id=? AND local_date=?',
                whereArgs: [userId, date]))
            .isNotEmpty) {
          throw StateError('Version conflict');
        }
        await tx.insert('daily_metrics',
            {'user_id': userId, 'local_date': date, ...values});
      } else if (await tx.update('daily_metrics', values,
              where: 'user_id=? AND local_date=? AND version=?',
              whereArgs: [userId, date, expectedVersion]) !=
          1) {
        throw StateError('Version conflict');
      }
      return expectedVersion + 1;
    });
  }

  Future<void> capture(String owner, DiaryEnergyWindow window,
      DiaryHealthDay day, DateTime observed) async {
    if (owner.trim().isEmpty ||
        window.isFuture ||
        day.status != DiaryHealthStatus.ready) {
      return;
    }
    final steps = day.stepsReadFailed ? null : day.steps;
    final values = <String, Object?>{
      if (steps != null && steps >= 0) ...{
        'steps': steps,
        'step_source': day.samsungSteps != null
            ? 'samsung'
            : day.usingLocalSteps
                ? 'local'
                : 'health_connect'
      },
      if (day.deviceActiveKcal case final double v when v.isFinite && v >= 0)
        'active_kcal': v,
      if (day.deviceTotalKcal case final double v when v.isFinite && v >= 0)
        'total_kcal': v,
    };
    if (values.isEmpty) return;
    final date = window.start.toIso8601String().substring(0, 10);
    final ms = observed.millisecondsSinceEpoch;
    await db.transaction((tx) async {
      final existing = await tx.query('daily_activity',
          where: 'user_id=? AND local_date=?', whereArgs: [owner, date]);
      if (existing.isNotEmpty && (existing.single['observed_ms'] as int) > ms) {
        return;
      }
      final data = {
        'utc_offset_minutes': window.start.timeZoneOffset.inMinutes,
        'observed_ms': ms,
        'day_closed': window.isToday ||
                (existing.isNotEmpty &&
                    ['steps', 'active_kcal', 'total_kcal'].any((k) =>
                        existing.single[k] != null && !values.containsKey(k)))
            ? 0
            : 1,
        ...values
      };
      if (existing.isEmpty) {
        await tx.insert(
            'daily_activity', {'user_id': owner, 'local_date': date, ...data});
      } else {
        await tx.update('daily_activity', data,
            where: 'user_id=? AND local_date=?', whereArgs: [owner, date]);
      }
    });
  }
}
