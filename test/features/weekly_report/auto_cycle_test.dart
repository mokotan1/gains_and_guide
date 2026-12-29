import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/calendar_exercise_details.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/weekly_report/data/routine_progress_repository.dart';
import 'package:gains_and_guide/features/weekly_report/domain/routine_progress.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Exercise mainLift(String title, int phase,
    {bool partial = false, bool plus = true, bool warmup = false}) {
  final reps = [if (warmup) 8, ...phaseGoals[phase]];
  return Exercise.initial(
          id: 'calendar_import_main',
          name: '백 스쿼트',
          sets: reps.length,
          reps: reps.first,
          weight: 80,
          calendarDetails: CalendarExerciseDetails(
              sourceKey: title,
              rawText: title,
              section: 'performed',
              isScheduledDeload: phase == 3,
              amrap: [if (warmup) false, false, false, plus && phase != 3]))
      .copyWith(setReps: reps, setStatus: [
    if (warmup) true,
    true,
    !partial,
    true
  ], setActualReps: [
    if (warmup) 8,
    reps[reps.length - 3],
    partial ? null : reps[reps.length - 2],
    6
  ]);
}

void main() {
  late Database db;
  late DatabaseHelper helper;
  late RoutineRepository repo;
  late CycleRepository store;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    db = await helper.database;
    repo = RoutineRepository(helper);
    store = CycleRepository(helper, 'a');
  });
  tearDown(() => db.close());
  Future<int> record(String date, Exercise e) async =>
      repo.importCalendarWorkouts('a', {}, {
        date: [e]
      }, expectedPlans: {
        date: await repo.getDayPlanJson('a', date)
      });
  test('명시한 사이클이 우선이며 기존 W17 테스트는 일반 운동으로 세지 않는다', () {
    expect(CalendarExerciseDetails.trainingWeek('W7\nC2 2주차'), 6);
    expect(CalendarExerciseDetails.trainingWeek('C2 1주차'), 5);
    expect(CalendarExerciseDetails.trainingWeek('W17 실측 1RM'), isNull);
    expect(CalendarExerciseDetails.trainingWeek('W18'), 17);
    expect(CalendarExerciseDetails.trainingWeek('W28'), 27);
  });
  test('메인 세트만 연결하고 계획과 실측, 부분 기록, 보조 운동은 제외한다', () async {
    await record('2026-12-01', mainLift('W5', 0, partial: true));
    await record('2026-12-02', mainLift('W5', 0, plus: false));
    await record('2026-12-03', mainLift('일반 스쿼트', 0));
    await record('2026-12-04', mainLift('W17', 0));
    await record('2026-12-05', mainLift('W6', 0));
    expect(await store.load(), isEmpty);
    await record('2026-12-07', mainLift('W5', 0, warmup: true));
    await record('2026-12-14', mainLift('W6', 1));
    await record('2026-12-21', mainLift('W7', 2));
    await record('2026-12-28', mainLift('디로드 W8', 3));
    await record('2027-01-04', mainLift('W9', 0));
    final links = await store.load()
      ..sort((a, b) => a.source.compareTo(b.source));
    expect(links.map((e) => e.runId).toSet(), hasLength(1));
    expect(links.map((e) => (e.cycle, e.phase, e.first)),
        [(2, 0, 2), (2, 1, 1), (2, 2, 1), (2, 3, 1), (3, 0, 1)]);
    expect(await CycleRepository(helper, 'b').load(), isEmpty);
  });
  test('같은 종목의 새 W1은 새 이력으로 열고 이전 1사이클을 유지한다', () async {
    await record('2026-11-09', mainLift('W1', 0));
    await record('2026-11-16', mainLift('W2', 1));
    await record('2026-12-07', mainLift('W1', 0));
    final links = await store.load();
    expect(links, hasLength(3));
    expect(links.map((l) => l.runId).toSet(), hasLength(2));
  });
  test('수동 연결, 이미 채워진 주차, 연결 해제 후 재가져오기를 보호한다', () async {
    const date = '2026-12-07';
    final ex = mainLift('W5', 0);
    await record(date, ex);
    final item = trainingHistory(
            reviews: [],
            rows: await db.query('workout_history'),
            owner: 'a',
            plans: await store.imported(date))
        .single;
    await store.save(item, CycleLink(item.source, 'custom', 2, 1, 1));
    await record('2026-12-14', mainLift('W6', 1));
    expect((await store.load()).single.source, item.source);
    expect(await db.query('workout_history'), hasLength(6));
    await store.save(item, null);
    expect(await record(date, ex), 0);
    expect(await store.load(), isEmpty);
  });
}
