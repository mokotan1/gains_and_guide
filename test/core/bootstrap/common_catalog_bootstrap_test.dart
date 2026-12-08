import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/bootstrap/database_bootstrap.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Isolate the legacy singleton-based seed helpers from the test database.
class _LocalCatalogDatabase extends DatabaseHelper {
  _LocalCatalogDatabase(super.db) : super.forTesting();

  @override
  Future<bool> isExerciseCatalogEmpty() async =>
      (await (await database).query('exercise_catalog', limit: 1)).isEmpty;

  @override
  Future<bool> isCardioCatalogEmpty() async =>
      (await (await database).query('cardio_catalog', limit: 1)).isEmpty;

  @override
  Future<void> seedExerciseCatalog(List<Map<String, dynamic>> rows) =>
      _seed('exercise_catalog', rows);

  @override
  Future<void> seedCardioCatalog(List<Map<String, dynamic>> rows) =>
      _seed('cardio_catalog', rows);

  Future<void> _seed(String table, List<Map<String, dynamic>> rows) async {
    final batch = (await database).batch();
    for (final row in rows) {
      batch.insert(table, row);
    }
    await batch.commit(noResult: true);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late DatabaseHelper helper;
  setUp(() async {
    final schema = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    db = await schema.database;
    helper = _LocalCatalogDatabase(db);
    await db.insert('exercise_catalog', {
      'id': 75,
      'name': 'Barbell Squat',
      'instructions': 'existing notes',
    });
    await db.insert('cardio_catalog', {'id': 30, 'name': 'Bicycling'});
    await db.insert('workout_history', {'name': '백 스쿼트', 'weight': 77.5});
  });
  tearDown(() => db.close());

  test('existing installations receive missing common strength and cardio',
      () async {
    await DatabaseBootstrap.run(helper);
    expect(
        await db.query('exercise_catalog',
            where: 'name = ?', whereArgs: ['Bird Dog']),
        hasLength(1));
    expect(
        await db.query('cardio_catalog',
            where: 'name = ?', whereArgs: ['Swimming']),
        hasLength(1));
    final old = (await db.query('exercise_catalog', where: 'id = 75')).single;
    expect(old['name'], 'Barbell Squat');
    expect(old['instructions'], 'existing notes');
    expect((await db.query('workout_history')).single['weight'], 77.5);
  });

  test('repeated startup does not duplicate additions or change existing IDs',
      () async {
    await DatabaseBootstrap.run(helper);
    final strength = await db.query('exercise_catalog', orderBy: 'id');
    final cardio = await db.query('cardio_catalog', orderBy: 'id');
    await DatabaseBootstrap.run(helper);
    expect(await db.query('exercise_catalog', orderBy: 'id'), strength);
    expect(await db.query('cardio_catalog', orderBy: 'id'), cardio);
  });

  test('an existing common exercise is not overwritten or inserted again',
      () async {
    await db.insert('exercise_catalog', {
      'id': 90,
      'name': 'Machine Lateral Raise',
      'instructions': 'user-adjusted machine setup',
    });
    await DatabaseBootstrap.run(helper);
    final rows = await db.query('exercise_catalog',
        where: 'name = ?', whereArgs: ['Machine Lateral Raise']);
    expect(rows, hasLength(1));
    expect(rows.single['id'], 90);
    expect(rows.single['instructions'], 'user-adjusted machine setup');
  });

  test('a failed cardio insertion rolls back the whole pack and can retry',
      () async {
    await db.execute('''CREATE TRIGGER block_common_seed
      BEFORE INSERT ON cardio_catalog WHEN NEW.name = 'Swimming'
      BEGIN SELECT RAISE(ABORT, 'test seed failure'); END''');
    await DatabaseBootstrap.run(helper);
    expect(await db.query('exercise_catalog'), hasLength(1));
    expect(await db.query('cardio_catalog'), hasLength(1));
    await db.execute('DROP TRIGGER block_common_seed');
    await DatabaseBootstrap.run(helper);
    expect(
        await db.query('cardio_catalog',
            where: 'name = ?', whereArgs: ['Swimming']),
        hasLength(1));
  });

  test('fresh database receives both the base catalog and common additions',
      () async {
    await db.delete('exercise_catalog');
    await db.delete('cardio_catalog');
    await DatabaseBootstrap.run(helper);
    expect(
        await db.query('exercise_catalog',
            where: 'name = ?', whereArgs: ['Barbell Squat']),
        hasLength(1));
    expect(
        await db.query('exercise_catalog',
            where: 'name = ?', whereArgs: ['Bird Dog']),
        hasLength(1));
    expect(
        await db
            .query('cardio_catalog', where: 'name = ?', whereArgs: ['Walking']),
        hasLength(1));
    expect(
        await db.query('cardio_catalog',
            where: 'name = ?', whereArgs: ['Walking, Treadmill']),
        hasLength(1));
  });
}
