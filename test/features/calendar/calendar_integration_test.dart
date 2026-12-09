import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/calendar/application/calendar_providers.dart';
import 'package:gains_and_guide/features/home/data/workout_log_repository.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import '../../mocks/fake_deload_service.dart';
import '../../mocks/fake_workout_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DatabaseHelper helper;
  late ProviderContainer container;
  late RoutineRepository routines;
  const identity = TokenUserIdentity('calendar-user');
  setUp(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
    helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    routines = RoutineRepository(helper);
    container = ProviderContainer(overrides: [
      userIdentityProvider.overrideWithValue(identity),
      routineRepositoryProvider.overrideWithValue(routines),
      workoutLogRepositoryProvider
          .overrideWithValue(WorkoutLogRepository(helper)),
      nutritionRepositoryProvider
          .overrideWithValue(NutritionRepository(helper)),
      workoutProvider.overrideWith((ref) =>
          WorkoutNotifier(FakeWorkoutService(), FakeDeloadService(), identity)),
    ]);
    await container.read(workoutProvider.notifier).ready;
  });
  tearDown(() async {
    container.dispose();
    await (await helper.database).close();
  });

  test('완료 후에도 날짜에 저장한 디로드 계획과 유산소 기록을 함께 불러온다', () async {
    final date = nutritionDateKey(DateTime.now());
    await routines.saveDayPlan(identity.userId, date, [
      Exercise.initial(
        id: 'walk',
        name: '걷기',
        sets: 1,
        reps: 18,
        weight: 0,
        isCardio: true,
      ).copyWith(setStatus: [true])
    ]);
    await helper.saveCardioHistory([
      {
        'user_id': identity.userId,
        'cardio_name': '걷기',
        'duration_minutes': 18,
        'date': date
      }
    ]);
    final day = await container.read(calendarDayProvider(date).future);
    expect(day.fromSnapshot, true);
    expect(day.planned.single.reps, 18);
    expect(day.cardioMinutes(day.planned.single), 18);
  });

  test('식단 저장 직후 날짜 마커와 공유 칼로리 조회가 함께 갱신된다', () async {
    const date = '2026-12-03';
    final range = ('2026-12-01', '2026-12-31');
    final subscription =
        container.listen(calendarMarksProvider(range), (_, __) {});
    addTearDown(subscription.close);
    expect((await container.read(calendarMarksProvider(range).future)).meals,
        isEmpty);
    await container.read(nutritionRepositoryProvider).saveEntry(
        identity.userId,
        const FoodEntry(
            id: 'meal',
            date: date,
            meal: 'lunch',
            quantity: 150,
            food: FoodReference(
                id: 'label',
                name: '직접 입력 제품',
                unit: 'g',
                source: '제품 영양표시',
                basisQuantity: 100,
                basisCalories: 130)));
    container.read(nutritionRevisionProvider.notifier).state++;
    expect((await container.read(calendarMarksProvider(range).future)).meals,
        {date});
    expect(
        (await container.read(foodEntriesProvider(date).future))
            .single
            .calories,
        195);
  });

  test('성공 여부가 없는 과거 기록과 실패 세트는 완료로 추정하지 않는다', () {
    final ex = Exercise.initial(
        id: 'squat', name: '백 스쿼트', sets: 3, reps: 5, weight: 20);
    final day = CalendarDay(planned: [
      ex
    ], recorded: (
      strength: [
        {'name': '백 스쿼트', 'is_failed': null},
        {'name': '백 스쿼트', 'is_failed': 1},
        {'name': '백 스쿼트', 'is_failed': 0},
      ],
      cardio: []
    ));
    expect(day.successfulSets(ex), 1);
  });

  test('출처가 모호한 과거 동일명 기록은 계획 행에 임의로 배정하지 않는다', () {
    final first = Exercise.initial(
        id: 'first', name: '백 스쿼트', sets: 2, reps: 5, weight: 20);
    final second = first.copyWith(id: 'second');
    final day = CalendarDay(planned: [
      first,
      second
    ], recorded: (
      strength: [
        {'name': '백 스쿼트', 'is_failed': 0},
        {'name': '백 스쿼트', 'is_failed': 0},
      ],
      cardio: []
    ));
    expect(day.successfulSets(first), 0);
    expect(day.canIdentifyResult(first), isFalse);
    expect(day.successfulSets(second), 0);
  });
  test('스냅샷으로 동일명 두 번째 근력·유산소 항목만 완료했다고 구분한다', () {
    final first =
        Exercise.initial(id: 'row1', name: '로우', sets: 1, reps: 10, weight: 20);
    final second = first.copyWith(id: 'row2', setStatus: [true]);
    final walk1 = Exercise.initial(
        id: 'walk1', name: '걷기', sets: 2, reps: 10, weight: 0, isCardio: true);
    final walk2 =
        walk1.copyWith(id: 'walk2', setReps: [3, 4], setStatus: [true, true]);
    final day = CalendarDay(planned: [
      first,
      second,
      walk1,
      walk2
    ], recorded: (
      strength: [
        {'name': '로우', 'is_failed': 0}
      ],
      cardio: [
        {'cardio_name': '걷기', 'duration_minutes': 7}
      ]
    ), fromSnapshot: true);
    expect(day.successfulSets(first), 0);
    expect(day.successfulSets(second), 1);
    expect(day.cardioMinutes(walk1), 0);
    expect(day.cardioMinutes(walk2), 7);
    expect(day.plannedMinutes(walk2), 7);
    expect(day.cardioCompleted(walk1), isFalse);
    expect(day.cardioCompleted(walk2), isTrue);
  });
  test('계획 20분과 실제 7분을 구분하고 완료로 과장하지 않는다', () {
    final walk = Exercise.initial(
            id: 'walk',
            name: '걷기',
            sets: 1,
            reps: 20,
            weight: 0,
            isCardio: true)
        .copyWith(setStatus: [true], setActualReps: [7]);
    final day = CalendarDay(
        planned: [walk],
        recorded: (strength: [], cardio: []),
        fromSnapshot: true);
    expect(day.plannedMinutes(walk), 20);
    expect(day.cardioMinutes(walk), 7);
    expect(day.cardioCompleted(walk), isFalse);
  });
  test('미래 날짜에 가져온 캘린더 계획과 중량 0을 요일 기본 루틴보다 우선 표시한다', () async {
    final future = DateTime.now().add(const Duration(days: 7));
    final date = nutritionDateKey(future);
    final imported = Exercise.initial(
        id: 'calendar_import_future',
        name: '스쿼트',
        sets: 3,
        reps: 10,
        weight: 0);
    await routines.saveDayPlan(identity.userId, date, [imported]);
    final day = await container.read(calendarDayProvider(date).future);
    expect(day.fromSnapshot, isTrue);
    expect(day.planned.single.id, imported.id);
    expect(day.planned.single.setWeights, [0, 0, 0]);
    expect(day.successfulSets(day.planned.single), 0);
    final marks = await container
        .read(calendarImportedDatesProvider((date, date)).future);
    expect(marks, {date});
    expect(day.recorded.strength, isEmpty);
  });
}
