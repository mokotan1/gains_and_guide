import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/user_identity.dart';
import 'package:gains_and_guide/core/data/cardio_history_repository_impl.dart';
import 'package:gains_and_guide/core/data/progression_repository_impl.dart';
import 'package:gains_and_guide/core/data/workout_history_repository_impl.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/activity_export/application/activity_export_service.dart';
import 'package:gains_and_guide/features/activity_export/domain/activity_export.dart';
import 'package:gains_and_guide/features/home/data/workout_log_repository.dart';
import 'package:gains_and_guide/features/routine/application/workout_service.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/calendar_exercise_details.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/weekly_report/domain/weekly_metrics_calculator.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Identity implements UserIdentity {
  @override
  final String userId;
  _Identity(this.userId);
}

Exercise _plan(String source, {bool performed = false, bool cardio = false}) =>
    Exercise.initial(
      id: 'calendar_import_$source',
      name: cardio ? '러닝' : '스쿼트',
      sets: 2,
      reps: 5,
      weight: 35,
      isCardio: cardio,
      calendarDetails: CalendarExerciseDetails(
        sourceKey: 'calendar/event/$source/1796000000000',
        rawText: '계획 35kg 5~8회 / 실제 40kg 8회',
        rawName: '스쿼트',
        catalogId: 7,
        catalogIsCardio: cardio,
        repMax: [8, 8],
        minWeights: [35, 35],
        maxWeights: [40, 40],
        plannedWeights: [35, 35],
        isScheduledDeload: true,
        targetUnit: cardio ? 'seconds' : 'reps',
        distanceKm: cardio ? 2.5 : null,
      ),
    ).copyWith(
      setWeights: performed ? [40, 35] : [35, 35],
      setStatus: [performed, false],
      setActualReps: [performed ? (cardio ? 120 : 8) : null, null],
    );

void main() {
  late Database db;
  late DatabaseHelper helper;
  late RoutineRepository repository;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    db = await helper.database;
    repository = RoutineRepository(helper);
  });
  tearDown(() => db.close());

  test('plan metadata roundtrips while legacy JSON remains unchanged',
      () async {
    final plan = _plan('range');
    await repository.importCalendarWorkouts('A', {
      '2026-10-01': [plan]
    }, {}, expectedPlans: {
      '2026-10-01': null
    });
    final loaded = (await repository.loadDayPlan('A', '2026-10-01'))!.single;
    expect(loaded.calendarDetails!.toJson(), plan.calendarDetails!.toJson());
    expect(loaded.targetRepsLabel(0), '5–8');
    expect(loaded.setStatus, [false, false]);
    expect(await db.query('workout_history'), isEmpty);
    expect(
        Exercise.initial(id: 'old', name: 'old', sets: 1, reps: 5, weight: 0)
            .toJson()
            .containsKey('calendarDetails'),
        isFalse);
    expect(
        Exercise.fromJson({...loaded.toJson(), 'calendarDetails': 'bad'})
            .calendarDetails,
        isNull);
    final corrupt = Exercise.fromJson({
      ...loaded.toJson(),
      'calendarDetails': {
        'repMax': ['wrong', double.nan, 8],
        'minWeights': [double.infinity],
        'targetUnit': 'invalid',
      }
    });
    expect(corrupt.calendarDetails!.repMax, [null, null, 8]);
    expect(corrupt.calendarDetails!.targetUnit, 'reps');
  });

  test('actual 40kg and 8 reps stay distinct from 35kg and 5 planned',
      () async {
    await db.insert('deload_history', {
      'user_id': 'A',
      'start_date': '2026-12-07',
      'end_date': '',
      'fatigue_score': 90,
      'remaining_sessions': 3,
    });
    final activeBefore = await db.query('deload_history');
    await repository.importCalendarWorkouts('A', {}, {
      '2026-10-01': [_plan('actual', performed: true), _plan('accessory')],
    }, expectedPlans: {
      '2026-10-01': null
    });
    final rows = await db.query('workout_history');
    expect(rows, hasLength(1));
    expect(rows.single, containsPair('weight', 40));
    expect(rows.single, containsPair('reps', 8));
    expect(rows.single, containsPair('is_deload', 1));
    expect(rows.single, containsPair('user_id', 'A'));
    final saved = (await repository.loadDayPlan('A', '2026-10-01'))!.first;
    expect(saved.setReps, [5, 5]);
    expect(saved.setActualReps, [8, null]);
    expect(saved.calendarDetails!.plannedWeights, [35, 35]);
    expect(await db.query('progression_history'), isEmpty);
    expect(await db.query('routine'), isEmpty);
    expect(await db.query('deload_history'), activeBefore);
  });

  test(
      'identical completed source is idempotent; changed records stay protected',
      () async {
    final completed = {
      '2026-10-01': [_plan('stable', performed: true)]
    };
    await repository.importCalendarWorkouts('A', {}, completed,
        expectedPlans: {'2026-10-01': null});
    final raw = await repository.getDayPlanJson('A', '2026-10-01');
    expect(
        await repository.importCalendarWorkouts('A', {}, completed,
            expectedPlans: {'2026-10-01': raw}),
        0);
    await expectLater(
        repository.importCalendarWorkouts('A', {}, {
          '2026-10-01': [
            completed.values.single.single.copyWith(setWeights: [45, 35])
          ],
        }, expectedPlans: {
          '2026-10-01': raw
        }),
        throwsStateError);
    expect(await db.query('workout_history'), hasLength(1));
    expect(await db.query('workout_session_commits'), hasLength(1));
    expect(await repository.getDayPlanJson('A', '2026-10-01'), raw);
  });

  test('same source and date in another account remains separate', () async {
    final completed = {
      '2026-10-01': [_plan('shared', performed: true)]
    };
    for (final account in ['A', 'B']) {
      expect(
          await repository.importCalendarWorkouts(account, {}, completed,
              expectedPlans: {'2026-10-01': null}),
          1);
    }
    final rows = await db.query('workout_history');
    expect(rows.map((row) => row['user_id']).toSet(), {'A', 'B'});
    final commits = await db.query('workout_session_commits');
    expect(commits.map((row) => row['session_id']).toSet(), hasLength(2));
  });

  test('service refuses another account before accessing persistence',
      () async {
    final service = WorkoutService(
        repository,
        WorkoutHistoryRepositoryImpl(helper),
        CardioHistoryRepositoryImpl(helper, userIdentity: _Identity('A')),
        ProgressionRepositoryImpl(helper),
        userIdentity: _Identity('A'));
    expect(
        () => service.importCalendarWorkouts('B', {}, {
              '2026-10-01': [_plan('foreign', performed: true)],
            }, expectedPlans: {
              '2026-10-01': null
            }),
        throwsStateError);
    expect(await db.query('workout_day_plans'), isEmpty);
  });

  test('cardio preserves seconds, distance and stable calendar provenance',
      () async {
    final completed = {
      '2026-10-01': [_plan('run', performed: true, cardio: true)]
    };
    await repository.importCalendarWorkouts('A', {}, completed,
        expectedPlans: {'2026-10-01': null});
    final row = (await db.query('cardio_history')).single;
    expect(row['duration_minutes'], 2);
    expect(row['distance_km'], 2.5);
    expect(row['source'], 'calendar');
    expect(row['external_id'], contains('calendar/event/run/'));
    expect(await db.query('workout_history'), isEmpty);
    final raw = await repository.getDayPlanJson('A', '2026-10-01');
    expect(
        await repository.importCalendarWorkouts('A', {}, completed,
            expectedPlans: {'2026-10-01': raw}),
        0);
    expect(await db.query('cardio_history'), hasLength(1));
  });

  test('failure with explicit zero actual reps is a performed set', () async {
    final failure = _plan('failed')
        .copyWith(setFailed: [true, false], setActualReps: [0, null]);
    await repository.importCalendarWorkouts('A', {}, {
      '2026-10-01': [failure]
    }, expectedPlans: {
      '2026-10-01': null
    });
    final row = (await db.query('workout_history')).single;
    expect(row['reps'], 0);
    expect(row['is_failed'], 1);
    expect(row['rpe'], isNull);
  });

  test(
      'history readers count rows, preserve ordinal order and do not multiply sets',
      () async {
    final completed = _plan('ordinals', performed: true).copyWith(
      sets: 3,
      setWeights: [35, 40, 45],
      setReps: [5, 6, 7],
      setActualReps: [5, 6, 7],
      setStatus: [true, true, true],
      setFailed: [false, false, false],
      setRpe: [null, null, null],
    );
    await repository.importCalendarWorkouts('A', {}, {
      '2026-10-01': [completed],
    }, expectedPlans: {
      '2026-10-01': null
    });
    final rows = await db.query('workout_history', orderBy: 'id');
    expect(rows.map((r) => r['sets']), [1, 2, 3]);
    final day = (await WorkoutLogRepository(helper).getDays('A')).single;
    expect(day.strengthSets, 3);
    final metrics = WeeklyMetricsCalculator.calculate(
      currentWeekRows: rows,
      currentCardioRows: [],
      chronicWeeklyVolumes: [],
      chronicWeeklyCardioLoads: [],
      prevWeekRows: [],
      muscleMap: {},
      weekStart: DateTime(2026, 9, 28),
      weekEnd: DateTime(2026, 10, 4),
    );
    expect(metrics.totalVolume, 35 * 5 + 40 * 6 + 45 * 7);
    final exported =
        await ActivityExportService(helper, userIdentity: _Identity('A'))
            .generate(ActivityExportOptions(
                start: DateTime(2026, 10, 1),
                end: DateTime(2026, 10, 1),
                includeNutrition: false));
    expect(exported.strengthSetCount, 3);
    expect(exported.details, contains('세트 순번 3'));
  });

  test('completed date needs explicit performed flags and actuals', () async {
    for (final invalid in [
      _plan('title-only'),
      _plan('no-actual').copyWith(setStatus: [true, false]),
      _plan('no-status').copyWith(setActualReps: [8, null]),
    ]) {
      await expectLater(
          repository.importCalendarWorkouts('A', {}, {
            '2026-10-01': [invalid],
          }, expectedPlans: {
            '2026-10-01': null
          }),
          throwsArgumentError);
    }
    expect(await db.query('workout_history'), isEmpty);
    expect(await db.query('workout_session_commits'), isEmpty);
  });

  test('retains existing manual row exactly and rejects changes through import',
      () async {
    final manual = _plan('manual').copyWith(id: 'manual_user_exercise');
    await repository.saveDayPlan('A', '2026-10-01', [manual]);
    final raw = await repository.getDayPlanJson('A', '2026-10-01');
    expect(
        await repository.importCalendarWorkouts('A', {
          '2026-10-01': [manual, _plan('new')],
        }, {}, expectedPlans: {
          '2026-10-01': raw
        }),
        1);
    final updated = await repository.getDayPlanJson('A', '2026-10-01');
    await expectLater(
        repository.importCalendarWorkouts('A', {
          '2026-10-01': [manual.copyWith(name: 'modified'), _plan('new')],
        }, {}, expectedPlans: {
          '2026-10-01': updated
        }),
        throwsStateError);
    await expectLater(
        repository.importCalendarWorkouts('A', {
          '2026-10-01': [_plan('new')],
        }, {}, expectedPlans: {
          '2026-10-01': updated
        }),
        throwsStateError);
  });

  test('later stale preview rolls back both historical rows and plans',
      () async {
    await repository.saveDayPlan('A', '2026-10-02', [_plan('edited')]);
    await expectLater(
        repository.importCalendarWorkouts('A', {
          '2026-10-03': [_plan('future')],
        }, {
          '2026-10-01': [_plan('history', performed: true)],
          '2026-10-02': [_plan('stale', performed: true)],
        }, expectedPlans: {
          '2026-10-03': null,
          '2026-10-02': null,
          '2026-10-01': null
        }),
        throwsStateError);
    expect(await repository.loadDayPlan('A', '2026-10-03'), isNull);
    expect(await repository.loadDayPlan('A', '2026-10-01'), isNull);
    expect(await db.query('workout_history'), isEmpty);
    expect(await db.query('workout_session_commits'), isEmpty);
  });

  test('concurrent previews allow one winner and preserve its whole snapshot',
      () async {
    Future<Object> attempt(String source) async {
      try {
        return await repository.importCalendarWorkouts('A', {
          '2026-10-01': [_plan(source)],
        }, {}, expectedPlans: {
          '2026-10-01': null
        });
      } catch (error) {
        return error;
      }
    }

    final results = await Future.wait([attempt('one'), attempt('two')]);
    expect(results.whereType<int>().toList(), [1]);
    expect(results.whereType<StateError>(), hasLength(1));
    expect(await db.query('workout_day_plans'), hasLength(1));
    final saved = (await repository.loadDayPlan('A', '2026-10-01'))!.single;
    expect(saved.id, anyOf('calendar_import_one', 'calendar_import_two'));
    expect(saved.calendarDetails!.plannedWeights, [35, 35]);
  });

  test('SQL failure after history write rolls back the whole selected batch',
      () async {
    await db
        .execute('''CREATE TRIGGER reject_late BEFORE INSERT ON workout_history
      WHEN NEW.date = '2026-10-02'
      BEGIN SELECT RAISE(ABORT, 'injected failure'); END''');
    await expectLater(
        repository.importCalendarWorkouts('A', {
          '2026-10-03': [_plan('future')],
        }, {
          '2026-10-01': [_plan('first', performed: true)],
          '2026-10-02': [_plan('second', performed: true)],
        }, expectedPlans: {
          '2026-10-03': null,
          '2026-10-01': null,
          '2026-10-02': null
        }),
        throwsA(isA<DatabaseException>()));
    for (final table in [
      'workout_day_plans',
      'workout_history',
      'workout_session_commits'
    ]) {
      expect(await db.query(table), isEmpty, reason: table);
    }
  });

  test('recorded legacy history blocks replacement without a commit marker',
      () async {
    await db
        .insert('workout_history', {'name': 'legacy', 'date': '2026-10-01'});
    await expectLater(
        repository.importCalendarWorkouts('A', {
          '2026-10-01': [_plan('new')],
        }, {}, expectedPlans: {
          '2026-10-01': null
        }),
        throwsStateError);
    expect(await db.query('workout_history'), hasLength(1));
    expect(await db.query('workout_day_plans'), isEmpty);
  });

  test('freezes set values before the database await', () async {
    final weights = [35.0, 35.0];
    final ex = _plan('frozen').copyWith(setWeights: weights);
    final pending = repository.importCalendarWorkouts('A', {
      '2026-10-01': [ex]
    }, {}, expectedPlans: {
      '2026-10-01': null
    });
    weights[0] = 99;
    await pending;
    expect((await repository.loadDayPlan('A', '2026-10-01'))!.single.setWeights,
        [35, 35]);
  });

  test('v22 to v23 adds aliases and ownership without changing food or history',
      () async {
    final dir = await Directory.systemTemp.createTemp('calendar_schema23_');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/upgrade.db';
    var old = await openDatabase(path, version: 22, onCreate: (db, _) async {
      await db.execute('''CREATE TABLE food_entries (
        id TEXT PRIMARY KEY, food_serving_json TEXT)''');
      await db.execute('''CREATE TABLE workout_history (
        id INTEGER PRIMARY KEY, name TEXT, date TEXT, weight REAL)''');
      await db.insert(
          'food_entries', {'id': 'meal', 'food_serving_json': '{"grams":123}'});
      await db.insert('workout_history', {
        'id': 1,
        'name': 'old squat',
        'date': '2026-09-01',
        'weight': 35,
      });
    });
    await old.close();
    final upgraded = await DatabaseHelper.openForTesting(path);
    final migrated = await upgraded.database;
    addTearDown(migrated.close);
    expect(await migrated.getVersion(), 30);
    expect((await migrated.query('food_entries')).single['food_serving_json'],
        '{"grams":123}');
    final oldWorkout = (await migrated.query('workout_history')).single;
    expect(oldWorkout['weight'], 35);
    expect(oldWorkout['user_id'], isNull);
    await migrated.insert('calendar_exercise_aliases', {
      'user_id': 'A',
      'alias': 'squat',
      'catalog_id': 7,
      'is_cardio': 0,
    });
    await migrated.insert('calendar_exercise_aliases', {
      'user_id': 'B',
      'alias': 'squat',
      'catalog_id': 8,
      'is_cardio': 0,
    });
    expect(await migrated.query('calendar_exercise_aliases'), hasLength(2));
    expect(
        await migrated
            .rawQuery('PRAGMA foreign_key_list(calendar_exercise_aliases)'),
        isEmpty);
  });
}
