import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Exercise _plan(String id) => Exercise.initial(
        id: 'calendar_import_$id', name: '백 스쿼트', sets: 2, reps: 5, weight: 0)
    .copyWith(setWeights: [0, 35], setReps: [5, 8]);

void main() {
  late Database db;
  late RoutineRepository repository;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    db = await helper.database;
    repository = RoutineRepository(helper);
  });
  tearDown(() => db.close());

  test('imports only selected account/dates without inventing workout records',
      () async {
    await repository.saveDayPlan('B', '2026-12-07', [_plan('B')]);
    await repository.saveDayPlan('A', '2026-12-10', [_plan('untouched')]);
    expect(
        await repository.importDayPlans('A', {
          '2026-12-07': [_plan('one')],
          '2026-12-08': [_plan('two')],
        }, expectedPlans: {
          '2026-12-07': null,
          '2026-12-08': null
        }),
        2);
    expect((await repository.loadDayPlan('B', '2026-12-07'))!.single.id,
        'calendar_import_B');
    expect((await repository.loadDayPlan('A', '2026-12-10'))!.single.id,
        'calendar_import_untouched');
    final imported = (await repository.loadDayPlan('A', '2026-12-07'))!.single;
    expect(imported.setWeights, [0, 35]);
    expect(imported.setReps, [5, 8]);
    expect(imported.setStatus, [false, false]);
    expect(imported.setRpe, [null, null]);
    expect(imported.setActualReps, [null, null]);
    for (final table in [
      'workout_history',
      'cardio_history',
      'progression_history',
      'workout_session_commits'
    ]) {
      expect(await db.query(table), isEmpty, reason: table);
    }
  });

  test('same stable plan is idempotent and does not duplicate a date',
      () async {
    final plans = {
      '2026-12-07': [_plan('stable')]
    };
    await repository
        .importDayPlans('A', plans, expectedPlans: {'2026-12-07': null});
    final before = await repository.getDayPlanJson('A', '2026-12-07');
    expect(
        await repository
            .importDayPlans('A', plans, expectedPlans: {'2026-12-07': before}),
        0);
    expect(await db.query('workout_day_plans'), hasLength(1));
    expect(await repository.getDayPlanJson('A', '2026-12-07'), before);
  });

  test('stale preview on a later date rolls back earlier selected dates',
      () async {
    await repository.saveDayPlan('A', '2026-12-08', [_plan('old')]);
    final preview = await repository.getDayPlanJson('A', '2026-12-08');
    await repository.saveDayPlan('A', '2026-12-08', [_plan('edited')]);
    final edited = await repository.getDayPlanJson('A', '2026-12-08');
    await expectLater(
        repository.importDayPlans('A', {
          '2026-12-07': [_plan('new')],
          '2026-12-08': [_plan('newer')],
        }, expectedPlans: {
          '2026-12-07': null,
          '2026-12-08': preview
        }),
        throwsStateError);
    expect(await repository.getDayPlanJson('A', '2026-12-07'), isNull);
    expect(await repository.getDayPlanJson('A', '2026-12-08'), edited);
  });

  test('preview comparison uses exact raw JSON under the transaction',
      () async {
    final plan = [_plan('raw')];
    await repository.saveDayPlan('A', '2026-12-07', plan);
    final raw = await repository.getDayPlanJson('A', '2026-12-07');
    final reformatted =
        const JsonEncoder.withIndent(' ').convert(jsonDecode(raw!));
    await expectLater(
        repository.importDayPlans('A', {'2026-12-07': plan},
            expectedPlans: {'2026-12-07': reformatted}),
        throwsStateError);
    expect(await repository.getDayPlanJson('A', '2026-12-07'), raw);
  });

  test('SQL failure on second date rolls back the whole import', () async {
    await db.execute(
        '''CREATE TRIGGER reject_second BEFORE INSERT ON workout_day_plans
      WHEN NEW.date = '2026-12-08'
      BEGIN SELECT RAISE(ABORT, 'injected failure'); END''');
    await expectLater(
        repository.importDayPlans('A', {
          '2026-12-07': [_plan('first')],
          '2026-12-08': [_plan('second')]
        }, expectedPlans: {
          '2026-12-07': null,
          '2026-12-08': null
        }),
        throwsA(isA<DatabaseException>()));
    expect(await db.query('workout_day_plans'), isEmpty);
  });

  test('completed marker protects the date even without a saved plan',
      () async {
    await db.insert('workout_session_commits',
        {'user_id': 'A', 'session_id': 'finished', 'date': '2026-12-08'});
    await expectLater(
        repository.importDayPlans('A', {
          '2026-12-07': [_plan('first')],
          '2026-12-08': [_plan('second')]
        }, expectedPlans: {
          '2026-12-07': null,
          '2026-12-08': null
        }),
        throwsStateError);
    expect(await db.query('workout_day_plans'), isEmpty);
    expect(
        await repository.importDayPlans('B', {
          '2026-12-08': [_plan('B')]
        }, expectedPlans: {
          '2026-12-08': null
        }),
        1);
  });

  for (final evidence in ['completed', 'failed', 'actual', 'rpe']) {
    test('$evidence set evidence protects an unfinished plan', () async {
      final recorded = _plan('recorded').copyWith(
        setStatus: [evidence == 'completed', false],
        setFailed: [evidence == 'failed', false],
        setActualReps: [evidence == 'actual' ? 0 : null, null],
        setRpe: [evidence == 'rpe' ? 7 : null, null],
      );
      await repository.saveDayPlan('A', '2026-12-08', [recorded]);
      final raw = await repository.getDayPlanJson('A', '2026-12-08');
      await expectLater(
          repository.importDayPlans('A', {
            '2026-12-07': [_plan('first')],
            '2026-12-08': [_plan('replacement')]
          }, expectedPlans: {
            '2026-12-07': null,
            '2026-12-08': raw
          }),
          throwsStateError);
      expect(await repository.getDayPlanJson('A', '2026-12-07'), isNull);
      expect(await repository.getDayPlanJson('A', '2026-12-08'), raw);
    });
  }

  test('rejects supplied recording data and malformed dates before writing',
      () async {
    for (final plan in [
      _plan('rpe').copyWith(setRpe: [7, null]),
      _plan('actual').copyWith(setActualReps: [0, null]),
      _plan('shape').copyWith(setWeights: [30]),
      _plan('weight').copyWith(setWeights: [double.nan, 30]),
    ]) {
      await expectLater(
          repository.importDayPlans('A', {
            '2026-12-07': [plan]
          }, expectedPlans: {
            '2026-12-07': null
          }),
          throwsArgumentError);
    }
    await expectLater(
        repository.importDayPlans('A', {
          '2026-02-30': [_plan('invalid')]
        }, expectedPlans: {
          '2026-02-30': null
        }),
        throwsArgumentError);
    expect(await db.query('workout_day_plans'), isEmpty);
  });

  test('imported dates are scoped by account and actual exercise IDs',
      () async {
    await repository.saveDayPlan('A', '2026-12-07', [_plan('A')]);
    await repository.saveDayPlan('B', '2026-12-08', [_plan('B')]);
    await repository.saveDayPlan('A', '2026-12-09', [
      _plan('ordinary').copyWith(id: 'ordinary', name: 'calendar_import_fake')
    ]);
    expect(
        await repository.getImportedPlanDates('A', '2026-12-01', '2026-12-31'),
        {'2026-12-07'});
  });
}
