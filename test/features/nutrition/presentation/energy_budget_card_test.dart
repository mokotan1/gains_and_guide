import 'dart:async';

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
      lifeActivityKcal: 499.5,
      exerciseKcal: 212.5,
      totalBurnFullDayKcal: projectedBurn,
      totalBurnSoFarKcal: isToday ? 1392.5 : projectedBurn,
      appStrengthKcal: strengthKcal,
      appCardioKcal: cardioKcal,
      intakeKcal: intake,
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
  intakeTargetKcal: 2279,
  remainingKcal: 479,
);

Future<void> _show(
  WidgetTester tester,
  Future<EnergyBudget> Function(String) load, {
  Widget child = const NutritionScreen(),
  TextScaler? textScaler,
  double foodCalories = 1500,
}) =>
    tester.pumpWidget(
      ProviderScope(
        overrides: [
          selectedDiaryDateProvider.overrideWith((_) => _now),
          diaryClockProvider.overrideWithValue(() => _now),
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
                DiaryEnergyWindow.forDate(DateTime.parse(date), now: _now),
                const DiaryHealthDay(status: DiaryHealthStatus.unsupported),
              )),
        ],
        child: MaterialApp(
          home: child,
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

void main() {
  testWidgets('uses the provider total before rounding each component',
      (tester) async {
    await _show(tester, (date) async {
      expect(date, _date);
      return _budget(strengthKcal: 150, cardioKcal: 40);
    });
    await tester.pumpAndSettle();

    expect(find.text('남은 칼로리 577 kcal'), findsOneWidget);
    expect(find.text('섭취 한도 2,077 · 먹은 칼로리 1,500'), findsOneWidget);
    expect(find.text('기초대사량 1,665'), findsOneWidget);
    expect(find.text('+ 생활 활동 500'), findsOneWidget);
    expect(find.text('추정'), findsOneWidget);
    expect(find.text('+ 운동 213'), findsOneWidget);
    expect(find.text('웨이트 150 · 유산소 40'), findsOneWidget);
    expect(find.textContaining('기기 총소모'), findsNothing);
    expect(find.text('= 총 소모 2,377 kcal (하루 예상)'), findsOneWidget);
    expect(find.text('총 소모 2,377 − 적자 300 = 섭취 한도 2,077'), findsOneWidget);
    expect(find.text('기초대사량: 검사표 입력값 · 2026-12-07'), findsOneWidget);
    expect(find.text('일부 활동 미반영'), findsOneWidget);
    expect(find.textContaining('지금까지 소모'), findsNothing);
    final progress = tester.widget<LinearProgressIndicator>(
      find.byWidgetPredicate((widget) =>
          widget is LinearProgressIndicator &&
          widget.semanticsLabel == '한도 대비 섭취 열량'),
    );
    expect(progress.value, closeTo(1500 / 2077, 0.0001));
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

    expect(find.text('고정 목표 1,400'), findsOneWidget);
    expect(find.text('한도 초과 100 kcal'), findsOneWidget);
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

    expect(find.text('기기 총소모 (삼성 헬스·지금까지) 2,078'), findsOneWidget);
    expect(find.text('+ 앱 기록 운동 393'), findsOneWidget);
    expect(find.text('웨이트 255 · 유산소 138'), findsOneWidget);
    expect(find.text('15세트 기준 45분 추정 · MET 5.0'), findsOneWidget);
    expect(find.text('= 총 소모(지금까지) 2,471 kcal'), findsOneWidget);
    expect(find.text('자정~22:27'), findsOneWidget);
    expect(find.text('+ 남은 시간 기초 소모 108'), findsOneWidget);
    expect(find.text('= 하루 예상 2,579 kcal'), findsOneWidget);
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

      expect(find.text('세트 수 기준 ${minutes}분 추정'), findsOneWidget);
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

    expect(find.text('+ 앱 기록 운동 347'), findsOneWidget);
    expect(find.text('타이머 52분'), findsOneWidget);
    expect(find.text('중복 제외 · 46 kcal'), findsOneWidget);
    expect(find.text('= 총 소모(지금까지) 2,426 kcal'), findsOneWidget);
    expect(find.text('= 하루 예상 2,533 kcal'), findsOneWidget);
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
    expect(find.text('1,500 kcal'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.descendant(
      of: find.ancestor(of: budgetError, matching: find.byType(AppCard)),
      matching: find.text('다시 시도'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('남은 칼로리 577 kcal'), findsOneWidget);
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
    expect(find.text('총 소모(하루 예상) 2,579 kcal'), findsOneWidget);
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
