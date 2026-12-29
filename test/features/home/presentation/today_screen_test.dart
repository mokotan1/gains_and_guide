import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/home/presentation/today_screen.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/weekly_report/application/workout_progress_providers.dart';
import '../../../mocks/fake_deload_service.dart';
import '../../../mocks/fake_workout_service.dart';

void main() {
  final today = DateTime(2026, 12, 15);
  const date = '2026-12-15';
  final first =
      Exercise.initial(id: 's', name: '스쿼트', sets: 2, reps: 5, weight: 60);
  final second =
      Exercise.initial(id: 'p', name: '벤치 프레스', sets: 2, reps: 5, weight: 40);
  late String destination;

  Future<WorkoutNotifier> launch(WidgetTester tester, List<Exercise>? exercises,
      {String sessionDate = date,
      bool rest = false,
      bool committed = false,
      double scale = 1}) async {
    destination = '';
    final service = FakeWorkoutService()
      ..currentSession = exercises
      ..legacy = false
      ..sessionDate = sessionDate;
    if (committed) service.committedDates.add('a/$date');
    final session = WorkoutNotifier(
        service, FakeDeloadService(), const TokenUserIdentity('a'),
        now: () => today);
    await session.ready;
    await tester.binding.setSurfaceSize(const Size(320, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
        overrides: [
          workoutProvider.overrideWith((_) => session),
          cardioRestProvider.overrideWith((_, __) async => rest),
          weeklyWorkoutDaysProvider(date).overrideWith(
              (_) async => (weekdays: {DateTime.monday}, previous: 3)),
          diaryClockProvider.overrideWithValue(() => today),
          dayHealthProvider(date).overrideWith((_) => (
                DiaryEnergyWindow.forDate(today, now: today),
                const DiaryHealthDay(steps: 0, stepsPermission: true),
              )),
        ],
        child: Consumer(builder: (context, ref, _) {
          ref.watch(workoutCardioRestSyncProvider);
          return MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!),
            home: TodayScreen(
              onWorkout: () => destination = 'workout',
              onPrograms: () => destination = 'programs',
              onReport: () => destination = 'report',
              onSteps: (d) => destination = nutritionDateKey(d),
              onCalendar: () => destination = 'calendar',
              onProfile: () => destination = 'profile',
            ),
          );
        })));
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('주간 운동 일수는 완료한 요일과 지난주 일수를 보여주고 캘린더를 연다', (tester) async {
    await launch(tester, [first], scale: 1.5);
    expect(find.bySemanticsLabel('Gains & Guide'), findsOneWidget);
    final title = find.text('주간 운동 일수');
    await tester.ensureVisible(title);
    expect(find.text('1일'), findsOneWidget);
    expect(find.text('지난주 3일'), findsOneWidget);
    expect(find.byIcon(Icons.check_rounded), findsOneWidget);
    for (final label in '월화수목금토일'.split('')) {
      expect(find.text(label), findsOneWidget);
    }
    await tester.tap(title);
    expect(destination, 'calendar');
    expect(tester.takeException(), isNull);
  });

  testWidgets('유산소만 예정된 날은 휴식 이유와 리포트 바로가기를 표시한다', (tester) async {
    await launch(
        tester,
        [
          Exercise.initial(
              id: 'walk',
              name: '걷기',
              sets: 1,
              reps: 30,
              weight: 0,
              isCardio: true)
        ],
        rest: true,
        scale: 1.5);
    expect(find.text('유산소 휴식'), findsOneWidget);
    expect(find.text('운동 시작'), findsNothing);
    expect(find.text('걷기'), findsNothing);
    await tester.ensureVisible(find.text('리포트 보기'));
    await tester.tap(find.text('리포트 보기'));
    expect(destination, 'report');
    expect(tester.takeException(), isNull);
  });

  testWidgets('기록한 종목을 건너뛰고 첫 미기록 종목과 전체 진행률을 표시한다', (tester) async {
    final session = await launch(tester, [
      first.copyWith(setStatus: [true, true]),
      second
    ]);
    expect(find.text('벤치 프레스'), findsOneWidget);
    expect(find.text('목표 40kg × 5회'), findsOneWidget);
    expect(
        tester
            .widget<LinearProgressIndicator>(
                find.byType(LinearProgressIndicator))
            .value,
        .5);
    expect(session.canRecordSets, isFalse);
    await tester.tap(find.text('운동 시작'));
    await tester.pumpAndSettle();
    expect(destination, 'workout');
    expect(session.canRecordSets, isTrue);
    await tester.tap(find.text('이어서 운동'));
    await tester.pumpAndSettle();
    expect(session.canRecordSets, isTrue);
    await session.toggleWorkoutTimer();
    await tester.pumpAndSettle();
    expect(session.canRecordSets, isFalse);
    await tester.tap(find.text('운동 계속'));
    await tester.pumpAndSettle();
    expect(session.canRecordSets, isTrue);
  });

  testWidgets('전날 기록이 남으면 날짜를 보여주고 이전 회차를 연다', (tester) async {
    await launch(
        tester,
        [
          first.copyWith(setStatus: [true, false])
        ],
        sessionDate: '2026-12-14',
        scale: 1.5);
    expect(find.textContaining('12월 14일'), findsOneWidget);
    expect(find.text('프로그램 둘러보기'), findsNothing);
    await tester.ensureVisible(find.text('이어서 운동'));
    await tester.tap(find.text('이어서 운동'));
    expect(destination, 'workout');
    expect(tester.takeException(), isNull);
  });

  testWidgets('세트 입력을 마치면 저장 전에는 운동 화면으로 이동한다', (tester) async {
    await launch(tester, [
      first.copyWith(setStatus: [true, true])
    ]);
    await tester.tap(find.text('기록 확인하기'));
    expect(destination, 'workout');
  });

  testWidgets('재실행 후 저장 완료라면 빈 운동 계획을 권하지 않는다', (tester) async {
    await launch(tester, null, committed: true);
    expect(find.text('운동 직접 기록'), findsNothing);
    expect(find.text('프로그램 둘러보기'), findsNothing);
    await tester.tap(find.text('리포트 보기').first);
    expect(destination, 'report');
  });

  testWidgets('빈 상태에서도 바로 기록하고 중복 총볼륨 카드 없이 실제 0보를 표시한다', (tester) async {
    await launch(tester, []);
    await tester.tap(find.text('운동 직접 기록'));
    expect(destination, 'workout');
    await tester.ensureVisible(find.text('0보'));
    await tester.tap(find.text('0보'));
    expect(destination, date);
    expect(find.text('최근 루틴 총볼륨'), findsNothing);
  });
}
