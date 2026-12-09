import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/calendar_import/data/calendar_alias_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late CalendarAliasRepository repository;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    db = await helper.database;
    repository = CalendarAliasRepository(helper);
    await db.insert('exercise_catalog', {'id': 7, 'name': 'Barbell Squat'});
    await db.insert('exercise_catalog', {'id': 8, 'name': 'Dumbbell Row'});
    await db.insert('cardio_catalog', {'id': 7, 'name': 'Running'});
    await db.insert('cardio_catalog', {'id': 9, 'name': 'Walking'});
  });

  tearDown(() => db.close());

  test('aliases are scoped to their confirmed owner', () async {
    await repository.remember('A', '내 운동', catalogId: 7, isCardio: false);
    expect(await repository.getAliases('A'), {'내운동': 'strength:7'});
    expect(await repository.getAliases('B'), isEmpty);
    await repository.remember('B', '내 운동', catalogId: 9, isCardio: true);
    expect(await repository.getAliases('A'), {'내운동': 'strength:7'});
    expect(await repository.getAliases('B'), {'내운동': 'cardio:9'});
    expect(await db.query('calendar_exercise_aliases'), hasLength(2));
  });

  test('same numeric catalog ID keeps strength and cardio namespaces distinct',
      () async {
    await repository.remember('A', '스쿼트', catalogId: 7, isCardio: false);
    await repository.remember('A', '러닝', catalogId: 7, isCardio: true);
    expect(await repository.getAliases('A'), {
      '스쿼트': 'strength:7',
      '러닝': 'cardio:7',
    });
    expect((await db.query('exercise_catalog', where: 'id = 7')).single['name'],
        'Barbell Squat');
    expect((await db.query('cardio_catalog', where: 'id = 7')).single['name'],
        'Running');
    expect(
        await db.rawQuery('PRAGMA foreign_key_list(calendar_exercise_aliases)'),
        isEmpty);
  });

  test('updating an alias changes only that owner and retains other aliases',
      () async {
    await repository.remember('A', '공통 별칭', catalogId: 7, isCardio: false);
    await repository.remember('B', '공통 별칭', catalogId: 7, isCardio: true);
    await repository.remember('A', '별도 운동', catalogId: 8, isCardio: false);
    await repository.remember('A', '공통 별칭', catalogId: 9, isCardio: true);
    expect(await repository.getAliases('A'), {
      '공통별칭': 'cardio:9',
      '별도운동': 'strength:8',
    });
    expect(await repository.getAliases('B'), {'공통별칭': 'cardio:7'});
    expect(await db.query('calendar_exercise_aliases'), hasLength(3));
  });

  test('case, full-width punctuation and spaces use one normalized alias',
      () async {
    await repository.remember('A', ' ＤＢ－Row (로우)! ',
        catalogId: 8, isCardio: false);
    expect(await repository.getAliases('A'), {'dbrow로우': 'strength:8'});
    await repository.remember('A', 'db row 로우', catalogId: 7, isCardio: false);
    expect(await repository.getAliases('A'), {'dbrow로우': 'strength:7'});
    expect((await db.query('calendar_exercise_aliases')).single['alias'],
        'dbrow로우');
  });

  test('missing targets cannot insert or replace a confirmed alias', () async {
    await repository.remember('A', '보존할 운동', catalogId: 7, isCardio: false);
    for (final isCardio in [false, true]) {
      await expectLater(
          repository.remember('A', '없는 운동', catalogId: 999, isCardio: isCardio),
          throwsStateError);
      await expectLater(
          repository.remember('A', '보존할 운동',
              catalogId: 999, isCardio: isCardio),
          throwsStateError);
    }
    expect(await repository.getAliases('A'), {'보존할운동': 'strength:7'});
    expect(await db.query('calendar_exercise_aliases'), hasLength(1));
  });

  test('a target existing only in the other catalog is rejected', () async {
    await expectLater(
        repository.remember('A', '걷기', catalogId: 9, isCardio: false),
        throwsStateError);
    await expectLater(
        repository.remember('A', '로우', catalogId: 8, isCardio: true),
        throwsStateError);
    expect(await repository.getAliases('A'), isEmpty);
  });

  test('invalid owners, aliases and IDs leave existing SQL rows unchanged',
      () async {
    await repository.remember('A', '보존', catalogId: 7, isCardio: false);
    final before = await db.query('calendar_exercise_aliases');
    for (final owner in ['', '   ']) {
      await expectLater(repository.getAliases(owner), throwsArgumentError);
      await expectLater(
          repository.remember(owner, '운동', catalogId: 7, isCardio: false),
          throwsArgumentError);
    }
    for (final alias in ['', '   ', '---()!', 'x' * 201]) {
      await expectLater(
          repository.remember('A', alias, catalogId: 7, isCardio: false),
          throwsArgumentError);
    }
    for (final id in [0, -1]) {
      await expectLater(
          repository.remember('A', '운동', catalogId: id, isCardio: false),
          throwsArgumentError);
    }
    expect(await db.query('calendar_exercise_aliases'), before);
  });
}
