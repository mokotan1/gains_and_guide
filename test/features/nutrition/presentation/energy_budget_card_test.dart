import 'package:gains_and_guide/features/weekly_report/application/routine_progress_provider.dart';
import 'package:gains_and_guide/features/weekly_report/data/routine_progress_repository.dart';
import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/presentation/app_card.dart';
import 'package:gains_and_guide/features/nutrition/application/energy_budget_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/energy_budget.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/presentation/calorie_summary_card.dart';
import 'package:gains_and_guide/features/nutrition/presentation/daily_activity_cards.dart';
import 'package:gains_and_guide/features/nutrition/presentation/diary_date_bar.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/workout_progress_screen.dart';
import 'package:gains_and_guide/features/nutrition/presentation/energy_budget_card.dart';
import 'package:gains_and_guide/features/nutrition/presentation/energy_burn_chart.dart';
import 'package:gains_and_guide/features/nutrition/presentation/nutrition_screen.dart';

const _date = '2026-12-08';
final _now = DateTime(2026, 12, 8, 22, 27);

EnergyBudget _budget({
  EnergyBudgetSettings settings = const EnergyBudgetSettings(),
  bool isToday = false,
  int intake = 1500,
  int? limit = 2077,
  double projectedBurn = 2377,
  double? strengthKcal,
  double? cardioKcal,
}) =>
    EnergyBudget(
      date: _date,
      isToday: isToday,
      settings: settings,
      bodyDate: '2026-12-07',
      bmrSourceLabel: '검사표 입력값',
      bmrFullDayKcal: 1665,
      bmrSoFarKcal: isToday ? 900 : 1665,
      lifeActivityKcal: 499.5,
      lifeActivitySoFarKcal: isToday ? 280 : 499.5,
      exerciseKcal: 212.5,
      totalBurnFullDayKcal: projectedBurn,
      totalBurnSoFarKcal: isToday ? 1392.5 : projectedBurn,
      appStrengthKcal: strengthKcal,
      appCardioKcal: cardioKcal,
      intakeKcal: intake,
      intakeEntryCount: 1,
      intakeTargetKcal: limit,
      remainingKcal: limit == null ? null : limit - intake,
      isPartial: true,
    );

const _todayBudget = EnergyBudget(
  date: _date,
  isToday: true,
  settings: EnergyBudgetSettings(deficitKcal: 300),
  bmrFullDayKcal: 1665,
  exerciseKcal: 393.1,
  deviceTotalSoFarKcal: 2078,
  appStrengthKcal: 255,
  appCardioKcal: 138.1,
  appExtraKcal: 393.1,
  appStrengthMinutes: 45,
  appStrengthMinutesEstimated: true,
  appStrengthMet: 5,
  duplicateExcludedKcal: 0,
  duplicateExcludedLabels: [
    '걷기 10분 (삼성 헬스 기록)',
    '걷기 18분 (삼성 헬스 기록)',
  ],
  totalBurnSoFarKcal: 2471.1,
  deviceRestOfDayKcal: 107.5,
  totalBurnFullDayKcal: 2578.6,
  intakeKcal: 1800,
  intakeEntryCount: 1,
  intakeTargetKcal: 2279,
  remainingKcal: 479,
);

Future<void> _show(
  WidgetTester tester,
  Future<EnergyBudget> Function(String) load, {
  Widget? child,
  TextScaler? textScaler,
  double foodCalories = 1500,
  DateTime? now,
}) =>
    tester.pumpWidget(
      ProviderScope(
        overrides: [
          routineProgressProvider
              .overrideWith((_, __) async => const ProgressBook([], [], [])),
          onboardingProfileProvider.overrideWith((_) async => null),
          selectedDiaryDateProvider.overrideWith((_) => now ?? _now),
          diaryClockProvider.overrideWithValue(() => now ?? _now),
          energyBudgetProvider.overrideWith((_, date) => load(date)),
          foodEntriesProvider.overrideWith((_, date) async => [
                FoodEntry(
                  id: 'test-food',
                  date: date,
                  meal: 'breakfast',
                  quantity: 1,
                  food: FoodReference(
                    id: 'food',
                    name: '테스트 식사',
                    unit: '회',
                    source: '직접 입력',
                    basisQuantity: 1,
                    basisCalories: foodCalories,
                  ),
                ),
              ]),
          bodyCompositionProvider.overrideWith((_, date) async => null),
          dayHealthProvider.overrideWith((_, date) async => (
                DiaryEnergyWindow.forDate(DateTime.parse(date),
                    now: now ?? _now),
                const DiaryHealthDay(status: DiaryHealthStatus.unsupported),
              )),
        ],
        child: MaterialApp(
          home: child ??
              Consumer(
                  builder: (context, ref, _) => Scaffold(
                          body: ListView(children: [
                        const DiaryDateBar(),
                        DailyActivityCards(
                            date: nutritionDateKey(
                                ref.watch(selectedDiaryDateProvider)),
                            showEnergyBudget: true),
                      ]))),
          builder: textScaler == null
              ? null
              : (context, child) => MediaQuery(
                    data:
                        MediaQuery.of(context).copyWith(textScaler: textScaler),
                    child: child!,
                  ),
        ),
      ),
    );

Future<void> _openDetails(WidgetTester tester) async {
  final toggle = find.text('계산 내역');
  if (toggle.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(toggle);
  }
  await tester.pumpAndSettle();
  await tester.tap(toggle);
  await tester.pumpAndSettle();
}

void _expectInformationalBurn() {
  final burn = find.byType(EnergyBurnChart);
  expect(burn, findsOneWidget);
  expect(
      find.descendant(of: burn, matching: find.byType(LinearProgressIndicator)),
      findsNothing);
  expect(
      find.descendant(
          of: burn, matching: find.textContaining(RegExp(r'%| / '))),
      findsNothing);
}

void main() {
  testWidgets('식단 날짜와 소모 열량은 연동되고 루틴 성장에는 열량 카드가 없다', (tester) async {
    var intake = 1800;
    await _show(tester, (date) async => _budget(isToday: true, intake: intake),
        child: const IndexedStack(
            children: [NutritionScreen(), WorkoutProgressScreen()]));
    await tester.pumpAndSettle();
    Finder both(String text) => find.text(text, skipOffstage: false);
    expect(both('2,377 kcal'), findsOneWidget);
    expect(both('407 kcal 더 섭취'), findsOneWidget);
    expect(both('577 kcal 덜 섭취'), findsOneWidget);
    expect(both('생활 활동'), findsNothing);
    expect(both('하루 걸음'), findsNothing);
    final container =
        ProviderScope.containerOf(tester.element(find.byType(NutritionScreen)));
    intake = 2377;
    container.invalidate(energyBudgetProvider(_date));
    await tester.pumpAndSettle();
    expect(both('섭취량과 같음'), findsOneWidget);
    await tester.tap(find.byTooltip('이전 날짜'));
    await tester.pumpAndSettle();
    expect(both('2026-12-07'), findsOneWidget);
    final chip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, '소모 열량', skipOffstage: false));
    chip.onSelected!(true);
    await tester.pumpAndSettle();
    expect(both('2026-12-07'), findsNWidgets(2));
    expect(both('생활 활동'), findsOneWidget);
    expect(both('계산 내역'), findsOneWidget);
    expect(both('하루 걸음'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('오늘 걸음 바로가기는 소모 열량에서 걸음을 먼저 표시한다', (tester) async {
    await _show(tester, (_) async => _budget(isToday: true),
        child: const WorkoutProgressScreen(openSteps: true));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '소모 열량'))
            .selected,
        isTrue);
    expect(tester.getTopLeft(find.text('하루 걸음')).dy,
        lessThan(tester.getTopLeft(find.byType(EnergyBudgetCard)).dy));
  });
  testWidgets('현재 소모와 하루 예상치를 목표 표시 없이 시각에 맞춰 갱신한다', (tester) async {
    for (final hour in [0, 6, 12, 18]) {
      final now = DateTime(2026, 12, 8, hour);
      final budget = computeEnergyBudget(
        date: _date,
        window: DiaryEnergyWindow.forDate(DateTime.parse(_date), now: now),
        settings: const EnergyBudgetSettings(),
        body: const BodyCompositionMeasurement(
          date: _date,
          kind: BodyCompositionKind.measuredBmr,
          value: 1800,
        ),
      );
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
        body: SingleChildScrollView(
            child: EnergyBudgetCard(
          budget: budget,
          through: now,
          onEdit: null,
        )),
      )));
      await tester.pumpAndSettle();
      _expectInformationalBurn();
      expect(find.text('${hour.toString().padLeft(2, '0')}:00까지 소모'),
          findsOneWidget);
      expect(find.text('하루 예상 소모'), findsOneWidget);
      expect(find.text('2,340 kcal'), findsOneWidget);
      if (hour == 0) {
        expect(find.byType(PieChart), findsNothing);
        expect(find.text('0 kcal'), findsNWidgets(4));
      } else {
        final chart = tester.widget<PieChart>(find.byType(PieChart)).data;
        expect(chart.centerSpaceRadius, 0);
        expect(chart.sections, hasLength(2));
        expect(chart.sections.first.value, closeTo(1800 * hour / 24, 1e-8));
        expect(chart.sections.last.value, closeTo(540 * hour / 24, 1e-8));
        expect(find.text('${(540 * hour / 24).round()} kcal'), findsOneWidget);
        expect(find.text('0 kcal'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('uses the provider total before rounding each component',
      (tester) async {
    await _show(tester, (date) async {
      expect(date, _date);
      return _budget(strengthKcal: 150, cardioKcal: 40);
    });
    await tester.pumpAndSettle();

    expect(find.text('남은 칼로리 577 kcal'), findsOneWidget);
    expect(find.text('섭취 한도 2,077 · 먹은 칼로리 1,500'), findsOneWidget);
    _expectInformationalBurn();
    expect(find.text('1,665 kcal'), findsOneWidget);
    expect(find.text('500 kcal'), findsOneWidget);
    expect(find.text('계수 추정'), findsOneWidget);
    expect(find.text('213 kcal'), findsOneWidget);
    expect(find.text('웨이트 150 · 유산소 40'), findsNothing);
    await _openDetails(tester);
    expect(find.text('웨이트 150 · 유산소 40'), findsOneWidget);
    expect(find.textContaining('기기 총소모'), findsNothing);
    expect(find.text('2,377 kcal'), findsOneWidget);
    expect(find.text('총 소모 2,377 − 적자 300 = 섭취 한도 2,077'), findsOneWidget);
    expect(find.text('기초대사량 · 검사표 입력값 · 2026-12-07'), findsOneWidget);
    expect(find.text('일부 활동 미반영'), findsOneWidget);
    expect(find.textContaining('지금까지 소모'), findsNothing);
    final progress = tester.widget<LinearProgressIndicator>(
      find.byWidgetPredicate((widget) =>
          widget is LinearProgressIndicator &&
          widget.semanticsLabel == '한도 대비 섭취 열량'),
    );
    expect(progress.value, closeTo(1500 / 2077, 0.0001));
  });

  testWidgets(
      'updates date, budget source and remaining calories for four days',
      (tester) async {
    final now = DateTime(2026, 12, 9, 18);
    await _show(tester, (date) async {
      final day = DateTime.parse(date);
      return computeEnergyBudget(
        date: date,
        window: DiaryEnergyWindow.forDate(day, now: now),
        settings: const EnergyBudgetSettings(fixedTargetKcal: 2400),
        body: day.day < 8
            ? null
            : const BodyCompositionMeasurement(
                date: _date,
                kind: BodyCompositionKind.measuredBmr,
                value: 1787.6,
              ),
        exerciseKcal: day.day == 8 ? 348.6 : null,
        intakeKcal: const {9: 659, 8: 2294, 7: 1961, 6: 0}[day.day]!,
        intakeEntryCount: 1,
      );
    }, now: now);
    await tester.pumpAndSettle();

    Future<void> previousDay() async {
      await tester.tap(find.byTooltip('이전 날짜'));
      await tester.pumpAndSettle();
    }

    expect(find.text('2026-12-09'), findsOneWidget);
    expect(find.text('남은 칼로리 1,365 kcal'), findsOneWidget);
    await previousDay();
    expect(find.text('2026-12-08'), findsOneWidget);
    expect(find.text('349 kcal'), findsOneWidget);
    expect(find.text('2,672 kcal'), findsOneWidget);
    expect(find.text('남은 칼로리 78 kcal'), findsOneWidget);
    await previousDay();
    expect(find.text('2026-12-07'), findsOneWidget);
    expect(find.text('남은 칼로리 439 kcal'), findsOneWidget);
    await _openDetails(tester);
    expect(
        find.text('12월 7일까지 체성분 기록이 없어 고정 목표 2,400 kcal 적용'), findsOneWidget);
    expect(find.text('체성분을 입력하면 총 소모와 한도를 계산해요'), findsNothing);
    await previousDay();
    expect(find.text('2026-12-06'), findsOneWidget);
    await _openDetails(tester);
    expect(
        find.text('12월 6일까지 체성분 기록이 없어 고정 목표 2,400 kcal 적용'), findsOneWidget);
    expect(find.text('남은 칼로리 2,400 kcal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a fixed goal and the amount above the limit',
      (tester) async {
    await _show(
        tester,
        (_) async => _budget(
              settings: const EnergyBudgetSettings(
                mode: IntakeTargetMode.fixed,
                fixedTargetKcal: 1400,
              ),
              limit: 1400,
            ));
    await tester.pumpAndSettle();

    await _openDetails(tester);
    expect(find.text('고정 목표 1,400'), findsOneWidget);
    final excess = find.text('한도 초과 100 kcal');
    expect(find.descendant(of: find.byType(EnergyBudgetCard), matching: excess),
        findsOneWidget);
    expect(find.text('877 kcal 덜 섭취'), findsOneWidget);
    expect(find.textContaining('적자'), findsNothing);
  });

  testWidgets('shows the fixed goal with exercise added', (tester) async {
    await _show(
        tester,
        (_) async => _budget(
              settings: const EnergyBudgetSettings(
                mode: IntakeTargetMode.fixedPlusExercise,
                fixedTargetKcal: 1800,
              ),
              limit: 2013,
            ));
    await tester.pumpAndSettle();

    await _openDetails(tester);
    expect(find.text('고정 목표 1,800 + 운동 213 = 섭취 한도 2,013'), findsOneWidget);
  });

  testWidgets('identifies when the basal burn floor changes the limit',
      (tester) async {
    await _show(
        tester,
        (_) async => _budget(
              settings: const EnergyBudgetSettings(deficitKcal: 1000),
              limit: 1665,
            ));
    await tester.pumpAndSettle();

    expect(find.text('남은 칼로리 165 kcal'), findsOneWidget);
    await _openDetails(tester);
    expect(find.textContaining('기초대사량 하한 적용'), findsOneWidget);
  });

  testWidgets(
      'shows the zero limit floor when device burn is below the deficit',
      (tester) async {
    await _show(
      tester,
      (date) async => EnergyBudget(
        date: date,
        isToday: true,
        settings: const EnergyBudgetSettings(),
        deviceTotalSoFarKcal: 100,
        deviceRestOfDayKcal: 0,
        appExtraKcal: 0,
        totalBurnSoFarKcal: 100,
        totalBurnFullDayKcal: 100,
        intakeTargetKcal: 0,
        remainingKcal: 0,
      ),
    );
    await tester.pumpAndSettle();

    await _openDetails(tester);
    expect(find.text('총 소모(하루 예상) 100 − 적자 300 → 섭취 한도 0\n최소 0 kcal 적용'),
        findsOneWidget);
  });

  testWidgets('offers to edit body composition when BMR is missing',
      (tester) async {
    await _show(
        tester,
        (date) async => EnergyBudget(
              date: date,
              isToday: false,
              settings: const EnergyBudgetSettings(),
              intakeKcal: 1500,
              intakeEntryCount: 1,
            ));
    await tester.pumpAndSettle();

    expect(find.text('목표 없음'), findsOneWidget);
    expect(find.text('체성분을 입력하면 총 소모와 한도를 계산해요'), findsOneWidget);
    expect(find.textContaining('하루 예상'), findsNothing);
    final edit = find.text('체성분·목표 수정');
    await tester.ensureVisible(edit);
    await tester.tap(edit);
    await tester.pumpAndSettle();
    expect(find.text('체성분 수정'), findsOneWidget);
    expect(find.text('섭취 목표 수정'), findsOneWidget);
  });

  testWidgets(
      'shows Samsung Health plus app workouts and the full-day estimate',
      (tester) async {
    await _show(tester, (_) async => _todayBudget, foodCalories: 1800);
    await tester.pumpAndSettle();

    expect(find.text('삼성 헬스'), findsOneWidget);
    _expectInformationalBurn();
    expect(find.text('2,078 kcal'), findsOneWidget);
    expect(find.text('393 kcal'), findsOneWidget);
    final chart = tester.widget<PieChart>(find.byType(PieChart)).data;
    expect(chart.sections.map((s) => s.value), [2078, 393.1]);
    await _openDetails(tester);
    expect(find.text('웨이트 255 · 유산소 138'), findsOneWidget);
    expect(find.text('15세트 기준 45분 추정 · MET 5.0'), findsOneWidget);
    expect(find.text('22:27까지 소모'), findsOneWidget);
    expect(find.text('2,471 kcal'), findsOneWidget);
    expect(find.text('이후 기초 소모 예상 108 kcal'), findsOneWidget);
    expect(find.text('2,579 kcal'), findsOneWidget);
    expect(
        find.text('총 소모(하루 예상) 2,579 − 적자 300 = 섭취 한도 2,279'), findsOneWidget);
    expect(find.text('섭취 한도 2,279 · 먹은 칼로리 1,800'), findsOneWidget);
    expect(find.text('남은 칼로리 479 kcal'), findsOneWidget);
    expect(find.text('중복 제외'), findsOneWidget);
    expect(find.text('걷기 10분 (삼성 헬스 기록)'), findsOneWidget);
    expect(find.text('걷기 18분 (삼성 헬스 기록)'), findsOneWidget);
    expect(find.text('기기 총소모에 이미 포함된 기록이에요.'), findsOneWidget);
    expect(find.textContaining('생활 활동'), findsNothing);
  });

  for (final minutes in [10, 120]) {
    testWidgets(
        'shows the estimated $minutes minutes when the count is unknown',
        (tester) async {
      await _show(
        tester,
        (date) async => EnergyBudget(
          date: date,
          isToday: false,
          settings: const EnergyBudgetSettings(),
          bmrFullDayKcal: 1665,
          exerciseKcal: 100,
          appStrengthKcal: 100,
          appStrengthMinutes: minutes.toDouble(),
          appStrengthMinutesEstimated: true,
        ),
      );
      await tester.pumpAndSettle();

      await _openDetails(tester);
      expect(find.text('세트 수 기준 $minutes분 추정'), findsOneWidget);
    });
  }

  testWidgets('uses net app exercise and the unrounded totals with a timer',
      (tester) async {
    await _show(
        tester,
        (date) async => EnergyBudget(
              date: date,
              isToday: true,
              settings: const EnergyBudgetSettings(
                mode: IntakeTargetMode.fixedPlusExercise,
                fixedTargetKcal: 1800,
              ),
              exerciseKcal: 393.1,
              deviceTotalSoFarKcal: 2078.4,
              appStrengthKcal: 255,
              appCardioKcal: 138.1,
              appExtraKcal: 347.2,
              appStrengthMinutes: 52,
              duplicateExcludedKcal: 45.9,
              totalBurnSoFarKcal: 2425.6,
              deviceRestOfDayKcal: 107.5,
              totalBurnFullDayKcal: 2533.1,
              intakeTargetKcal: 2147,
            ));
    await tester.pumpAndSettle();

    expect(find.text('347 kcal'), findsOneWidget);
    await _openDetails(tester);
    expect(find.text('타이머 52분'), findsOneWidget);
    expect(find.text('중복 제외 · 46 kcal'), findsOneWidget);
    expect(find.text('22:27까지 소모'), findsOneWidget);
    expect(find.text('2,426 kcal'), findsOneWidget);
    expect(find.text('2,533 kcal'), findsOneWidget);
    expect(
        find.text('고정 목표 1,800 + 앱 기록 운동 347 = 섭취 한도 2,147'), findsOneWidget);
  });

  testWidgets('loads, handles a throwing provider, and retries',
      (tester) async {
    final initial = Completer<EnergyBudget>();
    var attempts = 0;
    await _show(tester, (_) {
      attempts++;
      return attempts == 1 ? initial.future : Future.value(_budget());
    });
    expect(find.text('칼로리 한도를 불러오는 중이에요.'), findsOneWidget);

    initial.completeError(UnimplementedError('Provider stub'));
    await tester.pumpAndSettle();
    final budgetError = find.text('칼로리 한도를 불러오지 못했어요.');
    expect(budgetError, findsOneWidget);
    final budgetCard =
        find.ancestor(of: budgetError, matching: find.byType(AppCard));
    expect(find.descendant(of: budgetCard, matching: find.text('1,500 kcal')),
        findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.descendant(
      of: budgetCard,
      matching: find.text('다시 시도'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('남은 칼로리 577 kcal'), findsOneWidget);
    expect(find.text('877 kcal 덜 섭취'), findsOneWidget);
  });

  testWidgets('uses the same intake limit on the calendar summary',
      (tester) async {
    await _show(tester, (_) async => _todayBudget,
        child: const Scaffold(body: CalorieSummaryCard(date: _date)),
        foodCalories: 1800);
    await tester.pumpAndSettle();

    expect(find.text('2,279 kcal'), findsOneWidget);
    expect(find.text('479 kcal'), findsOneWidget);
    expect(find.text('1,800 kcal'), findsOneWidget);
    expect(find.text('2,579 kcal'), findsOneWidget);
    _expectInformationalBurn();
    expect(find.text('지금까지 소모'), findsOneWidget);
    expect(find.text('2,471 kcal'), findsOneWidget);
    expect(find.textContaining('2,078'), findsNothing);
  });

  testWidgets('keeps intake visible in the calendar when there is no limit',
      (tester) async {
    await _show(tester, (_) async => _budget(limit: null),
        child: const Scaffold(body: CalorieSummaryCard(date: _date)));
    await tester.pumpAndSettle();

    expect(find.text('목표 없음'), findsOneWidget);
    expect(find.text('1,500 kcal'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('keeps the budget readable on a narrow screen with large text',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await _show(tester, (_) async => _todayBudget,
        textScaler: const TextScaler.linear(1.6), foodCalories: 1800);
    await tester.pumpAndSettle();

    expect(find.text('남은 칼로리 479 kcal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
