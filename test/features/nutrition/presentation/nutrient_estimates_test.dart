import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrient_providers.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';
import 'package:gains_and_guide/features/nutrition/domain/nutrient_reference.dart';
import 'package:gains_and_guide/features/nutrition/presentation/daily_nutrition_card.dart';
import 'package:gains_and_guide/features/nutrition/presentation/food_entry_form_screen.dart';
import 'package:gains_and_guide/features/nutrition/presentation/nutrient_breakdown_widgets.dart';

import 'nutrition_widgets_test.dart' as fixtures;

const _date = '2026-12-03';
const _cheese = FoodReference(
  id: 'cheese',
  name: '치즈',
  unit: 'g',
  source: '식약처',
  basisQuantity: 100,
  basisCalories: 176,
  nutrients: FoodNutrients(
    {
      NutrientId.protein: 5.5,
      NutrientId.carbs: 5,
      NutrientId.fat: 6,
      NutrientId.sodium: 0,
    },
    {
      NutrientId.calcium: NutrientEstimate(
        value: 50,
        low: 20,
        high: 120,
        sampleCount: 24,
        source: '대표식품:치즈',
        confidence: EstimateConfidence.medium,
      ),
      NutrientId.fiber: NutrientEstimate(
        value: .5,
        low: 0,
        high: 1,
        sampleCount: 12,
        source: '소분류:유가공품',
        confidence: EstimateConfidence.low,
      ),
    },
    RelativeRange(.88, 1.135),
    {
      NutrientId.protein: RelativeRange(9 / 11, 13 / 11),
      NutrientId.carbs: RelativeRange(.8, 1.2),
      NutrientId.fat: RelativeRange(.75, 1.25),
    },
    '대표식품:치즈',
  ),
);

Finder _nutrientRow(NutrientId id) => find.byWidgetPredicate(
      (widget) => widget is NutrientAmountRow && widget.id == id,
    );

Finder _rowText(NutrientId id, String text) =>
    find.descendant(of: _nutrientRow(id), matching: find.text(text));

Future<void> _openSection(WidgetTester tester, String label) async {
  final section = find.text(label);
  await tester.ensureVisible(section);
  await tester.pumpAndSettle();
  await tester.tap(section);
  await tester.pumpAndSettle();
}

void main() {
  for (final scale in [1.3, 1.6]) {
    testWidgets(
        '320px ${scale}x amount form scales category estimates and ranges',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 1160));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(fixtures.app(
        const FoodEntryFormScreen(
          date: _date,
          meal: 'lunch',
          initialEntry: FoodEntry(
            id: 'cheese-entry',
            date: _date,
            meal: 'lunch',
            food: _cheese,
            quantity: 100,
          ),
        ),
        fixtures.MemoryNutrition(),
        scale: TextScaler.linear(scale),
      ));
      await tester.pumpAndSettle();
      await _openSection(tester, '무기질');
      expect(_rowText(NutrientId.calcium, '≈ 20–120mg'), findsOneWidget);

      final amount = find.byKey(const ValueKey('food-quantity'));
      await tester.ensureVisible(amount);
      await tester.pumpAndSettle();
      await tester.enterText(amount, '200');
      await tester.pumpAndSettle();
      expect(find.text('먹은 열량 352 kcal'), findsOneWidget);
      expect(find.text('추정 범위 310–400 kcal'), findsOneWidget);
      expect(find.text('단백질 11g'), findsOneWidget);
      expect(find.text('추정 범위 9–13g'), findsOneWidget);
      expect(find.text('탄수 10g'), findsOneWidget);
      expect(find.text('추정 범위 8–12g'), findsOneWidget);
      expect(find.text('지방 12g'), findsOneWidget);
      expect(find.text('추정 범위 9–15g'), findsOneWidget);
      expect(find.text('같은 식품군 25–75% 범위 · 조리법·브랜드 차이'), findsOneWidget);

      final calcium = _nutrientRow(NutrientId.calcium);
      await tester.ensureVisible(calcium);
      expect(_rowText(NutrientId.calcium, '≈ 40–240mg'), findsOneWidget);
      expect(_rowText(NutrientId.calcium, '카테고리 추정'), findsOneWidget);
      expect(
          _rowText(NutrientId.calcium, '권장 기준 800 mg의 ≈ 13%'), findsOneWidget);
      expect(
        _rowText(
            NutrientId.calcium, '같은 식품군(치즈) 측정값 24개의 중간값·10–90% 범위 · 신뢰도 중간'),
        findsOneWidget,
      );
      expect(_rowText(NutrientId.sodium, '0 mg'), findsOneWidget);
      expect(_rowText(NutrientId.sodium, '카테고리 추정'), findsNothing);
      expect(_rowText(NutrientId.iron, '정보 없음'), findsOneWidget);

      await _openSection(tester, '탄수·지방 세부');
      expect(_rowText(NutrientId.fiber, '≈ 0–2g'), findsOneWidget);
      expect(
        _rowText(
            NutrientId.fiber, '같은 식품군(유가공품) 측정값 12개의 중간값·10–90% 범위 · 신뢰도 낮음'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('daily card shows combined totals, range and estimate coverage',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        dailyNutritionProvider.overrideWith((ref, date) async => DailyNutrition(
              date: date,
              day: const NutrientTotals(
                calories: 610,
                caloriesLow: 540,
                caloriesHigh: 720,
                entryCount: 3,
                amounts: {
                  NutrientId.protein: 40,
                  NutrientId.carbs: 30,
                  NutrientId.calcium: 50,
                },
                estimatedAmounts: {
                  NutrientId.protein: 10,
                  NutrientId.calcium: 100,
                },
                lowAmounts: {NutrientId.protein: 45, NutrientId.calcium: 90},
                highAmounts: {NutrientId.protein: 60, NutrientId.calcium: 290},
                entriesWithValue: {
                  NutrientId.protein: 2,
                  NutrientId.carbs: 2,
                  NutrientId.calcium: 2,
                },
                entriesEstimated: {
                  NutrientId.protein: 1,
                  NutrientId.calcium: 1
                },
              ),
              byMeal: const {
                'breakfast': NutrientTotals(
                  calories: 310,
                  caloriesLow: 260,
                  caloriesHigh: 380,
                  entryCount: 1,
                  estimatedAmounts: {NutrientId.protein: 10},
                  entriesEstimated: {NutrientId.protein: 1},
                ),
                'lunch': NutrientTotals(
                  calories: 300,
                  entryCount: 2,
                  amounts: {NutrientId.protein: 40},
                  entriesWithValue: {NutrientId.protein: 2},
                  estimatedAmounts: {NutrientId.calcium: 100},
                  entriesEstimated: {NutrientId.calcium: 1},
                ),
              },
              references: defaultNutrientReferences,
              proteinTargetGrams: 100,
            )),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: const Scaffold(
          body: SingleChildScrollView(
              child: Column(children: [
            DailyNutritionCard(date: _date),
            MealRecordCard(
                date: _date, meal: 'breakfast', child: Text('아침 기록')),
            MealRecordCard(date: _date, meal: 'lunch', child: Text('점심 기록')),
          ])),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('610 kcal'), findsOneWidget);
    expect(find.text('추정 범위 45–60g'), findsNothing);
    expect(find.bySemanticsLabel('하루 탄수 열량 비율'), findsNothing);
    await _openSection(tester, '하루 추정 범위');
    expect(find.text('열량 추정 범위 540–720 kcal'), findsOneWidget);
    expect(find.text('단백질 ≈ 50g'), findsOneWidget);
    expect(find.text('하루 단백질 추정 범위 45–60g'), findsOneWidget);
    expect(find.text('탄단지 일부 미제공'), findsOneWidget);
    expect(find.text('비타민·무기질 일부 미제공'), findsOneWidget);
    expect(find.text('탄수 최소 30g'), findsWidgets);
    expect(find.text('부분합'), findsOneWidget);
    expect(find.textContaining('최소 30g ·'), findsNothing);
    expect(find.text('아침 · 약 310 kcal'), findsOneWidget);
    expect(find.text('단백질 약 10g'), findsOneWidget);
    expect(find.text('점심 · 300 kcal'), findsOneWidget);
    final meals = tester.widget<PieChart>(find.descendant(
        of: find.byKey(const ValueKey('meal-energy-shares')),
        matching: find.byType(PieChart)));
    expect(meals.data.sections.map((s) => s.value), [310, 300]);
    expect(find.text('51%'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const ValueKey('meal-macros-아침')),
            matching: find.byType(PieChart)),
        findsNothing);
    expect(find.text('단백질 40g'), findsOneWidget);
    final proteinProgress = tester.widget<LinearProgressIndicator>(
      find.byWidgetPredicate((widget) =>
          widget is LinearProgressIndicator &&
          widget.semanticsLabel?.startsWith('단백질 목표') == true),
    );
    expect(proteinProgress.value, .5);
    expect(proteinProgress.semanticsValue, '단백질 50/100 g · 50%');

    await _openSection(tester, '비타민·무기질');
    await tester.ensureVisible(_nutrientRow(NutrientId.calcium));
    expect(_rowText(NutrientId.calcium, '150 mg (≈ 90–290)'), findsOneWidget);
    expect(_rowText(NutrientId.calcium, '추정 포함'), findsOneWidget);
    expect(_rowText(NutrientId.calcium, '권장 기준 800 mg의 ≈ 19%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
