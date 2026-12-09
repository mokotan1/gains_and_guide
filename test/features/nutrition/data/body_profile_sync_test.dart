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
