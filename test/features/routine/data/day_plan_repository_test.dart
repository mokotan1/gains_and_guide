import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

List<Exercise> plan(int minutes) => [
      Exercise.initial(
          id: 'recovery',
          name: '런닝머신',
          sets: 1,
          reps: minutes,
          weight: 0,
          isCardio: true),
      Exercise.initial(id: 'squat', name: '스쿼트', sets: 2, reps: 5, weight: 60)
          .copyWith(setWeights: [60, 62.5], setReps: [5, 4]),
    ];

void main() {
  late DatabaseHelper helper;
  late RoutineRepository repo;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    repo = RoutineRepository(helper);
  });
  tearDown(() async => (await helper.database).close());

  test('사용자/날짜별 upsert는 다른 사용자와 날짜를 보존한다', () async {
    expect(await repo.loadDayPlan('a', '2026-12-03'), isNull);
    await repo.saveDayPlan('a', '2026-12-03', plan(30));
    await repo.saveDayPlan('b', '2026-12-03', plan(40));
    await repo.saveDayPlan('a', '2026-12-02', plan(20));
    await repo.saveDayPlan('a', '2026-12-03', plan(18));
    expect((await repo.loadDayPlan('a', '2026-12-03'))!.first.reps, 18);
    expect((await repo.loadDayPlan('b', '2026-12-03'))!.first.reps, 40);
    expect((await repo.loadDayPlan('a', '2026-12-02'))!.first.reps, 20);
    expect(
        (await (await helper.database).query('workout_day_plans')).length, 3);
    await repo.saveDayPlan('a', '2026-12-04', []);
    expect(await repo.loadDayPlan('a', '2026-12-04'), isEmpty);
  });

  test('잘못된 날짜 저장은 거절하고 기존 계획을 보존한다', () async {
    await repo.saveDayPlan('a', '2026-12-03', plan(18));
    for (final date in ['2026-02-30', '2026-13-01', '2026-1-03', 'bad']) {
      await expectLater(
          repo.saveDayPlan('a', date, plan(30)), throwsArgumentError);
      await expectLater(repo.loadDayPlan('a', date), throwsArgumentError);
    }
    await expectLater(
        repo.saveDayPlan('', '2026-12-03', plan(30)), throwsArgumentError);
    expect((await repo.loadDayPlan('a', '2026-12-03'))!.first.reps, 18);
  });

  test('스냅샷은 원본 세트 변경 및 재시작과 독립적으로 보존된다', () async {
    final dir = await Directory.systemTemp.createTemp('day_plan_snapshot_');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/plans.db';
    final firstHelper = await DatabaseHelper.openForTesting(path);
    final first = RoutineRepository(firstHelper);
    final original = plan(18);
    await first.saveDayPlan('a', '2026-12-03', original);
    original.last.setWeights[0] = 999;
    await (await firstHelper.database).close();
    final restarted = await DatabaseHelper.openForTesting(path);
    addTearDown(() async => (await restarted.database).close());
    final saved =
        (await RoutineRepository(restarted).loadDayPlan('a', '2026-12-03'))!;
    expect(saved.first.reps, 18);
    expect(saved.first.isCardio, true);
    expect(saved.last.setWeights, [60, 62.5]);
    expect(saved.last.setReps, [5, 4]);
  });

  test('쓰기 실패는 이전 처방을 유지하며 재시도해도 중복되지 않는다', () async {
    await repo.saveDayPlan('a', '2026-12-03', plan(30));
    final db = await helper.database;
    await db.execute('''
      CREATE TRIGGER reject_day_plan BEFORE UPDATE ON workout_day_plans
      BEGIN SELECT RAISE(ABORT, 'test failure'); END
    ''');
    await expectLater(repo.saveDayPlan('a', '2026-12-03', plan(18)),
        throwsA(isA<DatabaseException>()));
    expect((await repo.loadDayPlan('a', '2026-12-03'))!.first.reps, 30);
    await db.execute('DROP TRIGGER reject_day_plan');
    await repo.saveDayPlan('a', '2026-12-03', plan(18));
    expect((await repo.loadDayPlan('a', '2026-12-03'))!.first.reps, 18);
    expect((await db.query('workout_day_plans')).length, 1);
  });

  test('v18에서 업그레이드하면 일별계획 테이블이 만들어진다', () async {
    final dir = await Directory.systemTemp.createTemp('day_plan_upgrade_');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/v18.db';
    final old = await openDatabase(path, version: 18);
    await old.close();
    final migrated = await DatabaseHelper.openForTesting(path);
    addTearDown(() async => (await migrated.database).close());
    final repository = RoutineRepository(migrated);
    await repository.saveDayPlan('a', '2026-12-03', plan(18));
    expect((await repository.loadDayPlan('a', '2026-12-03'))!.first.reps, 18);
    expect(await (await migrated.database).getVersion(), 31);
  });
}
