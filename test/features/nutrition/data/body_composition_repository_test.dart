import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/nutrition/data/body_composition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('schema 25 retains older BMRs and round-trips measurements by date',
      () async {
    final directory = await Directory.systemTemp.createTemp('height_weight_');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/body.db';
    final old = await openDatabase(path, version: 25, onCreate: (db, _) async {
      await db.execute('''
        CREATE TABLE body_composition_measurements (
          user_id TEXT NOT NULL, date TEXT NOT NULL, weight_kg REAL,
          muscle_kg REAL, kind TEXT, value REAL, PRIMARY KEY (user_id, date)
        )
      ''');
      await db.insert('body_composition_measurements', {
        'user_id': 'a',
        'date': '2026-12-06',
        'kind': 'measuredBmr',
        'value': 1820,
      });
    });
    await old.close();

    final helper = await DatabaseHelper.openForTesting(path);
    addTearDown((await helper.database).close);
    final repo = BodyCompositionRepository(helper);
    await repo.save(
      'a',
      const BodyCompositionMeasurement(
        date: '2026-12-07',
        weightKg: 75,
        kind: BodyCompositionKind.heightWeight,
        heightCm: 175,
        ageYears: 30,
        equationSex: RestingEnergyEquationSex.female,
      ),
    );
    expect((await repo.latestThrough('a', '2026-12-06'))?.dailyBmr, 1820);
    expect((await repo.latestThrough('a', '2026-12-08'))?.dailyBmr, 1532.75);
    expect(await repo.latestThrough('b', '2026-12-08'), isNull);
  });

  test('schema 24 preserves the legacy profile and scopes dated measurements',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('body_composition_');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/body.db';
    final old = await openDatabase(path, version: 24, onCreate: (db, _) async {
      await db.execute(
        'CREATE TABLE body_profile (id INTEGER PRIMARY KEY, weight REAL, muscle_mass REAL)',
      );
      await db
          .insert('body_profile', {'id': 1, 'weight': 75, 'muscle_mass': 32});
    });
    await old.close();

    final helper = await DatabaseHelper.openForTesting(path);
    final db = await helper.database;
    addTearDown(db.close);
    expect((await db.query('body_profile')).single['weight'], 75);
    final repo = BodyCompositionRepository(helper);

    for (final (owner, date, kcal) in [
      ('a', '2026-12-03', 1800.0),
      ('a', '2026-12-08', 1880.0),
      ('b', '2026-12-03', 1300.0),
      ('a', '2026-12-08', 1900.0),
    ]) {
      await repo.save(
          owner,
          BodyCompositionMeasurement(
            date: date,
            kind: BodyCompositionKind.measuredBmr,
            value: kcal,
          ));
    }

    expect(await repo.latestThrough('a', '2026-12-02'), isNull);
    expect((await repo.latestThrough('a', '2026-12-07'))?.dailyBmr, 1800);
    expect((await repo.latestThrough('a', '2026-12-08'))?.dailyBmr, 1900);
    expect((await repo.latestThrough('b', '2026-12-08'))?.dailyBmr, 1300);
    expect(await repo.latestThrough('c', '2026-12-08'), isNull);
  });
}
