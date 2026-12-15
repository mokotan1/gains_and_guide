import 'package:sqflite/sqflite.dart';

import '../../../core/database/database_helper.dart';
import '../domain/daily_energy.dart';
import '../domain/food_entry.dart';

class BodyCompositionRepository {
  BodyCompositionRepository(this._db);

  final DatabaseHelper _db;
  static const _table = 'body_composition_measurements';

  Future<BodyCompositionMeasurement?> latestThrough(
    String userId,
    String date,
  ) async {
    validateNutritionDate(date);
    final db = await _db.database;
    return _latest(db, userId, through: date);
  }

  Future<BodyCompositionMeasurement?> _latest(
    DatabaseExecutor db,
    String userId, {
    String? through,
    bool withWeight = false,
  }) async {
    final rows = await db.query(
      _table,
      where: 'user_id = ?'
          '${through == null ? '' : ' AND date <= ?'}'
          '${withWeight ? ' AND weight_kg > 0' : ''}',
      whereArgs: [userId, if (through != null) through],
      orderBy: 'date DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return BodyCompositionMeasurement(
      date: row['date']! as String,
      weightKg: (row['weight_kg'] as num?)?.toDouble(),
      muscleKg: (row['muscle_kg'] as num?)?.toDouble(),
      kind: BodyCompositionKind.values.asNameMap()[row['kind']],
      value: (row['value'] as num?)?.toDouble(),
      heightCm: (row['height_cm'] as num?)?.toDouble(),
      ageYears: row['age_years'] as int?,
      equationSex:
          RestingEnergyEquationSex.values.asNameMap()[row['equation_sex']],
    );
  }

  Future<BodyCompositionMeasurement?> latestWeightThrough(
      String userId, String date) async {
    validateNutritionDate(date);
    return _latest(await _db.database, userId, through: date, withWeight: true);
  }

  Future<void> save(
    String userId,
    BodyCompositionMeasurement measurement,
  ) async {
    _validateMeasurement(userId, measurement);
    await _write(await _db.database, userId, measurement);
  }

  Future<void> saveBodyProfile(
    String userId,
    String today, {
    required double weightKg,
    required double muscleKg,
  }) async {
    validateNutritionDate(today);
    if (userId.trim().isEmpty ||
        !weightKg.isFinite ||
        weightKg < 0 ||
        !muscleKg.isFinite ||
        muscleKg < 0) {
      throw ArgumentError('체중과 골격근량을 확인해 주세요.');
    }
    final db = await _db.database;
    await db.transaction((txn) async {
      if (weightKg > 0) {
        final previous = await _latest(txn, userId, through: today);
        final merged = BodyCompositionMeasurement(
          date: today,
          weightKg: weightKg,
          muscleKg: muscleKg > 0 ? muscleKg : null,
          kind: previous?.kind,
          value: previous?.value,
          heightCm: previous?.heightCm,
          ageYears: previous?.ageYears,
          equationSex: previous?.equationSex,
        );
        _validateMeasurement(userId, merged);
        await _write(txn, userId, merged);
      }
      await _writeProfile(txn, weightKg: weightKg, muscleKg: muscleKg);
    });
  }

  Future<void> saveAndSyncProfile(
    String userId,
    BodyCompositionMeasurement measurement, {
    required String today,
  }) async {
    _validateMeasurement(userId, measurement);
    validateNutritionDate(today);
    final db = await _db.database;
    await db.transaction((txn) async {
      if (measurement.weightKg != null || measurement.muscleKg != null) {
        final latest = await _latest(txn, userId);
        if (measurement.date == today ||
            latest == null ||
            measurement.date.compareTo(latest.date) > 0) {
          await _writeProfile(txn,
              weightKg: measurement.weightKg, muscleKg: measurement.muscleKg);
        }
      }
      await _write(txn, userId, measurement);
    });
  }

  void _validateMeasurement(
      String userId, BodyCompositionMeasurement measurement) {
    validateNutritionDate(measurement.date);
    if (userId.trim().isEmpty || !measurement.isValid) {
      throw ArgumentError('체성분 측정값을 확인해 주세요.');
    }
  }

  Future<int> _write(DatabaseExecutor db, String userId,
          BodyCompositionMeasurement measurement) =>
      db.insert(
        _table,
        {
          'user_id': userId,
          'date': measurement.date,
          'weight_kg': measurement.weightKg,
          'muscle_kg': measurement.muscleKg,
          'kind': measurement.kind?.name,
          'value': measurement.value,
          'height_cm': measurement.heightCm,
          'age_years': measurement.ageYears,
          'equation_sex': measurement.equationSex?.name,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );

  Future<void> _writeProfile(DatabaseExecutor db,
      {required double? weightKg, required double? muscleKg}) async {
    final values = {
      if (weightKg != null) 'weight': weightKg,
      if (muscleKg != null) 'muscle_mass': muscleKg,
    };
    await DatabaseHelper.writeBodyProfile(db, values);
  }
}
