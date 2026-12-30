import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:sqflite/sqflite.dart';

typedef BodyEntry = ({String date, Map<String, Object> data});

Future<List<BodyEntry>> readBodyEntries(DatabaseExecutor db, String owner,
    {void Function()? onInvalid}) async {
  if (owner.trim().isEmpty) throw const FormatException();
  final rows = await db.query('body_composition_measurements',
      columns: const [
        'date',
        'weight_kg',
        'muscle_kg',
        'kind',
        'value',
        'height_cm',
        'age_years',
        'equation_sex',
      ],
      where: 'user_id = ?',
      whereArgs: [owner],
      orderBy: 'date ASC');
  final entries = <BodyEntry>[];
  for (final row in rows) {
    try {
      final date = row['date'] as String;
      validateNutritionDate(date);
      final kind = BodyCompositionKind.values.asNameMap()[row['kind']];
      if (kind == null && row['kind'] != null) throw const FormatException();
      final m = BodyCompositionMeasurement(
        date: date,
        kind: kind,
        weightKg: (row['weight_kg'] as num?)?.toDouble(),
        muscleKg: (row['muscle_kg'] as num?)?.toDouble(),
        value: (row['value'] as num?)?.toDouble(),
        heightCm: (row['height_cm'] as num?)?.toDouble(),
        ageYears: row['age_years'] as int?,
        equationSex:
            RestingEnergyEquationSex.values.asNameMap()[row['equation_sex']],
      );
      if (!m.isValid) throw const FormatException();
      if (kind == null && m.weightKg == null && m.muscleKg == null) continue;
      entries.add((
        date: date,
        data: <String, Object>{
          'kind': kind?.name ?? 'weightOnly',
          if (m.weightKg != null) 'weight': m.weightKg!,
          if (m.muscleKg != null) 'muscle': m.muscleKg!,
          if (m.value != null) 'value': m.value!,
          if (kind == BodyCompositionKind.heightWeight) ...{
            'height': m.heightCm!,
            'age': m.ageYears!,
            'sex': m.equationSex!.name,
          },
        }
      ));
    } catch (e) {
      if (onInvalid == null ||
          !(e is FormatException || e is ArgumentError || e is TypeError)) {
        rethrow;
      }
      onInvalid();
    }
  }
  return entries;
}
