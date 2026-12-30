import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/record_metrics.dart';
import 'package:gains_and_guide/features/records/data/activity_transfer.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  setUpAll(sqfliteFfiInit);
  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    addTearDown(db.close);
    await RecordMetrics.migrate(db);
  });

  test('only owned web fields per local day, preserving zero and units',
      () async {
    final metrics = RecordMetrics(db);
    await metrics.saveDay('mine', '2026-03-02', 'Asia/Seoul',
        expectedVersion: 0,
        fastingWeightKg: 64.5,
        sleepMinutes: 395,
        bodyFatPct: 24,
        waterMl: 0,
        caffeineMg: 50.5,
        alcoholG: 0,
        fatigue: 0,
        soreness: 8);
    await metrics.saveDay('mine', '2026-03-03', 'Asia/Seoul',
        expectedVersion: 0, foodComplete: true);
    await metrics.saveDay('other', '2026-03-01', 'Asia/Seoul',
        expectedVersion: 0, sleepMinutes: 10);
    await db.execute("""INSERT INTO daily_activity VALUES
      ('mine','2026-03-02',540,1,0,0,'local',200.25,1050),
      ('other','2026-03-02',540,1,0,9,'local',999,1500),
      ('mine','2026-03-01',540,1,1,20,NULL,NULL,NULL),
      ('mine','2026-02-30',540,1,1,25,NULL,NULL,NULL),
      ('mine','2026-03-03',540,1,1,NULL,NULL,NULL,1250)""");
    final result =
        await db.transaction((tx) => readActivityEntries(tx, 'mine'));
    expect(result.map((r) => r.date), ['2026-03-01', '2026-03-02']);
    expect(result.first.data, {'steps': 20});
    expect(result.last.data, {
      'fastingWeight': 64.5,
      'sleep': 395,
      'water': 0,
      'caffeine': 50.5,
      'alcohol': 0,
      'fatigue': 0,
      'soreness': 8,
      'steps': 0,
      'life': 200.25,
    });
    await expectLater(readActivityEntries(db, ' '), throwsArgumentError);
    expect(await readActivityEntries(db, 'unknown'), isEmpty);
  });

  test('manual exercise is counted once, without merged or health rows',
      () async {
    await db.execute("""CREATE TABLE cardio_history (
      user_id TEXT, date TEXT, cardio_name TEXT, duration_minutes REAL,
      source TEXT, calories REAL, merged_into INTEGER)""");
    await db.execute("""INSERT INTO cardio_history VALUES
      ('mine','2026-05-02T15:15','run',20,'manual',125,NULL),
      ('mine','2026-05-02','walk',10,'manual',50.5,NULL),
      ('mine','2026-05-02','run',20,'manual',125,1),
      ('mine','2026-05-02','run',20,'health',125,NULL),
      ('mine','2026-05-02','HealthSync|run',20,'manual',125,NULL),
      ('other','2026-05-02','run',20,'manual',75,NULL),
      ('mine','2026-05-03','run',20,'manual',125,NULL)""");
    await db.execute("""INSERT INTO daily_activity VALUES
      ('mine','2026-05-02',540,1,1,NULL,NULL,500,2050)""");
    final result = await readActivityEntries(db, 'mine');
    expect(result.map((r) => r.date), ['2026-05-02', '2026-05-03']);
    expect(result.first.data, {'exercise': 175.5, 'life': 324.5});
    expect(result.last.data, {'exercise': 125});
  });
}
