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

  const today = '2026-12-08';
  late Database db;
  late BodyCompositionRepository repo;

  setUp(() async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    db = await helper.database;
    repo = BodyCompositionRepository(helper);
  });
  tearDown(() => db.close());

  test('upgrading v30 adds only the optional weight fallback', () async {
    final directory = await Directory.systemTemp.createTemp('legacy_weight_');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/body.db';
    final old = await openDatabase(path, version: 30, onCreate: (db, _) async {
      await db.execute(
          'CREATE TABLE body_profile (id INTEGER PRIMARY KEY, weight REAL, muscle_mass REAL)');
      await db
          .insert('body_profile', {'id': 1, 'weight': 84, 'muscle_mass': 32});
    });
    await old.close();
    final upgraded = await DatabaseHelper.openForTesting(path);
    final upgradedDb = await upgraded.database;
    addTearDown(upgradedDb.close);
    expect(await upgraded.getProfile(), {
      'id': 1,
      'weight': 84,
      'muscle_mass': 32,
      'legacy_weight_kg': null,
    });
  });

  test('retains the undated profile weight before the first edit', () async {
    await db.insert('body_profile', {'id': 1, 'weight': 84});
    await repo.saveBodyProfile('a', today, weightKg: 90, muscleKg: 33);
    await repo.saveBodyProfile('a', '2026-12-09', weightKg: 92, muscleKg: 33);
    final profile = (await db.query('body_profile')).single;
    expect(profile['legacy_weight_kg'], 84);
    expect(profile['weight'], 92);
    expect((await repo.latestThrough('a', today))?.weightKg, 90);
    expect(await repo.latestThrough('a', '2026-12-07'), isNull);
  });

  test('profile save copies the method forward and recomputes estimated BMR',
      () async {
    await repo.save(
        'a',
        const BodyCompositionMeasurement(
          date: '2026-12-07',
          weightKg: 85,
          muscleKg: 32,
          kind: BodyCompositionKind.bodyFatPercent,
          value: 29.5,
        ));
    await repo.saveBodyProfile('a', today, weightKg: 80, muscleKg: 33);

    final measurement = (await repo.latestThrough('a', today))!;
    expect(measurement.date, today);
    expect(measurement.weightKg, 80);
    expect(measurement.muscleKg, 33);
    expect(measurement.kind, BodyCompositionKind.bodyFatPercent);
    expect(measurement.value, 29.5);
    expect(measurement.dailyBmr, closeTo(1740.8, 0.0001));
    expect((await repo.latestThrough('a', '2026-12-07'))?.weightKg, 85);
    expect(await repo.latestThrough('b', today), isNull);
    expect((await db.query('body_profile')).single['weight'], 80);
  });

  test('profile save keeps a stored BMR and skips zero-weight measurements',
      () async {
    await repo.save(
        'a',
        const BodyCompositionMeasurement(
          date: '2026-12-07',
          kind: BodyCompositionKind.measuredBmr,
          value: 1665,
        ));
    await repo.saveBodyProfile('a', today, weightKg: 0, muscleKg: 0);
    expect((await repo.latestThrough('a', today))?.date, '2026-12-07');
    await repo.saveBodyProfile('a', today, weightKg: 85, muscleKg: 32);
    expect((await repo.latestThrough('a', today))?.dailyBmr, 1665);
  });

  test('composition edits sync today or a new latest measurement only',
      () async {
    await repo.saveAndSyncProfile(
        'a',
        const BodyCompositionMeasurement(
          date: '2026-12-07',
          weightKg: 83,
          muscleKg: 31,
        ),
        today: today);
    await repo.saveAndSyncProfile(
        'a',
        const BodyCompositionMeasurement(
          date: '2026-12-06',
          weightKg: 90,
          muscleKg: 32,
        ),
        today: today);
    expect((await db.query('body_profile')).single['weight'], 83);

    await repo.saveAndSyncProfile(
        'a',
        const BodyCompositionMeasurement(
          date: today,
          weightKg: 81,
        ),
        today: today);
    expect((await db.query('body_profile')).single['weight'], 81);
    expect((await db.query('body_profile')).single['muscle_mass'], 31);

    await repo.saveAndSyncProfile(
        'a',
        const BodyCompositionMeasurement(
          date: today,
          kind: BodyCompositionKind.measuredBmr,
          value: 1665,
        ),
        today: today);
    expect((await db.query('body_profile')).single['weight'], 81);
  });

  test('an invalid merged measurement rolls back the profile update', () async {
    await repo.saveBodyProfile('a', today, weightKg: 80, muscleKg: 33);
    await repo.save(
        'a',
        const BodyCompositionMeasurement(
          date: today,
          weightKg: 80,
          muscleKg: 33,
          kind: BodyCompositionKind.fatFreeMass,
          value: 60,
        ));

    await expectLater(
      repo.saveBodyProfile('a', today, weightKg: 50, muscleKg: 30),
      throwsArgumentError,
    );
    expect((await db.query('body_profile')).single['weight'], 80);
    expect((await repo.latestThrough('a', today))?.value, 60);
  });
}
