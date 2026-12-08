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
    final rows = await db.query(
      _table,
      where: 'user_id = ? AND date <= ?',
      whereArgs: [userId, date],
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

  Future<void> save(
    String userId,
    BodyCompositionMeasurement measurement,
  ) async {
    validateNutritionDate(measurement.date);
    if (userId.trim().isEmpty || !measurement.isValid) {
      throw ArgumentError('체성분 측정값을 확인해 주세요.');
    }
    final db = await _db.database;
    await db.insert(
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
  }
}
