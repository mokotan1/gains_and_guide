import 'dart:convert';
import 'dart:io';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/routine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/home/data/workout_log_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/local_workout_energy_repository.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/running/domain/run_record.dart';
import 'package:gains_and_guide/features/running/data/run_store.dart';

const date = '2026-12-16';
const owner = 'test-owner';
const treadmill = RunRecord(
    kind: RunKind.treadmill,
    segments: [
      RunSegment(seconds: 300, speed: 6, incline: 0),
      RunSegment(seconds: 900, speed: 10, incline: 2),
      RunSegment(seconds: 300, speed: 6, incline: 1),
    ],
    rpe: 7,
    id: 'test-1',
    weightKg: 70);

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  test('installed v31 with an open connection retains both histories',
      () async {
    final dir = await Directory.systemTemp.createTemp('gg-v31-');
    addTearDown(() => dir.delete(recursive: true));
    final path = '${dir.path}/example.db';
    final old = await openDatabase(path, version: 31, onCreate: (db, _) async {
      await db.execute(
          'CREATE TABLE cardio_history (id INTEGER PRIMARY KEY,user_id TEXT,cardio_name TEXT,duration_minutes REAL,date TEXT,source TEXT)');
      await db.execute(
          'CREATE TABLE workout_history (id INTEGER PRIMARY KEY,user_id TEXT,date TEXT)');
      await db.insert('cardio_history', {
        'user_id': owner,
        'cardio_name': '걷기',
        'duration_minutes': 12,
        'date': date,
        'source': 'manual'
      });
      await db.insert('workout_history', {'user_id': owner, 'date': date});
    });
    final before = await old.query('cardio_history');
    await old.transaction(RunStore.migrate);
    expect(
        (await WorkoutLogRepository(DatabaseHelper.forTesting(old))
                .getDays(owner))
            .single
            .cardioMinutes,
        12);
    await old.close();
    final migrated = await DatabaseHelper.openForTesting(path);
    final db = await migrated.database;
    addTearDown(db.close);
    final result = (await WorkoutLogRepository(migrated).getDays(owner)).single;
    expect(result.strengthSets, 1);
    expect(result.cardioSessions, 1);
    expect(
        await db.query('cardio_history', columns: before.single.keys.toList()),
        before);
    expect(
        (await migrated.getCardioHistoryForDateRange(date, date, userId: owner))
            .single['run_json'],
        isNull);
  });
  test('segments use seconds and never interpret levels as grade', () {
    expect(treadmill.seconds, 1500);
    expect(treadmill.km, 3.5);
    expect(treadmill.averageSpeed, 8.4);
    expect(treadmill.averageIncline, 1.4);
    expect(treadmill.ascent, 55);
    const level = RunRecord(
        kind: RunKind.treadmill,
        machineKm: 2,
        segments: [RunSegment(seconds: 601, speed: 6, level: 4)]);
    expect(level.averageIncline, isNull);
    expect(level.km, 2);
    expect(level.ascent, isNull);
    const uphill = RunRecord(
        kind: RunKind.treadmill,
        segments: [RunSegment(seconds: 601, speed: 6, incline: 4)]);
    expect(uphill.estimatedKcal(70), greaterThan(level.estimatedKcal(70)!));
    final e = Exercise.initial(
            id: 'tm',
            name: '트레드밀',
            sets: 1,
            reps: 30,
            weight: 0,
            isCardio: true)
        .copyWith(runPlans: [treadmill], runRecords: [level]);
    final restored = Exercise.fromJson(jsonDecode(jsonEncode(e)));
    expect(restored.runRecords.single!.seconds, 601);
    expect(restored.runPlans.single!.segments, hasLength(3));
    expect(RunKind.forName('실외 러닝'), RunKind.outdoor);
    expect(RunKind.forName('런닝머신 걷기'), RunKind.treadmill);
  });
  test('routine plan persists without copying completed results', () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final repo = RoutineRepository(helper);
    final ex = Exercise.initial(
            id: 'tm',
            name: '트레드밀',
            sets: 1,
            reps: 25,
            weight: 0,
            isCardio: true)
        .copyWith(runPlans: [treadmill], runRecords: [treadmill]);
    await repo.saveCustomRoutine(Routine(
        name: '러닝',
        description: '구간',
        createdAt: date,
        exercises: [ex],
        assignedWeekdays: [2]));
    final stored = (await repo.getExercisesByWeekday(2)).single;
    expect(stored.runRecords.single, isNull);
    expect(stored.runPlans.single!.km, 3.5);
    expect(stored.runPlans.single!.segments, hasLength(3));
  });
  test(
      'mixed workout commits a route and a weight set once without leaking GPS into the plan',
      () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    const run = RunRecord(kind: RunKind.outdoor, id: 'mixed', segments: [
      RunSegment(seconds: 125, metres: 300)
    ], points: [
      {'lat': 37.4, 'lng': 127.4, 'seconds': 125, 'metres': 300}
    ]);
    final ex = Exercise.initial(
            id: 'tm',
            name: '실외 러닝',
            sets: 1,
            reps: 3,
            weight: 0,
            isCardio: true)
        .copyWith(runRecords: [run], setStatus: [true]);
    final cached = Exercise.fromJson(
        jsonDecode(jsonEncode(ex.toJson(includePoints: true))));
    expect(cached.runRecords.single!.points, hasLength(1));
    final plan = jsonEncode([cached]);
    expect(plan, isNot(contains('lat')));
    Future<bool> save() => helper.commitWorkoutSession(
        userId: owner,
        sessionId: 'workout-a',
        date: date,
        dayPlanJson: plan,
        weightHistory: [
          {'name': '스쿼트', 'sets': 1, 'reps': 5, 'weight': 80.0, 'date': date}
        ],
        cardioRows: [
          runHistoryRow(cached.runRecords.single!, ex.name, date, owner)
        ],
        progressions: const {},
        completeDeload: false);
    expect(await save(), isTrue);
    expect(await save(), isFalse);
    final history = await WorkoutLogRepository(helper).getDay(owner, date);
    expect(history.strength, hasLength(1));
    expect(
        history.cardio.single['duration_minutes'], closeTo(125 / 60, 0.0001));
    expect(await db.query('run_routes'), hasLength(1));
  });
  test('standalone saves once, never settles weights, and uses segment energy',
      () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final repo = RunStore(db, owner);
    await repo.save(treadmill, date);
    await repo.save(treadmill, date);
    final row =
        (await helper.getCardioHistoryForDateRange(date, date, userId: owner))
            .single;
    expect(row['duration_minutes'], 25);
    expect(row['distance_km'], 3.5);
    expect(await helper.hasCommittedWorkoutOnDate(owner, date), isFalse);
    expect((await repo.previous(RunKind.treadmill))!.segments, hasLength(3));
    expect(await RunStore(db, 'other').previous(RunKind.treadmill), isNull);
    final result =
        await LocalWorkoutEnergyRepository(helper).estimate(owner, date, 70);
    expect(result.hasUntimedCardio, isTrue);
    expect(result.kcal, closeTo(treadmill.estimatedKcal(70)!, 0.001));
  });
  test(
      'GPS is private, splits interpolate and health matches can be undone after resync',
      () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final repo = RunStore(db, owner);
    final start = DateTime(2026, 12, 16, 8);
    final end = start.add(const Duration(minutes: 12));
    final run = RunRecord(
        kind: RunKind.outdoor,
        id: 'test-2',
        startedAt: start,
        endedAt: end,
        segments: const [
          RunSegment(seconds: 720, metres: 2100)
        ],
        points: const [
          {'seconds': 0, 'metres': 0, 'lat': 37.0, 'lng': 127.0},
          {'seconds': 363, 'metres': 1100, 'lat': 37.01, 'lng': 127.0},
          {'seconds': 720, 'metres': 2100, 'lat': 37.02, 'lng': 127.0}
        ]);
    expect(run.splits.first.seconds, 330);
    expect(run.splits.fold(0, (n, r) => n + r.seconds), 720);
    await repo.save(run, date);
    final row = (await db.query('cardio_history')).single;
    expect(row['run_json'], isNot(contains('lat')));
    final id = row['id'] as int;
    expect(await repo.route(id), hasLength(3));
    expect(await RunStore(db, 'other').route(id), isEmpty);
    final health = {
      'user_id': owner,
      'source': 'health',
      'cardio_name': 'HealthSync|달리기',
      'date': date,
      'duration_minutes': 12,
      'started_ms': start.millisecondsSinceEpoch,
      'ended_ms': end.millisecondsSinceEpoch,
      'avg_heart_rate': 148,
      'external_id': 'hc1'
    };
    Future<void> sync() async {
      await db.delete('cardio_history', where: "source='health'");
      await db.insert('cardio_history', health);
      await db.transaction((tx) => RunStore.reconcile(tx, owner, date, date));
    }

    await sync();
    final merged =
        (await helper.getCardioHistoryForDateRange(date, date, userId: owner))
            .single;
    expect(merged['avg_heart_rate'], 148);
    final estimate =
        await LocalWorkoutEnergyRepository(helper).estimate(owner, date, 70);
    expect(estimate.windows, hasLength(1));
    expect(estimate.hasUntimedCardio, isFalse);
    await repo.decide(id, (await repo.matches(id, date)).single, false);
    await sync();
    expect(await helper.getCardioHistoryForDateRange(date, date, userId: owner),
        hasLength(2));
    await repo.decide(id, (await repo.matches(id, date)).single, true);
    expect(await helper.getCardioHistoryForDateRange(date, date, userId: owner),
        hasLength(1));
  });
}
