import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/routine.dart';
import 'package:gains_and_guide/features/routine/domain/program_recommendations.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';

void main() {
  late Database db;
  late RoutineRepository repository;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('PRAGMA foreign_keys = ON');
        await db.execute('''
          CREATE TABLE routine (
            _id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            description TEXT NOT NULL DEFAULT '',
            created_at TEXT NOT NULL,
            custom_weekdays TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE routine_exercises (
            _id INTEGER PRIMARY KEY AUTOINCREMENT,
            routine_id INTEGER NOT NULL,
            exercise_id TEXT NOT NULL,
            name TEXT NOT NULL,
            sets INTEGER NOT NULL DEFAULT 3,
            reps INTEGER NOT NULL DEFAULT 10,
            weight REAL NOT NULL DEFAULT 0,
            sort_order INTEGER NOT NULL DEFAULT 0,
            is_bodyweight INTEGER NOT NULL DEFAULT 0,
            is_cardio INTEGER NOT NULL DEFAULT 0,
            FOREIGN KEY (routine_id) REFERENCES routine(_id) ON DELETE CASCADE
          )
        ''');
        await db.execute('''
          CREATE TABLE weekly_schedule (
            _id INTEGER PRIMARY KEY AUTOINCREMENT,
            routine_id INTEGER NOT NULL,
            weekday INTEGER NOT NULL,
            FOREIGN KEY (routine_id) REFERENCES routine(_id) ON DELETE CASCADE
          )
        ''');
      },
    );

    repository = RoutineRepository(DatabaseHelper.forTesting(db));
  });

  tearDown(() async {
    await db.close();
  });

  Routine makeRoutine({
    String name = 'Test Routine',
    List<Exercise>? exercises,
    List<int>? weekdays,
  }) {
    return Routine(
      name: name,
      description: 'Test description',
      createdAt: '2026-03-20',
      exercises: exercises ??
          [
            Exercise.initial(
                id: 'ex1', name: '백 스쿼트', sets: 5, reps: 5, weight: 100),
            Exercise.initial(
                id: 'ex2', name: '벤치 프레스', sets: 5, reps: 5, weight: 80),
          ],
      assignedWeekdays: weekdays ?? [1, 3, 5],
    );
  }

  test('Hevy 기반 8개 주간 프로그램은 운동일, 종목, 맨몸 여부와 목표를 SQLite에 보존한다', () async {
    final plans =
        additionalWeeklyPrograms().where((p) => p.id.startsWith('hevy_'));
    expect(plans.map((p) => p.id).toSet(), hasLength(8));
    final slots = <String>{};
    final templates = <String>{};
    for (final plan in plans) {
      final metadata = programRequirements(plan)!;
      final days = plan.weeklyExercises;
      expect(days.keys, everyElement(inInclusiveRange(1, 7)));
      expect(days.length, inInclusiveRange(3, 5));
      await repository.replaceWeeklyProgram([
        for (final day in days.entries)
          makeRoutine(
              name: plan.title, exercises: day.value, weekdays: [day.key]),
      ]);
      final saved = await repository.getWeeklyProgram();
      expect(saved.keys, unorderedEquals(days.keys));
      for (final day in days.entries) {
        expect(day.value, isNotEmpty);
        expect(saved[day.key], hasLength(day.value.length));
        for (final (index, move) in day.value.indexed) {
          expect(move.isBodyweight, metadata.focus == ProgramFocus.bodyweight);
          expect(move.isCardio, isFalse);
          expect(move.sets, greaterThan(0));
          expect(move.reps, greaterThan(0));
          expect(move.weight, 0);
          expect(slots.add(move.id), isTrue);
          templates.add(move.id.split('_').last);
          final copy = saved[day.key]![index];
          expect((copy.id, copy.name, copy.sets, copy.reps, copy.isBodyweight),
              (move.id, move.name, move.sets, move.reps, move.isBodyweight));
        }
      }
    }
    expect(templates, hasLength(39));
  });

  test('custom names, exercises and chosen days survive program replacement',
      () async {
    final original = await repository
        .saveCustomRoutine(makeRoutine(name: '나의 상체', weekdays: [1, 5]));
    expect((await repository.getWeeklyProgram()).keys, [1, 5]);

    await repository.replaceWeeklyProgram([
      makeRoutine(name: '자동 프로그램', weekdays: [
        1
      ], exercises: [
        Exercise.initial(id: 'p', name: '프레스', sets: 3, reps: 8, weight: 25)
      ]),
    ]);
    final saved = (await repository.getAllRoutinesWithDetails())
        .singleWhere((routine) => routine.id == original.id);
    expect(saved.name, '나의 상체');
    expect(saved.customWeekdays, [1, 5]);
    expect(saved.assignedWeekdays, isEmpty);
    expect(
        saved.exercises.map((exercise) => exercise.name), ['백 스쿼트', '벤치 프레스']);
    expect((await repository.getExercisesByWeekday(1)).single.name, '프레스');

    await repository.saveCustomRoutine(
        saved.copyWith(name: '나의 상체 수정', assignedWeekdays: [1, 4]));
    final current = await repository.getWeeklyProgram();
    expect(current.keys, [1, 4]);
    expect(current[1]!.first.name, '백 스쿼트');
    expect((await repository.getExercisesByWeekday(1)).first.name, '백 스쿼트');
    final edited = (await repository.getAllRoutinesWithDetails())
        .singleWhere((routine) => routine.id == original.id);
    expect(edited.name, '나의 상체 수정');
    expect(edited.customWeekdays, [1, 4]);
  });

  test(
      'v27 upgrade keeps user routines when old generated presets are replaced',
      () async {
    final folder = await Directory.systemTemp.createTemp('routine_upgrade_');
    addTearDown(() => folder.delete(recursive: true));
    final path = '${folder.path}/routine.db';
    final old = await DatabaseHelper.openForTesting(path);
    final oldDb = await old.database;
    final oldRepo = RoutineRepository(old);
    await oldRepo.replaceWeeklyProgram([
      makeRoutine(name: 'Routine 1 (월)', weekdays: [1])
          .copyWith(description: '2개 운동'),
    ]);
    final custom = await oldRepo
        .saveCustomRoutine(makeRoutine(name: '원래 하던 운동', weekdays: [6, 2]));
    await oldDb.execute('ALTER TABLE routine DROP COLUMN custom_weekdays');
    await oldDb.setVersion(27);
    await oldDb.close();

    final migrated = await DatabaseHelper.openForTesting(path);
    final migratedDb = await migrated.database;
    addTearDown(migratedDb.close);
    final upgraded = RoutineRepository(migrated);
    expect(await migratedDb.getVersion(), 31);
    final routines = await upgraded.getAllRoutinesWithDetails();
    expect(
        routines.singleWhere((r) => r.id == custom.id).customWeekdays, [2, 6]);
    expect(
        routines.singleWhere((r) => r.id != custom.id).customWeekdays, isNull);
    await upgraded.replaceWeeklyProgram([]);
    final remaining = (await upgraded.getAllRoutinesWithDetails()).single;
    expect(remaining.name, '원래 하던 운동');
    expect(remaining.exercises.map((e) => e.name), ['백 스쿼트', '벤치 프레스']);
  });

  group('Routine entity', () {
    test('weekdayLabel returns correct Korean labels', () {
      expect(Routine.weekdayLabel(1), '월');
      expect(Routine.weekdayLabel(7), '일');
      expect(Routine.weekdayLabel(0), '');
      expect(Routine.weekdayLabel(8), '');
    });

    test('weekdaySummary joins weekday labels', () {
      final routine = makeRoutine(weekdays: [1, 3, 5]);
      expect(routine.weekdaySummary, '월, 수, 금');
    });

    test('copyWith preserves and overrides fields', () {
      final original = makeRoutine();
      final copied =
          original.copyWith(name: 'New Name', assignedWeekdays: [2, 4]);
      expect(copied.name, 'New Name');
      expect(copied.assignedWeekdays, [2, 4]);
      expect(copied.description, original.description);
    });
  });

  group('Exercise entity', () {
    test('toDbRow produces correct map', () {
      final exercise = Exercise.initial(
        id: 'test1',
        name: '스쿼트',
        sets: 5,
        reps: 5,
        weight: 100,
      );
      final row = exercise.toDbRow(1, 0);

      expect(row['routine_id'], 1);
      expect(row['exercise_id'], 'test1');
      expect(row['name'], '스쿼트');
      expect(row['sets'], 5);
      expect(row['weight'], 100.0);
      expect(row['is_cardio'], 0);
    });

    test('fromDbRow restores exercise correctly', () {
      final row = {
        'exercise_id': 'ex1',
        'name': '런닝머신',
        'sets': 1,
        'reps': 30,
        'weight': 0.0,
        'is_bodyweight': 0,
        'is_cardio': 1,
      };
      final exercise = Exercise.fromDbRow(row);

      expect(exercise.id, 'ex1');
      expect(exercise.name, '런닝머신');
      expect(exercise.isCardio, true);
      expect(exercise.setStatus.length, 1);
    });

    test('fromDbRow handles null values defensively', () {
      final row = <String, dynamic>{
        'exercise_id': null,
        'name': null,
        'sets': null,
        'reps': null,
        'weight': null,
        'is_bodyweight': null,
        'is_cardio': null,
      };
      final exercise = Exercise.fromDbRow(row);

      expect(exercise.id, '');
      expect(exercise.name, '');
      expect(exercise.sets, 3);
      expect(exercise.reps, 10);
      expect(exercise.weight, 0.0);
    });

    test('fromJson rejects empty id or name', () {
      expect(
        () => Exercise.fromJson({'id': '', 'name': 'test'}),
        throwsA(isA<ExerciseParseException>()),
      );
      expect(
        () => Exercise.fromJson({'id': 'test', 'name': ''}),
        throwsA(isA<ExerciseParseException>()),
      );
    });
  });

  group('Routine fromMap / toMap', () {
    test('round-trip preserves data', () {
      final map = {
        '_id': 42,
        'name': 'My Routine',
        'description': 'Desc',
        'created_at': '2026-01-01',
      };
      final routine = Routine.fromMap(map);
      expect(routine.id, 42);
      expect(routine.name, 'My Routine');

      final output = routine.toMap();
      expect(output['_id'], 42);
      expect(output['name'], 'My Routine');
    });

    test('fromMap handles null values', () {
      final map = <String, dynamic>{
        '_id': null,
        'name': null,
        'description': null,
        'created_at': null,
      };
      final routine = Routine.fromMap(map);
      expect(routine.id, null);
      expect(routine.name, '');
    });
  });
}
