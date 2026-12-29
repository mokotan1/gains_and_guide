import 'dart:async';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/nutrition/application/energy_budget_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrient_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/data/food_search_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/mfds_food_catalog.dart';
import 'package:gains_and_guide/features/nutrition/domain/energy_budget.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_search_filter.dart';
import 'package:gains_and_guide/features/nutrition/presentation/daily_nutrition_card.dart';
import 'package:gains_and_guide/features/nutrition/presentation/daily_nutrition_charts.dart';
import 'package:gains_and_guide/features/nutrition/presentation/energy_budget_card.dart';
import 'package:gains_and_guide/features/nutrition/presentation/food_entry_form_screen.dart';
import 'package:gains_and_guide/features/nutrition/presentation/nutrient_breakdown_widgets.dart';
import 'package:gains_and_guide/features/nutrition/presentation/nutrition_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'nutrition_widgets_test.dart' as fixtures;

const _date = '2026-12-03';
const _chicken = FoodReference(
    id: 'chicken',
    name: '닭가슴살',
    unit: 'g',
    source: '식약처',
    basisQuantity: 100,
    basisCalories: 110);
const _rice = FoodReference(
    id: 'rice',
    name: '쌀밥',
    unit: 'g',
    source: '식약처',
    basisQuantity: 100,
    basisCalories: 145,
    nutrients: FoodNutrients(
      {NutrientId.protein: 2.5, NutrientId.carbs: 33, NutrientId.fat: .9},
      {},
      RelativeRange(.85, 1.1),
      {NutrientId.carbs: RelativeRange(.8, 1.2)},
    ));
const _tomato = FoodReference(
    id: 'tomato',
    name: '방울토마토',
    unit: 'g',
    source: '식약처',
    basisQuantity: 100,
    basisCalories: 25,
    nutrients: FoodNutrients(
        {NutrientId.protein: 1, NutrientId.carbs: 6.02, NutrientId.fat: .13}));
const _ketchup = FoodReference(
    id: 'ketchup',
    name: '케첩',
    unit: 'g',
    source: '식약처',
    basisQuantity: 100,
    basisCalories: 117,
    serving: FoodServing(
        quantity: 10, description: '케첩 1회', source: FoodServing.catalogSource),
    nutrients: FoodNutrients({NutrientId.fat: .3}));
const _quantity = ValueKey('food-quantity');

class _LunchFoods extends fixtures.SearchFoods {
  _LunchFoods() : super(foods: const [_chicken, _rice, _tomato, _ketchup]);

  @override
  Future<List<FoodReference>> search(String query) async =>
      foods.where((food) => food.name == query).toList();
}

class _PorridgePages extends fixtures.SearchFoods {
  @override
  Future<FoodSearchPage> searchPage(String query,
          {int page = 1,
          FoodSearchSource? source,
          FoodSearchFilter filter = const FoodSearchFilter()}) async =>
      (
        items: [
          for (final suffix in page == 1 ? [1, 2] : [3])
            FoodReference(
                id: 'mfds:porridge-$suffix',
                name: '흰죽',
                unit: 'ml',
                source: '식약처',
                basisQuantity: 100,
                basisCalories: 64),
          if (page == 1)
            const FoodReference(
                id: 'mfds:porridge-brand',
                name: '흰죽',
                unit: 'ml',
                source: '식약처',
                basisQuantity: 100,
                basisCalories: 64,
                groups: {FoodGroup.packaged},
                manufacturer: '브랜드 공장'),
        ],
        query: query,
        source: FoodSearchSource.catalog,
        nextPage: page == 1 ? 2 : null,
        total: page == 1 ? 4 : null,
      );
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _select(WidgetTester tester, String query) async {
  await tester.enterText(
      find.byKey(const ValueKey('food-search-query')), query);
  await tester.pumpAndSettle(const Duration(milliseconds: 350));
  await fixtures.selectFirstFoodResult(tester);
}

Future<void> _enterAmount(WidgetTester tester, String value) async {
  final amount = find.byKey(_quantity);
  await tester.ensureVisible(amount);
  await tester.enterText(amount, value);
  await tester.pumpAndSettle();
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('닭가슴살 115g의 검색·섭취량 미리보기·저장·일일 열량이 일치한다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = fixtures.MemoryNutrition();
    await tester.pumpWidget(fixtures.app(const NutritionScreen(), repo,
        search: _LunchFoods(), useDailyNutrition: true));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('식사 추가'));
    await _tap(tester, find.text('점심').last);
    await _select(tester, '닭가슴살');
    await _enterAmount(tester, '115');
    expect(find.text('먹은 열량 127 kcal'), findsOneWidget);
    await _tap(tester, find.text('완료'));
    expect(repo.entries.single.calories, 127);
    expect(find.text('먹은 칼로리 127 kcal'), findsOneWidget);
  });

  testWidgets('열량이 비어 있어도 탄단지를 입력한 뒤 직접 환산을 선택할 수 있다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = fixtures.MemoryNutrition();
    await tester.pumpWidget(fixtures.app(const NutritionScreen(), repo,
        search: _LunchFoods(), useDailyNutrition: true));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('식사 추가'));
    await _tap(tester, find.text('점심').last);
    await _select(tester, '쌀밥');
    await _tap(tester, find.text('제품 영양표시로 직접 입력'));
    await _enterAmount(tester, '150');
    final label = find.byKey(const ValueKey('food-basis-calories'));
    await tester.ensureVisible(label);
    final controller = tester.widget<TextFormField>(label).controller!;
    await tester.enterText(label, '');
    await _tap(tester, find.text('기준량당 영양성분'));
    for (final (id, value) in [('c', '10'), ('p', '10'), ('f', '0')]) {
      final field = find.byKey(ValueKey('food-nutrient-$id'));
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }
    await tester.pumpAndSettle();
    expect(controller.text, isEmpty);
    await _tap(tester, find.text('탄단지 환산 열량 80 kcal 적용'));
    expect(controller.text, '80');
    await _tap(tester, find.text('완료'));
    expect(repo.entries.single.calories, 120);
  });

  testWidgets('직접 입력한 영양표는 0과 결측을 구분하고 수정 후에도 보존한다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = fixtures.MemoryNutrition();
    await tester.pumpWidget(fixtures.app(const NutritionScreen(), repo,
        search: _LunchFoods(), useDailyNutrition: true));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('식사 추가'));
    await _tap(tester, find.text('점심').last);
    await _select(tester, '쌀밥');
    await _tap(tester, find.text('제품 영양표시로 직접 입력'));
    await _enterAmount(tester, '150');
    await _tap(tester, find.text('기준량당 영양성분'));
    for (final (id, value) in [('c', '33'), ('p', '0'), ('f', '')]) {
      final field = find.byKey(ValueKey('food-nutrient-$id'));
      await tester.ensureVisible(field);
      await tester.enterText(field, value);
    }
    await tester.pumpAndSettle();
    await _tap(tester, find.text('완료'));
    final saved = repo.entries.single;
    expect(saved.nutrientAmount(NutrientId.carbs), 49.5);
    expect(saved.nutrientAmount(NutrientId.protein), 0);
    expect(saved.nutrientAmount(NutrientId.fat), isNull);
    await _tap(tester, find.text('수정').first);
    await _enterAmount(tester, '50');
    await _tap(tester, find.text('식사 기록 저장'));
    expect(repo.entries.single.nutrientAmount(NutrientId.carbs), 16.5);
    expect(repo.entries.single.nutrientAmount(NutrientId.protein), 0);
    expect(repo.entries.single.nutrientAmount(NutrientId.fat), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('식사 추가는 상단 한 곳에만 있고 각 그래프는 해당 식사와 함께 갱신된다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 3200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = fixtures.MemoryNutrition()
      ..entries = [
        for (final meal in nutritionMeals.keys)
          FoodEntry(
            id: meal,
            date: _date,
            meal: meal,
            quantity: 1,
            food: FoodReference.custom(
              name: '$meal 음식',
              calories: 200,
              carbs: 25,
              protein: 16,
              fat: 4,
            ),
          ),
      ];
    await tester.pumpWidget(
        fixtures.app(const NutritionScreen(), repo, useDailyNutrition: true));
    await tester.pumpAndSettle();
    expect(find.text('식사 추가'), findsOneWidget);
    expect(find.byType(MealRecordCard), findsNWidgets(4));
    expect(
        find.descendant(
            of: find.byType(DailyNutritionCard),
            matching: find.byKey(const ValueKey('meal-energy-shares'))),
        findsOneWidget);
    for (final meal in nutritionMeals.entries) {
      final card = find.byKey(ValueKey('meal-record-$_date-${meal.key}'));
      final chart = find.byKey(ValueKey('meal-macros-${meal.value}'));
      expect(find.text('${meal.value} 추가'), findsNothing);
      expect(
          find.descendant(of: card, matching: find.text('1회')), findsOneWidget);
      expect(chart, findsOneWidget);
      expect(find.descendant(of: card, matching: chart), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('${meal.key} 음식')),
          findsOneWidget);
      expect(find.descendant(of: card, matching: find.byType(PieChart)),
          findsOneWidget);
      expect(
          find.descendant(of: card, matching: find.text('수정')), findsOneWidget);
    }
    await _tap(tester, find.text('삭제').first);
    await _tap(
        tester,
        find.descendant(
            of: find.byType(AlertDialog), matching: find.text('삭제')));
    expect(find.byKey(const ValueKey('meal-macros-아침')), findsNothing);
    expect(find.byType(MealRecordCard), findsNWidgets(3));
    expect(find.byKey(const ValueKey('meal-macros-점심')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('meal, day and budget round raw calories after aggregation',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = fixtures.MemoryNutrition();
    const packagedTomato = FoodReference(
      id: 'mfds:P123-305020100-0140',
      name: '제품 방울토마토',
      unit: 'g',
      source: '식약처',
      basisQuantity: 100,
      basisCalories: 25,
      nutrients: FoodNutrients({}, {}, RelativeRange(.5, 1.68)),
    );
    await tester.pumpWidget(
        fixtures.app(const NutritionScreen(), repo, useDailyNutrition: true));
    await tester.pumpAndSettle();
    final container =
        ProviderScope.containerOf(tester.element(find.byType(NutritionScreen)));
    for (final (portions, hasRange, expected) in [
      ([75.0], false, 19),
      ([25.0, 25.0, 25.0], false, 19),
      ([30.0, 30.0, 30.0], true, 24),
    ]) {
      repo.entries = [
        for (final (index, grams) in portions.indexed)
          FoodEntry(
              id: 'tomato-$index',
              date: _date,
              meal: 'breakfast',
              food: _tomato,
              quantity: grams),
        if (hasRange)
          const FoodEntry(
              id: 'packaged',
              date: _date,
              meal: 'breakfast',
              food: packagedTomato,
              quantity: 4),
      ];
      container.read(nutritionRevisionProvider.notifier).state++;
      await tester.pumpAndSettle();
      final totals = container.read(dailyNutritionProvider(_date)).requireValue;
      expect(totals.day.calories, hasRange ? 23.5 : 18.75);
      expect(totals.day.calories.round(), expected);
      expect(totals.byMeal['breakfast']!.calories, totals.day.calories);
      expect(find.text('$expected kcal'), findsWidgets);
      expect(find.text('아침 · ${hasRange ? '약 ' : ''}$expected kcal'),
          findsOneWidget);
      expect(find.text('먹은 칼로리 $expected kcal'), findsOneWidget);
      expect(
          container.read(energyBudgetProvider(_date)).requireValue.intakeKcal,
          expected);
      if (hasRange) {
        expect(totals.day.caloriesLow.round(), 23);
        expect(totals.day.caloriesHigh.round(), 24);
        await _tap(tester, find.text('추정 범위'));
        expect(find.text('열량 추정 범위 23–24 kcal'), findsOneWidget);
      }
    }
  });

  testWidgets('73 g of packaged tomatoes has the same range after saving',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const name = '방울토마토';
    const category = '대표식품:기타 즉석식품';
    const packagedTomato = FoodReference(
      id: 'mfds:P123-305020100-0140',
      name: name,
      unit: 'g',
      source: '식약처',
      basisQuantity: 100,
      basisCalories: 25,
      nutrients: FoodNutrients({}, {}, RelativeRange(.5, 1.68), {}, category),
    );
    final repo = fixtures.MemoryNutrition();
    await tester.pumpWidget(fixtures.app(const NutritionScreen(), repo,
        search: fixtures.SearchFoods(foods: const [packagedTomato]),
        useDailyNutrition: true));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('식사 추가'));
    await _tap(tester, find.text('점심').last);
    await _select(tester, name);
    await _enterAmount(tester, '73');
    expect(find.text('먹은 열량 18 kcal'), findsOneWidget);
    expect(find.text('추정 범위 9–31 kcal'), findsOneWidget);
    await _tap(tester, find.text('완료'));

    expect(repo.entries.single.food.id, packagedTomato.id);
    expect(repo.entries.single.quantity, 73);
    final summary = find.byType(DailyNutritionCard);
    await tester.ensureVisible(summary);
    await _tap(tester, find.text('추정 범위'));
    expect(find.text('열량 추정 범위 9–31 kcal'), findsOneWidget);
    expect(find.text('열량 9–31 kcal'), findsNothing);
    expect(find.byKey(const ValueKey('meal-energy-shares')), findsNothing);
    expect(find.textContaining('하루 열량의'), findsNothing);
    expect(find.textContaining(category), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'four continued lunch saves use distinct IDs and survive reopening',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = fixtures.MemoryNutrition();
    await tester.pumpWidget(fixtures.app(const NutritionScreen(), repo,
        search: _LunchFoods(), useDailyNutrition: true));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('식사 추가'));
    await _tap(tester, find.text('점심').last);

    for (final (item, grams) in [
      (_chicken, '200'),
      (_rice, '210'),
      (_tomato, '75'),
      (_ketchup, '30'),
    ]) {
      await _select(tester, item.name);
      await _enterAmount(tester, grams);
      final next = find.text('저장하고 계속 추가');
      if (item == _chicken) {
        repo.pending = Completer<void>();
        await _tap(tester, next);
        await tester.tap(next);
        expect(repo.saveCalls, 1);
        repo.pending!.complete();
      } else {
        await _tap(tester, next);
      }
      await tester.pumpAndSettle();
      expect(find.text('식품 검색'), findsOneWidget);
      expect(find.text('기존 입력 이어가기'), findsNothing);
    }

    await _tap(tester, find.text('완료'));
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await tester.pumpWidget(fixtures.app(const NutritionScreen(), repo,
        search: _LunchFoods(), useDailyNutrition: true));
    await tester.pumpAndSettle();
    final entries = await repo.getEntries('test-user', _date);
    expect(entries.map((row) => row.id).toSet(), hasLength(4));
    expect(entries.map((row) => row.meal).toSet(), {'lunch'});
    expect(entries.map((row) => row.calories), [220, 305, 19, 35]);
    expect(find.textContaining('578 kcal'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the meal menu preserves the selected food and its quantity',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 1120));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = fixtures.MemoryNutrition();
    await tester.pumpWidget(fixtures.app(
        const FoodEntryFormScreen(date: _date, meal: 'lunch'), repo,
        search: _LunchFoods()));
    await tester.pumpAndSettle();
    await _select(tester, _tomato.name);
    await _enterAmount(tester, '75');
    await _tap(tester, find.text('점심'));
    await _tap(tester, find.text('저녁'));
    expect(find.text(_tomato.name), findsOneWidget);
    expect(tester.widget<TextFormField>(find.byKey(_quantity)).controller!.text,
        '75');
    await _tap(tester, find.text('완료'));
    expect(repo.entries.single.meal, 'dinner');
    expect(repo.entries.single.calories, 19);
  });

  testWidgets('edit can move an entry and the three-serving chip gives 30 g',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 1120));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const original = FoodEntry(
        id: 'existing',
        date: _date,
        meal: 'lunch',
        food: _ketchup,
        quantity: 10);
    final repo = fixtures.MemoryNutrition()..entries = [original];
    await tester.pumpWidget(fixtures.app(
        const FoodEntryFormScreen(
            date: _date, meal: 'lunch', initialEntry: original),
        repo));
    await tester.pumpAndSettle();
    await _tap(tester, find.text('점심'));
    await _tap(tester, find.text('저녁'));
    await _tap(tester, find.text('3회'));
    expect(find.text('지방 0.1g'), findsOneWidget);
    expect(find.text('범위 자료 없음'), findsOneWidget);
    await _tap(tester, find.text('식사 기록 저장'));
    expect(repo.entries.single.id, 'existing');
    expect(repo.entries.single.meal, 'dinner');
    expect(repo.entries.single.quantity, 30);
    expect(repo.entries.single.calories, 35);
  });

  testWidgets(
      'identical cards group across pages and preserve selectable codes',
      (tester) async {
    final repo = fixtures.MemoryNutrition();
    await tester.pumpWidget(fixtures.app(
        const FoodEntryFormScreen(date: _date, meal: 'lunch'), repo,
        search: _PorridgePages()));
    await tester.pumpAndSettle();
    expect(find.text('동일 표시 2건'), findsOneWidget);
    expect(find.textContaining('브랜드 공장'), findsOneWidget);
    final more = find.text('검색 결과 더 보기');
    if (more.evaluate().isNotEmpty) await _tap(tester, more);
    expect(find.text('동일 표시 3건'), findsOneWidget);
    await _tap(tester, find.text('동일 표시 3건'));
    final variant =
        find.byKey(const PageStorageKey('food-result-mfds:porridge-3'));
    await _tap(
        tester, find.descendant(of: variant, matching: find.text('이 식품 선택')));
    await _enterAmount(tester, '150');
    await _tap(tester, find.text('완료'));
    expect(repo.entries.single.food.id, 'mfds:porridge-3');
    expect(repo.entries.single.food.unit, 'ml');
    expect(repo.entries.single.calories, 96);
  });

  for (final (width, scale) in [(412.0, 1.0), (320.0, 1.6)]) {
    testWidgets('rice range and ratio fit at width $width and scale $scale',
        (tester) async {
      await tester.binding.setSurfaceSize(Size(width, 760));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(fixtures.app(
          const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(32),
              child: FoodNutrientBreakdown(
                  food: _rice, quantity: 210, calories: 305),
            ),
          ),
          fixtures.MemoryNutrition(),
          scale: TextScaler.linear(scale)));
      await tester.pumpAndSettle();
      final ratio = find.text('약 88%');
      final range = find.text('추정 범위 55.4–83.2g');
      expect(tester.getRect(ratio).right, lessThanOrEqualTo(width - 32));
      expect(tester.getRect(range).right, lessThanOrEqualTo(width - 32));
      expect(tester.getTopLeft(range).dy,
          greaterThan(tester.getTopLeft(ratio).dy));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('tomato macro ratios sum to 100% while intake stays 19 kcal',
      (tester) async {
    await tester.pumpWidget(fixtures.app(
        const Scaffold(
          body: SingleChildScrollView(
            child: FoodNutrientBreakdown(
                food: _tomato, quantity: 75, calories: 19),
          ),
        ),
        fixtures.MemoryNutrition()));
    expect(find.text('먹은 열량 19 kcal'), findsOneWidget);
    for (final ratio in [14, 82, 4]) {
      expect(find.text('약 $ratio%'), findsOneWidget);
    }
  });

  group('legacy daily nutrition', () {
    late MfdsFoodCatalog catalog;
    setUp(() async {
      sqfliteFfiInit();
      final db = await databaseFactoryFfiNoIsolate.openDatabase(
          inMemoryDatabasePath,
          options: OpenDatabaseOptions(singleInstance: false));
      addTearDown(db.close);
      await db.execute(
          'CREATE TABLE foods (code TEXT, basis REAL, unit TEXT, nutrients TEXT)');
      await db.insert('foods', {
        'code': 'breakfast',
        'basis': 100.0,
        'unit': 'g',
        'nutrients': '{"p":50.9,"c":68.91,"f":20.04}',
      });
      await db.insert('foods', {
        'code': 'P123-305020100-0140',
        'basis': 50.0,
        'unit': 'g',
        'nutrients': '{"p":0.5,"f":0.1,"_r":{"kcal":[0.5,1.68],"p":[0.5,1.5]},'
            '"_rs":"대표식품:기타 즉석식품"}',
      });
      catalog = MfdsFoodCatalog(openDatabase: () async => db);
    });

    for (final unit in ['g', 'ml']) {
      testWidgets('legacy edit resolves only matching catalog units ($unit)',
          (tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 1100));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        const saved = FoodNutrients({NutrientId.fat: 0});
        final repo = fixtures.MemoryNutrition()
          ..entries = [
            FoodEntry(
              id: 'legacy-tomato',
              date: _date,
              meal: 'breakfast',
              quantity: 100,
              food: FoodReference(
                id: 'mfds:P123-305020100-0140',
                name: '구버전 방울토마토',
                unit: unit,
                source: '저장 당시 출처',
                basisQuantity: 100,
                basisCalories: 25,
                nutrients: saved,
              ),
            ),
          ];
        await tester.pumpWidget(fixtures.app(const NutritionScreen(), repo,
            catalog: catalog, useDailyNutrition: true));
        await tester.pumpAndSettle();
        final matches = unit == 'g';
        final visible = matches ? findsOneWidget : findsNothing;
        expect(find.text('카탈로그 기준 포함'), matches ? findsWidgets : findsNothing);
        if (matches) await _tap(tester, find.text('추정 범위'));
        expect(find.text('열량 추정 범위 13–42 kcal'), visible);
        final edit = find.text('수정');
        await tester.scrollUntilVisible(edit, 300);
        await _tap(tester, edit);
        expect(find.text('카탈로그 기준 포함'), visible);
        expect(find.text('단백질 1g'), visible);
        expect(find.text('지방 0g'), findsOneWidget);
        expect(find.text('추정 범위 13–42 kcal'), visible);
        expect(find.text('추정에 사용한 식품군 · 대표식품:기타 즉석식품'), visible);
        await _enterAmount(tester, '50');
        expect(find.text('단백질 0.5g'), visible);
        expect(find.text('추정 범위 6–21 kcal'), visible);
        if (!matches) expect(find.text('단백질 정보 없음'), findsOneWidget);
        await _tap(tester, find.text('식사 기록 저장'));
        expect(repo.entries.single.quantity, 50);
        expect(repo.entries.single.food.source, '저장 당시 출처');
        expect(repo.entries.single.food.nutrients, same(saved));
        if (matches && find.text('추정 범위').evaluate().isNotEmpty) {
          await _tap(tester, find.text('추정 범위'));
        }
        expect(find.text('열량 추정 범위 6–21 kcal'), visible);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets(
        'daily charts include legacy breakfast macros and rounded ranges',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const breakfast = FoodEntry(
        id: 'legacy-breakfast',
        date: _date,
        meal: 'breakfast',
        quantity: 100,
        food: FoodReference(
          id: 'mfds:breakfast',
          name: '아침 기록',
          unit: 'g',
          source: '기존 기록',
          basisQuantity: 100,
          basisCalories: 659,
        ),
      );
      const lunch = FoodEntry(
        id: 'lunch',
        date: _date,
        meal: 'lunch',
        quantity: 100,
        food: FoodReference(
          id: 'lunch',
          name: '점심 기록',
          unit: 'g',
          source: '식약처',
          basisQuantity: 100,
          basisCalories: 579,
          nutrients: FoodNutrients(
            {
              NutrientId.protein: 54.63,
              NutrientId.carbs: 81.53,
              NutrientId.fat: 4.35
            },
            {},
            RelativeRange(479.58 / 579, 682.97 / 579),
            {NutrientId.protein: RelativeRange(38.5 / 54.63, 58.56 / 54.63)},
          ),
        ),
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [
          mfdsFoodCatalogProvider.overrideWithValue(catalog),
          diaryClockProvider.overrideWithValue(() => DateTime.parse(_date)),
          foodEntriesProvider.overrideWith((_, __) async => [breakfast, lunch]),
          diaryWeightProvider
              .overrideWith((_, __) async => (kg: 84.0, source: '체성분')),
          energyBudgetProvider.overrideWith((_, __) async => const EnergyBudget(
                date: _date,
                isToday: true,
                settings: EnergyBudgetSettings(),
                intakeKcal: 1238,
                intakeTargetKcal: 2024,
                remainingKcal: 786,
              )),
        ],
        child: MaterialApp(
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
          ]))),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(PieChart), findsNWidgets(5));
      expect(find.text('1,238 kcal'), findsOneWidget);
      expect(find.text('한도 2,024 kcal'), findsOneWidget);
      expect(find.text('남은 786 kcal'), findsOneWidget);
      expect(
          find.bySemanticsLabel(RegExp(
              r'섭취 열량.*한도 2,024 kcal.*61\.2%.*남은 786 kcal.*1,139 kcal에서 1,342 kcal.*56\.3%에서 66\.3%')),
          findsOneWidget);
      expect(find.text('탄수 150.4g · 48%'), findsOneWidget);
      expect(find.text('단백질 105.5g · 34%'), findsOneWidget);
      expect(find.text('지방 24.4g · 18%'), findsOneWidget);
      expect(find.text('단백질 105.5/134.4 g · 79%'), findsOneWidget);
      expect(find.text('추정 범위 1,139–1,342 kcal\n한도 대비 56.3%–66.3%'),
          findsOneWidget);
      final shares = tester.widget<PieChart>(find.descendant(
        of: find.byKey(const ValueKey('meal-energy-shares')),
        matching: find.byType(PieChart),
      ));
      expect(shares.data.sections.map((s) => s.value), [659, 579]);
      for (final meal in ['아침', '점심']) {
        final pie = tester.widget<PieChart>(find.descendant(
          of: find.byKey(ValueKey('meal-macros-$meal')),
          matching: find.byType(PieChart),
        ));
        expect(pie.data.centerSpaceRadius, 0);
        expect(
            pie.data.sections.fold<double>(0, (sum, s) => sum + s.value), 100);
      }
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.textContaining('38.5–58.6g'), findsNothing);
      await _tap(tester, find.text('하루 추정 범위'));
      expect(find.text('열량 추정 범위 1,139–1,342 kcal'), findsOneWidget);
      expect(find.text('비타민·무기질 일부 미제공'), findsOneWidget);
      expect(find.text('탄단지 일부 미제공'), findsNothing);
      expect(find.textContaining('38.5–58.6g'), findsNothing);
      final lunchCard = find.byType(MealRecordCard).last;
      await _tap(
          tester, find.descendant(of: lunchCard, matching: find.text('추정 범위')));
      expect(find.textContaining('38.5–58.6g'), findsOneWidget);
      await _tap(
          tester, find.descendant(of: lunchCard, matching: find.text('범위 접기')));
      expect(find.textContaining('38.5–58.6g'), findsNothing);
      final container = ProviderScope.containerOf(
          tester.element(find.byType(DailyNutritionCard)));
      expect(
          container
              .read(dailyNutritionProvider(_date))
              .requireValue
              .day
              .amount(NutrientId.protein),
          closeTo(105.53, 1e-10));
      expect(breakfast.food.nutrients.isEmpty, isTrue);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets(
      'diet tab distinguishes an empty day from water at the same limit',
      (tester) async {
    final repo = fixtures.MemoryNutrition()..target = 2400;
    await tester.pumpWidget(
        fixtures.app(const NutritionScreen(), repo, useDailyNutrition: true));
    await tester.pumpAndSettle();
    final card = find.byType(EnergyBudgetCard);
    Finder budgetText(String text) =>
        find.descendant(of: card, matching: find.text(text));
    expect(budgetText('식사 미기록'), findsOneWidget);
    expect(budgetText('섭취 한도 2,400 kcal'), findsOneWidget);
    expect(budgetText('남은 칼로리 2,400 kcal'), findsNothing);
    expect(find.text('식사 기록 없음'), findsNothing);
    expect(find.byType(PieChart), findsNothing);

    repo.entries = [
      FoodEntry(
          id: 'water',
          date: _date,
          meal: 'breakfast',
          quantity: 1,
          food: FoodReference.custom(
              name: '물', calories: 0, protein: 0, carbs: 0, fat: 0)),
    ];
    final container = ProviderScope.containerOf(tester.element(card));
    container.read(nutritionRevisionProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(budgetText('식사 미기록'), findsNothing);
    expect(budgetText('섭취 한도 2,400 · 먹은 칼로리 0'), findsOneWidget);
    expect(budgetText('남은 칼로리 2,400 kcal'), findsOneWidget);
    final budget = container.read(energyBudgetProvider(_date)).requireValue;
    expect(budget.intakeEntryCount, 1);
    expect(find.text('식사 기록 없음'), findsNothing);
    expect(find.text('섭취 0.0%'), findsOneWidget);
    expect(find.text('남은 2,400 kcal'), findsOneWidget);
    final intake = tester.widget<PieChart>(find.byType(PieChart));
    expect(intake.data.sections, hasLength(1));
    await tester.scrollUntilVisible(find.text('지방 0g'), 240);
    expect(find.text('지방 0g'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byType(MealRecordCard), matching: find.byType(PieChart)),
        findsNothing);
    expect(find.textContaining('0g ·'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('over-limit chart and protein progress retain actual percentages',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 920));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        dailyNutritionProvider.overrideWith((_, date) async => DailyNutrition(
              date: date,
              proteinTargetGrams: 134.4,
              day: const NutrientTotals(
                calories: 2294,
                caloriesLow: 2100,
                caloriesHigh: 2500,
                entryCount: 1,
                amounts: {
                  NutrientId.protein: 243.5,
                  NutrientId.carbs: 210,
                  NutrientId.fat: 55,
                },
                entriesWithValue: {
                  NutrientId.protein: 1,
                  NutrientId.carbs: 1,
                  NutrientId.fat: 1,
                },
              ),
            )),
        energyBudgetProvider.overrideWith((_, __) async => const EnergyBudget(
              date: _date,
              isToday: false,
              settings: EnergyBudgetSettings(),
              intakeKcal: 2294,
              intakeTargetKcal: 2000,
              remainingKcal: -294,
            )),
      ],
      child: const MaterialApp(
        home: Scaffold(
            body:
                SingleChildScrollView(child: DailyNutritionCard(date: _date))),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('2,294 kcal'), findsOneWidget);
    expect(find.text('한도 2,000 kcal'), findsOneWidget);
    expect(find.text('섭취 114.7%'), findsOneWidget);
    expect(find.text('한도 초과 294 kcal'), findsOneWidget);
    expect(find.text('추정 범위 2,100–2,500 kcal\n한도 대비 105.0%–125.0%'),
        findsOneWidget);
    expect(
        find.bySemanticsLabel(
            RegExp(r'섭취 열량.*한도 초과 294 kcal.*105\.0%에서 125\.0%')),
        findsOneWidget);
    final ring = tester.widget<PieChart>(find.byType(PieChart).first);
    final colors =
        Theme.of(tester.element(find.byType(PieChart).first)).colorScheme;
    expect(
      ring.data.sections.map((section) => (section.value, section.color)),
      [(2000, colors.primary), (294, colors.error), (206, colors.tertiary)],
    );
    expect(find.text('단백질 243.5/134.4 g · 181%'), findsOneWidget);
    final protein = tester.widget<LinearProgressIndicator>(
        find.byWidgetPredicate((widget) =>
            widget is LinearProgressIndicator &&
            widget.semanticsLabel?.startsWith('단백질 목표') == true));
    expect(protein.value, 1);
  });

  testWidgets('아침만 기록하면 하루 100% 대신 확인된 탄단지 구성만 그린다', (tester) async {
    const breakfast = NutrientTotals(
      calories: 334,
      entryCount: 2,
      amounts: {
        NutrientId.carbs: 37.9,
        NutrientId.protein: 26,
        NutrientId.fat: 8
      },
      entriesWithValue: {
        NutrientId.carbs: 2,
        NutrientId.protein: 2,
        NutrientId.fat: 1
      },
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        dailyNutritionProvider.overrideWith((_, date) => DailyNutrition(
              date: date,
              day: breakfast,
              byMeal: const {'breakfast': breakfast},
            )),
        energyBudgetProvider.overrideWith((_, __) => const EnergyBudget(
              date: _date,
              isToday: true,
              settings: EnergyBudgetSettings(),
              intakeTargetKcal: 1788,
            )),
      ],
      child: const MaterialApp(
          home: Scaffold(
        body: SingleChildScrollView(
            child: Column(children: [
          DailyNutritionCard(date: _date),
          MealRecordCard(date: _date, meal: 'breakfast', child: Text('아침 기록')),
        ])),
      )),
    ));
    await tester.pumpAndSettle();
    expect(find.text('아침 · 334 kcal'), findsOneWidget);
    expect(find.text('지방 최소 8g'), findsOneWidget);
    expect(find.text('확인된 탄단지 열량 비율'), findsOneWidget);
    expect(find.byKey(const ValueKey('meal-energy-shares')), findsNothing);
    expect(find.textContaining('100%'), findsNothing);
    expect(find.byType(PieChart), findsNWidgets(2));
    final pie = tester.widget<PieChart>(find.byType(PieChart).last);
    expect(pie.data.sections.map((s) => s.value), [46, 32, 22]);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('일부 기록이 빠져도 확인한 탄단지의 비율을 중복 없이 표시한다', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        dailyNutritionProvider.overrideWith((_, date) => DailyNutrition(
              date: date,
              day: NutrientTotals(
                calories: 200,
                entryCount: 2,
                amounts: const {
                  NutrientId.protein: 15,
                  NutrientId.carbs: 30,
                  NutrientId.fat: 3
                },
                entriesWithValue: {
                  for (final id in NutrientId.values)
                    id: id == NutrientId.fat ? 1 : 2
                },
              ),
            )),
        energyBudgetProvider.overrideWith((_, __) => const EnergyBudget(
              date: _date,
              isToday: true,
              settings: EnergyBudgetSettings(),
            )),
      ],
      child: const MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
        child: DailyNutritionCard(date: _date),
      ))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('탄단지 일부 미제공'), findsOneWidget);
    expect(find.text('비타민·무기질 일부 미제공'), findsNothing);
    expect(find.text('확인량 기준'), findsOneWidget);
    expect(find.text('지방 최소 3g · 13%'), findsOneWidget);
    final macros = tester.widget<PieChart>(find.byType(PieChart).last);
    expect(macros.data.sections.map((s) => s.value), [58, 29, 13]);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  for (final (limit, label, range, difference) in [
    (2000, '한도 2,000 kcal', '\n한도 대비 80.0%–110.0%', '남은 100 kcal'),
    (0, '한도 0 kcal', '', '한도 초과 1,900 kcal'),
    (null, '한도 없음', '', null),
  ]) {
    testWidgets('intake chart handles $label at 320 dp and 1.6x',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          energyBudgetProvider.overrideWith((_, __) => EnergyBudget(
                date: _date,
                isToday: true,
                settings: const EnergyBudgetSettings(),
                intakeTargetKcal: limit,
              )),
        ],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: const Scaffold(
              body: SingleChildScrollView(
                  child: DailyNutritionCharts(
            date: _date,
            totals: NutrientTotals(
                entryCount: 1,
                calories: 1900,
                caloriesLow: 1600,
                caloriesHigh: 2200),
          ))),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text(label), findsOneWidget);
      expect(find.text('추정 범위 1,600–2,200 kcal$range'), findsOneWidget);
      final labelFinder = find.bySemanticsLabel(RegExp('섭취 열량.*$label'));
      expect(labelFinder, findsOneWidget);
      final announcement = tester.getSemantics(labelFinder).label;
      expect(announcement, contains('1,600 kcal에서 2,200 kcal'));
      final ring = tester.widget<PieChart>(find.byType(PieChart).first);
      if (limit == 2000) {
        expect(announcement, contains('80.0%에서 110.0%'));
        final colors =
            Theme.of(tester.element(find.byType(PieChart).first)).colorScheme;
        expect(
          ring.data.sections.map((section) => (section.value, section.color)),
          [
            (1900, colors.primary),
            (100, colors.outlineVariant),
            (200, colors.tertiary)
          ],
        );
        expect(find.textContaining('한도 초과'), findsNothing);
      } else {
        expect(announcement, isNot(contains('%')));
        expect(ring.data.sections, hasLength(1));
      }
      if (difference != null) expect(find.text(difference), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
