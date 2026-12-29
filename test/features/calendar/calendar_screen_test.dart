import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/calendar/application/calendar_providers.dart';
import 'package:gains_and_guide/features/calendar/presentation/calendar_screen.dart';
import 'package:gains_and_guide/features/nutrition/application/energy_budget_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/domain/energy_budget.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/routine/domain/calendar_exercise_details.dart';

EnergyBudget _budget(String date, {int? limit = 1800}) => EnergyBudget(
      date: date,
      isToday: DateUtils.isSameDay(DateTime.parse(date), DateTime.now()),
      settings: EnergyBudgetSettings(
          mode: IntakeTargetMode.fixed, fixedTargetKcal: limit),
      intakeTargetKcal: limit,
      remainingKcal: limit,
    );

void main() {
  testWidgets('가져온 캘린더 운동의 세트별 실제값·범위·최대 반복·초 단위를 보존해 표시', (tester) async {
    final press = Exercise.initial(
            id: 'calendar_import_press',
            name: '덤벨 프레스',
            sets: 2,
            reps: 5,
            weight: 35,
            calendarDetails: CalendarExerciseDetails(
                sourceKey: 'source',
                rawText: '',
                section: 'performed',
                perHand: true,
                repMax: [8, 5],
                amrap: [false, true],
                isScheduledDeload: true))
        .copyWith(
            setWeights: [35, 40],
            setStatus: [true, true],
            setActualReps: [8, 10]);
    final plank = Exercise.initial(
        id: 'calendar_import_plank',
        name: '플랭크',
        sets: 1,
        reps: 30,
        weight: 0,
        isBodyweight: true,
        calendarDetails: CalendarExerciseDetails(
            sourceKey: 'source',
            rawText: '',
            targetUnit: 'seconds',
            repMax: [60]));
    await tester.pumpWidget(ProviderScope(
        overrides: [
          onboardingProfileProvider.overrideWith((ref) async => null),
          foodEntriesProvider.overrideWith((ref, date) async => []),
          energyBudgetProvider.overrideWith((ref, date) => _budget(date)),
          calendarDayProvider
              .overrideWith((ref, date) async => CalendarDay(planned: [
                    press,
                    plank
                  ], recorded: (
                    strength: [
                      {
                        'name': '추가 기록',
                        'sets': 1,
                        'reps': 0,
                        'weight': 22.5,
                        'rpe': 9,
                        'is_failed': 1,
                      },
                    ],
                    cardio: [
                      {'cardio_name': '걷기', 'duration_minutes': 1.5},
                    ],
                  ), fromSnapshot: true)),
          calendarMarksProvider.overrideWith(
              (ref, range) async => (workouts: <String>{}, meals: <String>{})),
          calendarImportedDatesProvider
              .overrideWith((ref, range) async => <String>{}),
          calendarRestMarkersProvider.overrideWith((ref) async => {}),
          calendarScheduleProvider.overrideWith((ref) async => {}),
        ],
        child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: CalendarScreen(onOpenWorkout: () {}))));
    await tester.pumpAndSettle();
    final pressLabel = find.text('한 손 35.0kg');
    await tester.scrollUntilVisible(pressLabel, 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('한 손 40.0kg'), findsOneWidget);
    expect(find.text('10회'), findsOneWidget);
    expect(find.text('5+회'), findsOneWidget);
    expect(find.text('5–8회'), findsOneWidget);
    expect(find.textContaining('캘린더에 정해진 디로드'), findsOneWidget);
    final plankLabel = find.text('30–60초');
    await tester.scrollUntilVisible(plankLabel, 300,
        scrollable: find.byType(Scrollable).first);
    expect(plankLabel, findsOneWidget);
    final exactCardio = find.text('1.5분 기록');
    await tester.scrollUntilVisible(exactCardio, 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('실제 0회'), findsOneWidget);
    expect(find.text('중량 22.5kg'), findsOneWidget);
    expect(find.text('운동 강도 9'), findsOneWidget);
    expect(exactCardio, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('작은 화면에 날짜별 계획·기록·칼로리를 보여주고 입력은 해당 화면으로 이동', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 1600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final now = DateTime.now();
    final exercise = Exercise.initial(
        id: 'press', name: '체스트 프레스', sets: 2, reps: 8, weight: 20);
    int nutritionOpened = 0;
    await tester.pumpWidget(ProviderScope(
        overrides: [
          onboardingProfileProvider.overrideWith((ref) async => null),
          foodEntriesProvider.overrideWith((ref, date) async => []),
          energyBudgetProvider.overrideWith((ref, date) => _budget(date)),
          calendarDayProvider
              .overrideWith((ref, date) async => CalendarDay(planned: [
                    exercise
                  ], recorded: (
                    strength: [
                      {'name': '체스트 프레스', 'is_failed': 0}
                    ],
                    cardio: []
                  ))),
          calendarMarksProvider.overrideWith(
              (ref, range) async => (workouts: <String>{}, meals: <String>{})),
          calendarImportedDatesProvider
              .overrideWith((ref, range) async => <String>{}),
          calendarRestMarkersProvider.overrideWith((ref) async => {}),
          calendarScheduleProvider.overrideWith((ref) async => {
                now.weekday: [exercise]
              }),
        ],
        child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: CalendarScreen(
                onOpenWorkout: () {},
                onOpenNutrition: () => nutritionOpened++))));
    await tester.pumpAndSettle();
    expect(find.text('남은 섭취 칼로리'), findsOneWidget);
    expect(find.text('섭취 한도'), findsOneWidget);
    expect(find.text('1,800 kcal'), findsNWidgets(2));
    expect(find.byType(Checkbox), findsNothing);
    await tester.scrollUntilVisible(find.text('이 날짜의 식단 기록'), 400,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('이 날짜의 식단 기록'));
    expect(nutritionOpened, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('식단에서 고른 달이 캘린더의 선택 날짜와 함께 바뀐다', (tester) async {
    await tester.pumpWidget(ProviderScope(
        overrides: [
          onboardingProfileProvider.overrideWith((ref) async => null),
          foodEntriesProvider.overrideWith((ref, date) async => []),
          energyBudgetProvider
              .overrideWith((ref, date) => _budget(date, limit: null)),
          calendarDayProvider.overrideWith((ref, date) async =>
              const CalendarDay(
                  planned: [], recorded: (strength: [], cardio: []))),
          calendarMarksProvider.overrideWith(
              (ref, range) async => (workouts: <String>{}, meals: <String>{})),
          calendarImportedDatesProvider
              .overrideWith((ref, range) async => <String>{}),
          calendarRestMarkersProvider.overrideWith((ref) async => {}),
          calendarScheduleProvider.overrideWith((ref) async => {}),
        ],
        child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: CalendarScreen(onOpenWorkout: () {}))));
    await tester.pumpAndSettle();
    final container =
        ProviderScope.containerOf(tester.element(find.byType(CalendarScreen)));
    container.read(selectedDiaryDateProvider.notifier).state =
        DateTime(2027, 1, 5);
    await tester.pumpAndSettle();
    expect(find.text('2027년 1월'), findsOneWidget);
    expect(find.text('1월 5일 화요일'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.3, 1.6]) {
    testWidgets('기본 19pt와 글자 배율 $scale 달력이 320px에 맞는다', (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      final planned = DateTime(now.year, now.month, now.day == 1 ? 2 : 1);
      final exercise = Exercise.initial(
          id: 'responsive',
          name: '아주 긴 이름의 덤벨 프레스',
          sets: 3,
          reps: 10,
          weight: 22.5);
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(ProviderScope(
          overrides: [
            onboardingProfileProvider.overrideWith((ref) async => null),
            foodEntriesProvider.overrideWith((ref, date) async => []),
            energyBudgetProvider.overrideWith((ref, date) => _budget(date)),
            calendarDayProvider.overrideWith((ref, date) async => CalendarDay(
                planned: [exercise], recorded: (strength: [], cardio: []))),
            calendarMarksProvider.overrideWith((ref, range) async => (
                  workouts: {nutritionDateKey(now)},
                  meals: {nutritionDateKey(now)}
                )),
            calendarImportedDatesProvider.overrideWith((ref, range) async =>
                {nutritionDateKey(now), nutritionDateKey(planned)}),
            calendarRestMarkersProvider.overrideWith((ref) async => {}),
            calendarScheduleProvider.overrideWith((ref) async => {}),
          ],
          child: MaterialApp(
              theme: AppTheme.lightTheme,
              builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(scale)),
                  child: child!),
              home: CalendarScreen(onOpenWorkout: () {}))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      try {
        final calendar = find.byType(Card).first;
        for (final (label, icon) in [
          ('운동 예정', Icons.circle),
          ('운동 기록', Icons.check),
          ('식단 기록', Icons.restaurant),
        ]) {
          final marker =
              find.descendant(of: calendar, matching: find.byIcon(icon));
          final legend = find.descendant(
              of: find.widgetWithText(Row, label), matching: find.byIcon(icon));
          expect(marker, findsOneWidget);
          expect(legend, findsOneWidget);
          expect(tester.widget<Icon>(legend).color,
              tester.widget<Icon>(marker.first).color);
        }
        expect(
            find.bySemanticsLabel(RegExp(
                '${now.year}년 ${now.month}월 ${now.day}일 .*오늘, 운동 기록, 식단 기록')),
            findsOneWidget);
        expect(
            find.bySemanticsLabel(RegExp(
                '${planned.year}년 ${planned.month}월 ${planned.day}일 .*요일, 운동 예정')),
            findsOneWidget);
      } finally {
        semantics.dispose();
      }
      final numbers = find.text('22.5kg');
      await tester.scrollUntilVisible(numbers, 300,
          scrollable: find.byType(Scrollable).first);
      expect(numbers, findsOneWidget);
      expect(find.text('1–3세트'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
