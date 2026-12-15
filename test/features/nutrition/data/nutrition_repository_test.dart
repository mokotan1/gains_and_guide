import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/energy_budget.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_search_filter.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const reference = FoodReference(
    id: 'rice',
    name: '현미밥',
    unit: 'g',
    source: '국가표준식품성분표',
    basisQuantity: 100,
    basisCalories: 150,
    manufacturer: '제조사',
    sourceDate: '2026-11-01');
FoodEntry entry(String id,
        {String date = '2026-12-03',
        double quantity = 100,
        String meal = 'lunch',
        FoodReference food = reference}) =>
    FoodEntry(id: id, date: date, meal: meal, food: food, quantity: quantity);

void main() {
  late DatabaseHelper helper;
  late NutritionRepository repository;
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    repository = NutritionRepository(helper);
  });
  tearDown(() async => (await helper.database).close());

  test('촬영한 제품은 사용자별로 최근 확인된 성분만 재사용한다', () async {
    for (final (id, kcal) in [('1', 11.0), ('2', 12.0)]) {
      await repository.saveEntry(
          'a',
          entry(id,
              food: FoodReference(
                  id: 'label:$id',
                  name: '테스트',
                  unit: 'g',
                  source: FoodReference.labelSource,
                  basisQuantity: 100,
                  basisCalories: kcal)));
    }
    await repository.saveEntry('a', entry('other'));
    expect((await repository.recentLabels('a')).single.basisCalories, 12);
    expect(await repository.recentLabels('b'), isEmpty);
  });

  test('새 설치는 자동 한도 기본값을 사용하며 고정 목표와 식단 기록은 비어 있다', () async {
    expect(await (await helper.database).getVersion(), 31);
    final settings = await repository.getEnergyBudgetSettings('a');
    expect(settings.mode, IntakeTargetMode.expenditureMinusDeficit);
    expect(settings.fixedTargetKcal, isNull);
    expect(settings.deficitKcal, 300);
    expect(settings.baselineActivityFactor, 1.3);
    expect(await repository.getDailyCalorieTarget('a'), isNull);
    expect(await repository.getEntries('a', '2026-12-03'), isEmpty);
    expect(await repository.getFavoriteFoods('a'), isEmpty);
    expect(await repository.getRecordedDates('a', '2026-12-01', '2026-12-31'),
        isEmpty);
  });

  test('v23 식단을 보존하며 즐겨찾기는 중복 없이 계정별로 재시작 후 복원한다', () async {
    final directory = await Directory.systemTemp.createTemp('food-favorites-');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/nutrition.db';
    final initial = await DatabaseHelper.openForTesting(path);
    final old = await initial.database;
    final oldRepo = NutritionRepository(initial);
    await oldRepo.saveEntry('a', entry('previous'));
    await oldRepo.setDailyCalorieTarget('a', 1850);
    await oldRepo.setDailyCalorieTarget('b', 2100);
    for (final column in [
      'target_mode',
      'deficit_kcal',
      'baseline_activity_factor',
    ]) {
      await old.execute('ALTER TABLE nutrition_settings DROP COLUMN $column');
    }
    await old.execute('DROP TABLE favorite_foods');
    await old.setVersion(23);
    await old.close();

    const product = FoodReference(
      id: 'mfds:favorite',
      name: '테스트 도시락',
      unit: 'g',
      source: '식약처',
      basisQuantity: 100,
      basisCalories: 150,
      manufacturer: '제조사',
      sourceDate: '2026-11-25',
      serving: FoodServing(
          quantity: 210,
          description: '210g',
          source: FoodServing.catalogSource),
      groups: {FoodGroup.packaged, FoodGroup.delivery},
      stores: {ConvenienceStore.gs25},
    );
    final migrated = await DatabaseHelper.openForTesting(path);
    final repo = NutritionRepository(migrated);
    final migratedDb = await migrated.database;
    try {
      expect(await migratedDb.getVersion(), 31);
      expect((await repo.getEntries('a', '2026-12-03')).single.id, 'previous');
      expect(await repo.getDailyCalorieTarget('a'), 1850);
      expect(await repo.getDailyCalorieTarget('b'), 2100);
      final settings = await repo.getEnergyBudgetSettings('a');
      expect(settings.fixedTargetKcal, 1850);
      expect(settings.mode, IntakeTargetMode.expenditureMinusDeficit);
      expect(settings.deficitKcal, 300);
      expect(settings.baselineActivityFactor, 1.3);
      expect(await repo.getFavoriteFoods('a'), isEmpty);
      await repo.setFavoriteFood('a', product, true);
      await repo.setFavoriteFood('a', product, true);
      expect(await repo.getFavoriteFoods('b'), isEmpty);
      await repo.setFavoriteFood('b', product, true);
    } finally {
      await migratedDb.close();
    }

    final reopened = await DatabaseHelper.openForTesting(path);
    addTearDown((await reopened.database).close);
    final restarted = NutritionRepository(reopened);
    expect(await restarted.getDailyCalorieTarget('a'), 1850);
    expect(await restarted.getDailyCalorieTarget('b'), 2100);
    final favorite = (await restarted.getFavoriteFoods('a')).single;
    expect(favorite.servingCalories, 315);
    expect(favorite.serving!.source, FoodServing.catalogSource);
    expect(favorite.sourceDate, product.sourceDate);
    expect(favorite.manufacturer, product.manufacturer);
    expect(favorite.groups, product.groups);
    expect(favorite.stores, product.stores);
    await restarted.setFavoriteFood('a', product, false);
    await restarted.setFavoriteFood('a', product, false);
    expect(await restarted.getFavoriteFoods('a'), isEmpty);
    expect((await restarted.getFavoriteFoods('b')).single.id, product.id);
  });

  test('공식 1회 참고량을 저장 후 복원해도 영양 기준량과 열량은 보존한다', () async {
    const portionFood = FoodReference(
        id: 'rice',
        name: '밥',
        unit: 'g',
        source: '식약처',
        basisQuantity: 100,
        basisCalories: 150,
        serving: FoodServing(
            quantity: 210,
            description: '1공기(210g)',
            source: 'DISH_ONE_SERVING'));
    await repository.saveEntry(
        'a', entry('portion', food: portionFood, quantity: 105));
    final saved = (await repository.getEntries('a', '2026-12-03')).single;
    expect(saved.food.serving!.quantity, 210);
    expect(saved.food.serving!.description, '1공기(210g)');
    expect(saved.food.serving!.source, 'DISH_ONE_SERVING');
    expect(saved.food.basisQuantity, 100);
    expect(saved.calories, 158);
    expect(await repository.getLatestUserServing('a', 'rice', 'g'), isNull);
  });

  test('내 1회량은 같은 사용자와 식품, 단위의 최근 기록에서만 기억한다', () async {
    FoodReference custom(double amount, {String unit = 'g'}) => FoodReference(
        id: 'rice',
        name: '밥',
        unit: unit,
        source: '식약처',
        basisQuantity: 100,
        basisCalories: 150,
        serving: FoodServing(
            quantity: amount, description: '$amount $unit', source: 'user'));
    await repository.saveEntry(
        'a', entry('old', date: '2026-12-01', food: custom(200)));
    await repository.saveEntry('a', entry('new', food: custom(250)));
    await repository.saveEntry(
        'b', entry('other-user', date: '2026-12-04', food: custom(500)));
    await repository.saveEntry('a',
        entry('other-unit', date: '2026-12-04', food: custom(400, unit: 'ml')));
    expect((await repository.getLatestUserServing('a', 'rice', 'g'))!.quantity,
        250);
    expect(await repository.getLatestUserServing('a', 'unknown', 'g'), isNull);
    expect(await repository.getLatestUserServing('c', 'rice', 'g'), isNull);
    final saved = (await repository.getEntries('a', '2026-12-03')).single;
    expect(saved.food.serving!.isUserDefined, isTrue);
    expect(saved.food.source, '식약처');
  });

  test('없는 또는 손상된 선택 1회량 정보는 기존 식사 기록을 숨기지 않는다', () async {
    await repository.saveEntry('a', entry('legacy', quantity: 120));
    final db = await helper.database;
    for (final value in [
      null,
      '{broken',
      '{"quantity":0,"description":"0g","source":"user"}'
    ]) {
      await db.update('food_entries', {'food_serving_json': value});
      final saved = (await repository.getEntries('a', '2026-12-03')).single;
      expect(saved.food.serving, isNull);
      expect(saved.calories, 180);
    }
  });

  test('같은 ID의 재시도/수정은 다른 사용자와 다른 날짜 기록을 보존한다', () async {
    await repository.saveEntry('a', entry('same'));
    await repository.saveEntry('a', entry('other', date: '2026-12-02'));
    await repository.saveEntry('b', entry('same', quantity: 200));
    await repository.saveEntry('a', entry('same', quantity: 50));
    await repository.saveEntry('a', entry('same', quantity: 50));
    expect(
        (await repository.getEntries('a', '2026-12-03')).single.calories, 75);
    expect(
        (await repository.getEntries('b', '2026-12-03')).single.calories, 300);
    expect((await repository.getEntries('a', '2026-12-02')).single.id, 'other');
    expect(await repository.getRecordedDates('a', '2026-12-02', '2026-12-03'),
        {'2026-12-02', '2026-12-03'});
    await repository.deleteEntry('a', 'same');
    expect(await repository.getEntries('a', '2026-12-03'), isEmpty);
    expect((await repository.getEntries('b', '2026-12-03')).single.id, 'same');
    expect(await repository.getRecordedDates('a', '2026-12-03', '2026-12-31'),
        isEmpty);
  });

  test('목표는 사용자별 수동 설정/해제되며 잘못된 목표는 덮어쓰지 않는다', () async {
    await repository.setDailyCalorieTarget('a', 1850);
    await repository.setDailyCalorieTarget('b', 2500);
    await expectLater(
        repository.setDailyCalorieTarget('a', 0), throwsArgumentError);
    expect(await repository.getDailyCalorieTarget('a'), 1850);
    await repository.setDailyCalorieTarget('a', null);
    expect(await repository.getDailyCalorieTarget('a'), isNull);
    expect(await repository.getDailyCalorieTarget('b'), 2500);
  });

  test('저장 실패는 기존 기록을 되돌리고 재시도는 한 행만 수정한다', () async {
    await repository.saveEntry('a', entry('same'));
    final db = await helper.database;
    await db.execute('''
      CREATE TRIGGER reject_food_update BEFORE UPDATE ON food_entries
      BEGIN SELECT RAISE(ABORT, 'test failure'); END
    ''');
    await expectLater(repository.saveEntry('a', entry('same', quantity: 200)),
        throwsA(isA<DatabaseException>()));
    expect(
        (await repository.getEntries('a', '2026-12-03')).single.quantity, 100);
    await db.execute('DROP TRIGGER reject_food_update');
    await repository.saveEntry('a', entry('same', quantity: 200));
    expect(
        (await repository.getEntries('a', '2026-12-03')).single.quantity, 200);
  });

  test('입력 검증 실패는 기존 데이터를 보존한다', () async {
    await repository.saveEntry('a', entry('same'));
    await expectLater(
        repository.saveEntry('a', entry('same', date: '2026-02-30')),
        throwsArgumentError);
    await expectLater(
        repository.saveEntry('a', entry('same', quantity: double.nan)),
        throwsArgumentError);
    await expectLater(repository.saveEntry('a', entry('same', meal: 'invalid')),
        throwsArgumentError);
    await expectLater(
        repository.getEntries('a', '2026-1-01'), throwsArgumentError);
    await expectLater(
        repository.getRecordedDates('a', '2026-12-02', '2026-12-01'),
        throwsArgumentError);
    expect(
        (await repository.getEntries('a', '2026-12-03')).single.quantity, 100);
  });

  test('재시작해도 음식 기준량/출처 스냅샷과 목표가 보존된다', () async {
    final directory =
        await Directory.systemTemp.createTemp('nutrition_snapshot_');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/nutrition.db';
    final initialHelper = await DatabaseHelper.openForTesting(path);
    final initial = NutritionRepository(initialHelper);
    await initial.saveEntry('a', entry('saved', quantity: 125));
    await initial.setDailyCalorieTarget('a', 1900);
    await (await initialHelper.database).close();
    final restartedHelper = await DatabaseHelper.openForTesting(path);
    addTearDown(() async => (await restartedHelper.database).close());
    final restarted = NutritionRepository(restartedHelper);
    final saved = (await restarted.getEntries('a', '2026-12-03')).single;
    expect(saved.calories, 188);
    expect(saved.food.basisQuantity, 100);
    expect(saved.food.basisCalories, 150);
    expect(saved.food.name, reference.name);
    expect(saved.food.manufacturer, reference.manufacturer);
    expect(saved.food.source, reference.source);
    expect(saved.food.sourceDate, reference.sourceDate);
    expect(await restarted.getDailyCalorieTarget('a'), 1900);
  });

  test('v18에서 v30으로 업그레이드해도 기존 운동 기록은 보존한다', () async {
    final directory =
        await Directory.systemTemp.createTemp('nutrition_migration_');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/old.db';
    final old = await openDatabase(path, version: 18, onCreate: (db, _) async {
      await db.execute(
          'CREATE TABLE workout_history (id INTEGER PRIMARY KEY, name TEXT)');
      await db.insert('workout_history', {'id': 1, 'name': '기존 스쿼트'});
    });
    await old.close();
    final migrated = await DatabaseHelper.openForTesting(path);
    final db = await migrated.database;
    addTearDown(db.close);
    expect(await db.getVersion(), 31);
    expect((await db.query('workout_history')).single['name'], '기존 스쿼트');
    final repo = NutritionRepository(migrated);
    expect(await repo.getDailyCalorieTarget('a'), isNull);
    await repo.saveEntry('a', entry('new'));
    expect((await repo.getEntries('a', '2026-12-03')).single.calories, 150);
  });

  test('custom food round-trips through entries and favorites per serving',
      () async {
    final food = FoodReference.custom(
        name: ' 샌드위치 ', calories: 230, protein: 12, carbs: 20, sodium: 0);
    await repository.saveEntry('a', entry('custom', food: food, quantity: 1.5));
    await repository.setFavoriteFood('a', food, true);

    final saved = (await repository.getEntries('a', '2026-12-03')).single;
    expect(saved.calories, 345);
    expect(saved.nutrientAmount(NutrientId.protein), 18);
    expect(saved.nutrientAmount(NutrientId.fat), isNull);
    final favorite = (await repository.getFavoriteFoods('a')).single;
    for (final restored in [saved.food, favorite]) {
      expect(restored.id, food.id);
      expect(restored.name, '샌드위치');
      expect(restored.source, 'user_custom');
      expect(restored.unit, '회');
      expect(restored.basisQuantity, 1);
      expect(restored.serving!.quantity, 1);
      expect(restored.serving!.isUserDefined, isTrue);
      expect(restored.nutrients.toJson(), {'p': 12, 'c': 20, 'na': 0});
    }
  });

  test('food history and favorites retain estimate and range metadata',
      () async {
    final nutrients = FoodNutrients.fromJson({
      'p': 3,
      'na': 0,
      '_e': {
        'ca': [20, 7, 42, 24, '대표식품:현미밥', 'm']
      },
      '_r': {
        'kcal': [0.8, 1.2],
        'p': [0.9, 1.1]
      },
      '_rs': '대표식품:현미밥',
    });
    final food = reference.withNutrients(nutrients);
    await repository.saveEntry(
        'a', entry('estimate', food: food, quantity: 150));
    await repository.setFavoriteFood('a', food, true);

    final saved = (await repository.getEntries('a', '2026-12-03')).single;
    final favorite = (await repository.getFavoriteFoods('a')).single;
    expect(saved.food.nutrients.toJson(), nutrients.toJson());
    expect(favorite.nutrients.toJson(), nutrients.toJson());
    expect(saved.nutrientAmount(NutrientId.calcium), isNull);
    expect(saved.nutrientEstimate(NutrientId.calcium)?.value, 30);
  });

  test('damaged nutrient JSON preserves the food and its calories', () async {
    await repository.saveEntry('a', entry('damaged', quantity: 120));
    final db = await helper.database;
    await db.update('food_entries', {'nutrients_json': '{broken'});

    final saved = (await repository.getEntries('a', '2026-12-03')).single;
    expect(saved.food.nutrients.isEmpty, isTrue);
    expect(saved.calories, 180);
  });
}
