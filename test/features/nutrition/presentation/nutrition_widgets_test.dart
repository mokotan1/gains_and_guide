import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/config/app_config.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/domain/repositories/body_profile_repository.dart';
import 'package:gains_and_guide/core/network/api_client.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrient_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/data/food_search_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/mfds_food_catalog.dart';
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/energy_budget.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_search_filter.dart';
import 'package:gains_and_guide/features/nutrition/presentation/calorie_summary_card.dart';
import 'package:gains_and_guide/features/nutrition/presentation/daily_nutrition_card.dart';
import 'package:gains_and_guide/core/presentation/app_card.dart';
import 'package:gains_and_guide/features/nutrition/presentation/energy_budget_card.dart';
import 'package:gains_and_guide/features/nutrition/presentation/food_entry_form_screen.dart';
import 'package:gains_and_guide/features/nutrition/presentation/nutrient_breakdown_widgets.dart';
import 'package:gains_and_guide/features/nutrition/presentation/nutrition_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const food = FoodReference(
    id: 'real-id',
    name: '테스트 제품',
    unit: 'ml',
    source: '식약처 식품영양성분DB',
    basisQuantity: 330,
    basisCalories: 198,
    manufacturer: '기록 제조사',
    sourceDate: '2026-12-01');
const entry = FoodEntry(
    id: 'entry-1',
    date: '2026-12-03',
    meal: 'breakfast',
    food: food,
    quantity: 165);

class MemoryNutrition implements NutritionRepository {
  final favorites = <(String, String), FoodReference>{};
  List<FoodEntry> entries = [];
  int? target;
  int saveCalls = 0;
  final saved = <FoodEntry>[];
  Completer<void>? pending;
  Completer<FoodServing?>? pendingServing;
  bool failSave = false;
  bool failEntries = false;
  bool failSettings = false;
  @override
  Future<List<FoodReference>> getFavoriteFoods(String userId) async => [
        for (final saved in favorites.entries)
          if (saved.key.$1 == userId) saved.value,
      ];

  @override
  Future<void> setFavoriteFood(
      String userId, FoodReference food, bool favorite) async {
    final key = (userId, food.id);
    if (favorite) {
      favorites[key] = food;
    } else {
      favorites.remove(key);
    }
  }

  @override
  Future<List<FoodEntry>> getEntries(String userId, String date) async {
    if (failEntries) throw StateError('entries offline');
    return entries.where((e) => e.date == date).toList();
  }

  @override
  Future<EnergyBudgetSettings> getEnergyBudgetSettings(String userId) async {
    if (failSettings) throw StateError('settings offline');
    return EnergyBudgetSettings(
        mode: IntakeTargetMode.fixed, fixedTargetKcal: target);
  }

  @override
  Future<void> saveEntry(String userId, FoodEntry value) async {
    saveCalls++;
    saved.add(value);
    if (pending != null) await pending!.future;
    if (failSave) throw StateError('offline');
    entries = [...entries.where((e) => e.id != value.id), value];
  }

  @override
  Future<void> deleteEntry(String userId, String id) async {
    entries.removeWhere((e) => e.id == id);
  }

  @override
  Future<FoodServing?> getLatestUserServing(
      String userId, String foodId, String unit) async {
    if (pendingServing != null) return pendingServing!.future;
    for (final entry in entries.reversed) {
      if (entry.food.id == foodId &&
          entry.food.unit == unit &&
          (entry.food.serving?.isUserDefined ?? false)) {
        return entry.food.serving;
      }
    }
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class SearchFoods implements FoodSearchRepository {
  final bool fail;
  final List<FoodReference> foods;
  SearchFoods({this.fail = false, this.foods = const [food]});
  @override
  Future<List<FoodReference>> search(String query) async {
    if (fail) throw StateError('not configured');
    return foods;
  }

  @override
  Future<FoodSearchPage> searchPage(String query,
          {int page = 1,
          FoodSearchSource? source,
          FoodSearchFilter filter = const FoodSearchFilter()}) async =>
      (
        items: query.isEmpty ? <FoodReference>[] : await search(query),
        query: query,
        source: FoodSearchSource.live,
        nextPage: null,
        total: null,
      );
}

class PagedSearchFoods extends SearchFoods {
  final requested = <(String, int)>[];
  final sources = <FoodSearchSource?>[];

  @override
  Future<FoodSearchPage> searchPage(String query,
      {int page = 1,
      FoodSearchSource? source,
      FoodSearchFilter filter = const FoodSearchFilter()}) async {
    if (query.isEmpty) {
      return (
        items: <FoodReference>[],
        query: query,
        source: FoodSearchSource.catalog,
        nextPage: null,
        total: null
      );
    }
    requested.add((query, page));
    sources.add(source);
    if (page == 2 && requested.length == 2) throw StateError('interrupted');
    return (
      items: page == 1
          ? [food]
          : [
              food,
              const FoodReference(
                  id: 'mfds:second-size',
                  name: '두 번째 포장 용량',
                  unit: 'g',
                  basisQuantity: 150,
                  basisCalories: 170,
                  source: '식약처'),
            ],
      query: '닭가슴살',
      source: FoodSearchSource.live,
      nextPage: page == 1 ? 2 : null,
      total: null,
    );
  }
}

class FilteredSearchFoods extends SearchFoods {
  static const pizza = FoodReference(
    id: 'mfds:pizza',
    name: '피자 밀키트',
    unit: 'g',
    source: '식약처',
    basisQuantity: 100,
    basisCalories: 249,
    groups: {FoodGroup.delivery, FoodGroup.packaged},
    stores: {ConvenienceStore.gs25},
    serving: FoodServing(
        quantity: 150,
        description: '피자 1회 섭취참고량',
        source: FoodServing.catalogSource),
  );

  final requests = <(String, FoodGroup?, ConvenienceStore?)>[];

  @override
  Future<FoodSearchPage> searchPage(String query,
      {int page = 1,
      FoodSearchSource? source,
      FoodSearchFilter filter = const FoodSearchFilter()}) async {
    requests.add((query, filter.group, filter.store));
    return (
      items: [
        if (query.isNotEmpty &&
            (filter.group == null || pizza.groups.contains(filter.group)) &&
            (filter.store == null || pizza.stores.contains(filter.store)))
          pizza,
      ],
      query: query,
      source: FoodSearchSource.catalog,
      nextPage: null,
      total: null,
    );
  }
}

class ScrollingSearchFoods extends SearchFoods {
  final requested = <int>[];

  @override
  Future<FoodSearchPage> searchPage(String query,
      {int page = 1,
      FoodSearchSource? source,
      FoodSearchFilter filter = const FoodSearchFilter()}) async {
    if (query.isEmpty) {
      return (
        items: <FoodReference>[],
        query: query,
        source: FoodSearchSource.catalog,
        nextPage: null,
        total: 0
      );
    }
    requested.add(page);
    return (
      items: [
        for (var index = page == 1 ? 1 : 31;
            index <= (page == 1 ? 30 : 31);
            index++)
          FoodReference(
              id: 'scroll-$index',
              name: '검색 식품 $index',
              unit: 'g',
              source: '식약처',
              basisQuantity: 100,
              basisCalories: 200,
              serving: const FoodServing(
                  quantity: 150,
                  description: '150 g',
                  source: FoodServing.catalogSource)),
      ],
      query: query,
      source: FoodSearchSource.catalog,
      nextPage: page == 1 ? 2 : null,
      total: page == 1 ? 31 : null,
    );
  }
}

class _EmptyBodyProfile extends Fake implements BodyProfileRepository {
  @override
  Future<Map<String, dynamic>?> getProfile() async => null;
}

Widget app(Widget child, NutritionRepository repo,
        {FoodSearchRepository? search,
        MfdsFoodCatalog? catalog,
        bool useDailyNutrition = false,
        TextScaler? scale,
        String userId = 'test-user'}) =>
    ProviderScope(
      overrides: [
        userIdentityProvider.overrideWithValue(TokenUserIdentity(userId)),
        nutritionRepositoryProvider.overrideWithValue(repo),
        foodSearchRepositoryProvider.overrideWithValue(search ?? SearchFoods()),
        if (catalog != null) mfdsFoodCatalogProvider.overrideWithValue(catalog),
        if (useDailyNutrition)
          bodyProfileRepositoryProvider.overrideWithValue(_EmptyBodyProfile())
        else
          dailyNutritionProvider.overrideWith((ref, date) async =>
              DailyNutrition(date: date, day: const NutrientTotals())),
        onboardingProfileProvider.overrideWith((ref) async => null),
        selectedDiaryDateProvider.overrideWith((ref) => DateTime(2026, 12, 3)),
        bodyCompositionProvider.overrideWith((ref, date) => null),
        recordedActivityEnergyProvider.overrideWith((ref, date) => const (
              workoutKcal: null,
              walkingKcal: null,
              localWorkoutKcal: null,
              addLocalWorkoutToDeviceActive: false,
              app: AppWorkoutEnergy(),
              duplicateExcludedKcal: 0.0,
              weightNote: null,
            )),
        dayHealthProvider.overrideWith((ref, date) => (
              DiaryEnergyWindow.forDate(DateTime.parse(date),
                  now: DateTime(2026, 12, 5)),
              const DiaryHealthDay(status: DiaryHealthStatus.unsupported),
            )),
      ],
      child: MaterialApp(
          theme: AppTheme.lightTheme,
          builder: scale == null
              ? null
              : (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: scale),
                  child: child!),
          home: child),
    );

Future<void> selectFirstFoodResult(WidgetTester tester) async {
  final first = find.byType(ExpansionTile).first;
  await tester.ensureVisible(first);
  final select = find.descendant(of: first, matching: find.text('이 식품 선택'));
  if (select.evaluate().isEmpty) {
    await tester.tap(first);
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(select);
  await tester.pumpAndSettle();
  await tester.tap(select);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('412px 기본 글자에서 먹은 칼로리와 섭취 한도를 나란히 보여 준다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app(
        const Scaffold(body: CalorieSummaryCard(date: '2026-12-03')),
        MemoryNutrition()
          ..entries = [entry]
          ..target = 2200));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('먹은 칼로리')).dy,
        tester.getTopLeft(find.text('섭취 한도')).dy);
    expect(tester.getTopLeft(find.text('먹은 칼로리')).dx,
        lessThan(tester.getTopLeft(find.text('섭취 한도')).dx));
    expect(tester.takeException(), isNull);
  });

  Future<void> large(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  const form = FoodEntryFormScreen(
      date: '2026-12-03', meal: 'breakfast', initialEntry: entry);

  Future<void> reveal(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 220,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
  }

  group('SQLite catalog integration', () {
    const date = '2026-12-03';
    const userId = 'catalog-test-user';
    const cheeseNutrients = {
      'p': 8,
      '_e': {
        'ca': [50, 20, 120, 24, '대표식품:치즈', 'm'],
      },
      '_r': {
        'kcal': [.75, 1.25],
      },
      '_rs': '대표식품:치즈',
    };
    late DatabaseHelper database;
    late Database catalogDatabase;
    late MfdsFoodCatalog catalog;
    late FoodSearchRepository search;

    setUp(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfiNoIsolate;
      catalogDatabase = await databaseFactory.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      addTearDown(catalogDatabase.close);
      final api = ApiClient(
        const AppConfig(
          apiBaseUrl: 'https://example.test',
          defaultTimeout: Duration(seconds: 1),
          supabaseUrl: '',
          supabaseAnonKey: '',
        ),
        httpClient: MockClient((request) async {
          final query = request.url.queryParameters['q'];
          final (code, energy, nutrients) = switch (query) {
            '실시간대조' => ('test-cheese', 100, {'p': 6}),
            '실시간신규' => (
                'live-only',
                60,
                {
                  '_e': {
                    'ca': [10, 5, 20, 12, '소분류:유가공품', 'l'],
                  },
                  '_r': {
                    'kcal': [.8, 1.2],
                  },
                  '_rs': '소분류:유가공품',
                }
              ),
            _ => fail('Unexpected live search: $query'),
          };
          return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'mfds:$code',
                  'name': query,
                  'source': '식약처',
                  'basisQuantity': 50,
                  'basisCalories': energy,
                  'unit': 'g',
                  'nutrients': nutrients,
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(api.dispose);
      catalog = MfdsFoodCatalog(openDatabase: () async => catalogDatabase);
      search = FoodSearchRepository(api, catalog: catalog);
      await catalogDatabase.execute('''
        CREATE TABLE catalog_foods (
          code TEXT, name TEXT, search_name TEXT, search_alias TEXT,
          groups INTEGER, stores INTEGER, basis REAL, unit TEXT, kcal REAL,
          portion REAL, evidence TEXT, manufacturer TEXT, source_date TEXT,
          nutrient_id INTEGER
        )
      ''');
      await catalogDatabase.execute('''
        CREATE TABLE catalog_nutrients (id INTEGER PRIMARY KEY, nutrients TEXT)
      ''');
      await catalogDatabase.execute('''
        CREATE VIEW foods AS
        SELECT f.rowid AS rowid, f.*, n.nutrients
        FROM catalog_foods f LEFT JOIN catalog_nutrients n ON n.id = f.nutrient_id
      ''');
      await catalogDatabase.insert('catalog_nutrients', {
        'id': 1,
        'nutrients': '{"p":8,"c":24}',
      });
      await catalogDatabase.insert('catalog_foods', {
        'code': 'test-rice',
        'name': '현미밥',
        'search_name': '현미밥',
        'groups': 1,
        'stores': 0,
        'basis': 100,
        'unit': 'g',
        'kcal': 160,
        'portion': 150,
        'evidence': '한 공기',
        'nutrient_id': 1,
      });
      await catalogDatabase.insert('catalog_nutrients', {
        'id': 2,
        'nutrients': jsonEncode(cheeseNutrients),
      });
      await catalogDatabase.insert('catalog_foods', {
        'code': 'test-cheese',
        'name': '치즈',
        'search_name': '치즈',
        'groups': 4,
        'stores': 0,
        'basis': 100,
        'unit': 'g',
        'kcal': 160,
        'nutrient_id': 2,
      });
      database = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
      addTearDown((await database.database).close);
    });

    testWidgets('검색한 식품의 섭취량을 저장하면 영양 요약과 섭취 열량이 갱신된다', (tester) async {
      await large(tester);
      final repo = NutritionRepository(database);
      await tester.pumpWidget(app(
        const NutritionScreen(),
        repo,
        search: search,
        catalog: catalog,
        useDailyNutrition: true,
        userId: userId,
      ));
      await tester.pumpAndSettle();
      final budget = find.byType(EnergyBudgetCard);
      final summary = find.byType(DailyNutritionCard);
      final steps = find.text('하루 걸음');
      final body = find.text('기초대사량');
      expect(tester.getBottomLeft(budget).dy,
          lessThan(tester.getTopLeft(summary).dy));
      expect(steps, findsNothing);
      expect(body, findsNothing);
      expect(find.text('식사 미기록'), findsOneWidget);

      await tester.tap(find.text('식사 추가'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('점심').last);
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('food-search-query')), '현미');
      await tester.pumpAndSettle(const Duration(milliseconds: 350));
      expect(find.byKey(const PageStorageKey('food-result-mfds:test-rice')),
          findsOneWidget);
      await selectFirstFoodResult(tester);
      await tester.enterText(
          find.byKey(const ValueKey('food-quantity')), '225');
      await tester.pumpAndSettle();
      expect(find.text('먹은 열량 360 kcal'), findsOneWidget);
      expect(find.text('단백질 18g'), findsOneWidget);
      expect(find.text('탄수 54g'), findsOneWidget);
      expect(find.textContaining('탄단지 정보가 일부 없어'), findsOneWidget);
      expect(find.text('지방 정보 없음'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('food-save-and-finish')));
      await tester.pumpAndSettle();

      expect(find.byType(FoodEntryFormScreen), findsNothing);
      expect(find.text('먹은 칼로리 360 kcal'), findsOneWidget);
      expect(find.text('360 kcal'), findsWidgets);
      expect(find.text('단백질 18g'), findsWidgets);
      expect(find.text('탄수 54g'), findsWidgets);
      expect(find.text('지방 정보 없음'), findsWidgets);
      expect(find.text('점심 · 360 kcal'), findsOneWidget);
      final saved = (await repo.getEntries(userId, date)).single;
      expect(saved.food.id, 'mfds:test-rice');
      expect(saved.food.basisQuantity, 100);
      expect(saved.food.nutrients.toJson(), {'p': 8, 'c': 24});
      expect(saved.quantity, 225);
      expect(saved.calories, 360);
    });

    testWidgets('catalog and live estimates reach the amount form and diary',
        (tester) async {
      await large(tester);
      final repo = NutritionRepository(database);
      await tester.pumpWidget(app(
        const NutritionScreen(),
        repo,
        search: search,
        catalog: catalog,
        useDailyNutrition: true,
        userId: userId,
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('식사 추가'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('점심').last);
      await tester.pumpAndSettle();

      final calciumRow = find.byWidgetPredicate((widget) =>
          widget is NutrientAmountRow && widget.id == NutrientId.calcium);
      Finder calciumText(String text) =>
          find.descendant(of: calciumRow, matching: find.text(text));
      Future<void> selectFood(String query, String code) async {
        await tester.enterText(
            find.byKey(const ValueKey('food-search-query')), query);
        await tester.pumpAndSettle(const Duration(milliseconds: 350));
        expect(find.byKey(PageStorageKey('food-result-mfds:$code')),
            findsOneWidget);
        await selectFirstFoodResult(tester);
        await tester.enterText(
            find.byKey(const ValueKey('food-quantity')), '200');
        await tester.pumpAndSettle();
        if (calciumRow.evaluate().isEmpty) {
          await tester.tap(find.text('무기질'));
          await tester.pumpAndSettle();
        }
        expect(calciumText('카테고리 추정'), findsOneWidget);
      }

      await selectFood('실시간대조', 'test-cheese');
      expect(calciumText('≈ 40–240mg'), findsOneWidget);
      expect(find.text('먹은 열량 400 kcal'), findsOneWidget);
      expect(find.text('추정 범위 300–500 kcal'), findsOneWidget);
      expect(find.textContaining('단백질 24g'), findsOneWidget);
      await tester.tap(find.text('변경'));
      await tester.pumpAndSettle();

      await selectFood('실시간신규', 'live-only');
      expect(calciumText('≈ 20–80mg'), findsOneWidget);
      expect(find.text('먹은 열량 240 kcal'), findsOneWidget);
      expect(find.text('추정 범위 192–288 kcal'), findsOneWidget);
      await tester.tap(find.text('변경'));
      await tester.pumpAndSettle();

      await selectFood('치즈', 'test-cheese');
      expect(calciumText('≈ 40–240mg'), findsOneWidget);
      expect(find.text('먹은 열량 320 kcal'), findsOneWidget);
      expect(find.text('추정 범위 240–400 kcal'), findsOneWidget);
      final save = find.byKey(const ValueKey('food-save-and-finish'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.byType(FoodEntryFormScreen), findsNothing);

      final db = await database.database;
      final row =
          (await db.query('food_entries', columns: ['nutrients_json'])).single;
      expect(jsonDecode(row['nutrients_json'] as String), cheeseNutrients);
      final saved = (await repo.getEntries(userId, date)).single;
      expect(saved.food.id, 'mfds:test-cheese');
      expect(saved.quantity, 200);
      expect(saved.food.nutrients.toJson(), cheeseNutrients);

      final card = find.byType(DailyNutritionCard);
      final container = ProviderScope.containerOf(tester.element(card));
      final daily = container.read(dailyNutritionProvider(date)).requireValue;
      expect(daily.day.estimatedAmounts[NutrientId.calcium], 100);
      expect(daily.day.lowAmounts[NutrientId.calcium], 40);
      expect(daily.day.highAmounts[NutrientId.calcium], 240);
      expect(daily.day.caloriesLow, 240);
      expect(daily.day.caloriesHigh, 400);
      expect(find.text('320 kcal'), findsWidgets);
      await reveal(tester, find.text('추정 범위'));
      await tester.tap(find.text('추정 범위'));
      await tester.pumpAndSettle();
      expect(find.text('열량 추정 범위 240–400 kcal'), findsOneWidget);
      expect(find.text('점심 · 약 320 kcal'), findsOneWidget);
      await reveal(tester, find.text('비타민·무기질'));
      await tester.tap(find.text('비타민·무기질'));
      await tester.pumpAndSettle();
      expect(calciumText('100 mg (≈ 40–240)'), findsOneWidget);
      expect(calciumText('추정 포함'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  const porridgeNutrients = FoodNutrients({
    NutrientId.protein: 1.2,
    NutrientId.fat: .28,
    NutrientId.carbs: 13.49,
    NutrientId.sodium: 130,
    NutrientId.vitaminA: 0,
  });
  const porridge = FoodReference(
    id: 'porridge',
    name: '흰죽',
    unit: 'ml',
    source: '식약처',
    basisQuantity: 100,
    basisCalories: 61,
    serving: FoodServing(
      quantity: 200,
      description: '흰죽 1인분 참고량',
      source: FoodServing.catalogSource,
    ),
    nutrients: porridgeNutrients,
  );

  testWidgets('320px 식품 검색에서 참고량 또는 기준량의 제공된 영양성분을 보여 준다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 1040));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    const partial = FoodReference(
      id: 'partial-food',
      name: '영양성분 일부만 제공된 음식',
      unit: 'g',
      source: '식약처',
      basisQuantity: 100,
      basisCalories: 100,
      nutrients: FoodNutrients({NutrientId.protein: 0}),
    );
    await tester.pumpWidget(app(
      const FoodEntryFormScreen(date: '2026-12-03', meal: 'lunch'),
      MemoryNutrition(),
      search: SearchFoods(foods: const [porridge, partial, food]),
      scale: const TextScaler.linear(1.6),
    ));
    await tester.enterText(
        find.byKey(const ValueKey('food-search-query')), '죽');
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    expect(find.textContaining('122 kcal · 단백질 2.4g · 탄수 27g · 지방 0.6g'),
        findsOneWidget);
    expect(find.textContaining('기준 100 g · 100 kcal · 단백질 0g'), findsOneWidget);
    final missing = find.text('영양성분 일부 없음');
    await reveal(tester, missing);
    expect(missing, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('영양성분은 먹은 횟수와 ml에 맞춰 갱신되고 원본 기준량으로 저장된다', (tester) async {
    await large(tester);
    final repo = MemoryNutrition();
    await tester.pumpWidget(app(
      const FoodEntryFormScreen(date: '2026-12-03', meal: 'lunch'),
      repo,
      search: SearchFoods(foods: const [porridge]),
    ));
    await tester.enterText(
        find.byKey(const ValueKey('food-search-query')), '흰죽');
    await tester.pumpAndSettle(const Duration(milliseconds: 350));
    await selectFirstFoodResult(tester);
    expect(find.text('먹은 열량 122 kcal'), findsOneWidget);
    expect(find.text('단백질 2.4g'), findsOneWidget);
    expect(find.text('탄수 27g'), findsOneWidget);
    expect(find.text('지방 0.6g'), findsOneWidget);
    for (final percent in [8, 88, 4]) {
      expect(find.text('약 $percent%'), findsOneWidget);
    }
    await tester.tap(find.text('0.5회'));
    await tester.pumpAndSettle();
    expect(find.text('단백질 1.2g'), findsOneWidget);
    expect(find.text('약 8%'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('food-quantity')), '200');
    await tester.pumpAndSettle();
    expect(find.text('단백질 2.4g'), findsOneWidget);
    await tester.tap(find.text('비타민'));
    await tester.pumpAndSettle();
    expect(find.text('0 μg RAE'), findsOneWidget);
    final vitaminC = find.ancestor(
        of: find.text('비타민 C'), matching: find.byType(NutrientAmountRow));
    expect(find.descendant(of: vitaminC, matching: find.text('정보 없음')),
        findsOneWidget);
    await tester.tap(find.text('비타민'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('무기질'));
    await tester.pumpAndSettle();
    expect(find.text('260 mg'), findsOneWidget);
    expect(find.text('줄이기 기준 2,300 mg의 11%'), findsOneWidget);
    final save = find.byKey(const ValueKey('food-save-and-finish'));
    await reveal(tester, save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.saved.single.quantity, 200);
    expect(
        repo.saved.single.food.nutrients.perBasis, porridgeNutrients.perBasis);
  });

  testWidgets('일일 요약은 식사별 추정치와 단백질 목표, 미제공과 나트륨 기준을 표시한다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        diaryClockProvider.overrideWithValue(() => DateTime(2026, 12, 4)),
        dailyNutritionProvider.overrideWith((ref, date) async => DailyNutrition(
              date: date,
              day: const NutrientTotals(
                calories: 610,
                entryCount: 3,
                includesCatalogValues: true,
                amounts: {
                  NutrientId.protein: 68,
                  NutrientId.carbs: 32,
                  NutrientId.sodium: 2500,
                },
                entriesWithValue: {
                  NutrientId.protein: 2,
                  NutrientId.carbs: 1,
                  NutrientId.sodium: 1,
                },
              ),
              byMeal: const {
                'breakfast': NutrientTotals(
                  calories: 310,
                  entryCount: 2,
                  includesCatalogValues: true,
                  amounts: {NutrientId.protein: 30},
                  entriesWithValue: {NutrientId.protein: 1},
                ),
              },
              references: const {
                NutrientId.sodium:
                    NutrientReference(2300, '줄이기 기준', isLimit: true)
              },
              proteinTargetGrams: 136,
              proteinTargetNote: '체중 85kg × 1.6g',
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
          child: DailyNutritionCard(date: '2026-12-03'),
        )),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('12월 3일 영양 요약'), findsOneWidget);
    expect(find.text('610 kcal'), findsOneWidget);
    expect(find.text('탄단지 일부 미제공'), findsOneWidget);
    expect(find.text('비타민·무기질 일부 미제공'), findsOneWidget);
    expect(find.text('카탈로그 기준 포함'), findsOneWidget);
    expect(find.text('목표 136g (체중 85kg × 1.6g)'), findsOneWidget);
    final progress = find.byWidgetPredicate(
        (widget) => widget is LinearProgressIndicator && widget.value == .5);
    expect(progress, findsOneWidget);
    expect(find.text('아침 · 310 kcal'), findsOneWidget);
    expect(find.text('단백질 최소 30g'), findsOneWidget);
    expect(find.text('탄수 최소 32g'), findsWidgets);
    expect(find.text('지방 정보 없음'), findsWidgets);
    final section = find.text('비타민·무기질');
    await tester.ensureVisible(section);
    await tester.tap(section);
    await tester.pumpAndSettle();
    final sodium = find.text('줄이기 기준 2,300 mg의 109% · 기준 초과');
    await tester.ensureVisible(sodium);
    expect(sodium, findsOneWidget);
    expect(find.text('최소 2,500 mg'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('영양 요약은 오류 후 다시 불러오고 체중이 없으면 기본 목표를 표시한다', (tester) async {
    await large(tester);
    var requests = 0;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        dailyNutritionProvider.overrideWith((ref, date) async {
          if (++requests == 1) throw StateError('조회 실패');
          return DailyNutrition(
              date: date, day: const NutrientTotals(entryCount: 1));
        })
      ],
      child: const MaterialApp(
          home: Scaffold(
              body: SingleChildScrollView(
        child: DailyNutritionCard(date: '2026-12-03'),
      ))),
    ));
    expect(find.text('영양 요약을 불러오는 중이에요.'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('영양 요약을 불러오지 못했어요'), findsOneWidget);
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.text('목표 65g (섭취기준 권장량)'), findsOneWidget);
  });

  testWidgets('직접 입력은 잘못된 값을 거부하고 선택한 식사와 성분을 저장한다', (tester) async {
    await large(tester);
    final repo = MemoryNutrition();
    await tester.pumpWidget(app(
      const FoodEntryFormScreen(date: '2026-12-03', meal: 'lunch'),
      repo,
    ));
    await tester.tap(find.text('직접 입력'));
    await tester.pumpAndSettle();
    expect(find.text('내가 입력한 추정값'), findsOneWidget);
    final continueButton = find.text('먹은 양 입력');
    final name = find.byKey(const ValueKey('custom-food-name'));
    final calories = find.byKey(const ValueKey('custom-food-kcal'));
    final protein = find.byKey(const ValueKey('custom-food-p'));
    await tester.enterText(calories, '0');
    await tester.enterText(protein, '-1');
    await tester.tap(continueButton);
    await tester.pumpAndSettle();
    expect(find.text('식품 이름을 입력해 주세요.'), findsOneWidget);
    expect(find.text('0보다 큰 숫자를 입력해 주세요.'), findsNWidgets(2));
    await tester.enterText(name, '수제 요거트');
    await tester.enterText(calories, '120');
    await tester.enterText(protein, '9.5');
    await tester.tap(find.byKey(const ValueKey('custom-food-meal')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('간식').last);
    await tester.pumpAndSettle();
    await tester.tap(continueButton);
    await tester.pumpAndSettle();
    expect(find.text('내가 입력한 추정값'), findsOneWidget);
    expect(find.text('간식'), findsOneWidget);
    expect(find.text('단백질 9.5g'), findsOneWidget);
    expect(find.text('탄수 정보 없음'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('food-save-and-finish')));
    await tester.pumpAndSettle();
    final saved = repo.saved.single;
    expect(saved.food.source, 'user_custom');
    expect(saved.meal, 'snack');
    expect(saved.quantity, 1);
    expect(saved.food.nutrients.perBasis, {NutrientId.protein: 9.5});
  });

  testWidgets('추가 검색은 기존 결과를 유지하고 동일 식품 코드만 한 번 표시한다', (tester) async {
    await large(tester);
    final search = PagedSearchFoods();
    await tester.pumpWidget(app(
        const FoodEntryFormScreen(date: '2026-12-03', meal: 'lunch'),
        MemoryNutrition(),
        search: search));
    await tester.enterText(find.byType(TextField).first, '닭 가슴살');
    await tester.tap(find.byKey(const ValueKey('food-search-submit')));
    await tester.pumpAndSettle();
    expect(find.text('현재 1개 표시'), findsOneWidget);
    await tester.tap(find.text('검색 결과 더 보기'));
    await tester.pumpAndSettle();
    expect(find.text('현재 1개 표시'), findsOneWidget);
    expect(find.textContaining('추가 결과를 불러오지 못했어요'), findsOneWidget);
    await tester.tap(find.text('검색 결과 더 보기'));
    await tester.pumpAndSettle();
    expect(find.text('검색 결과 2개'), findsOneWidget);
    expect(find.text('두 번째 포장 용량'), findsOneWidget);
    expect(find.text('검색 결과 더 보기'), findsNothing);
    expect(search.requested, [('닭 가슴살', 1), ('닭가슴살', 2), ('닭가슴살', 2)]);
    expect(
        search.sources, [null, FoodSearchSource.live, FoodSearchSource.live]);
  });

  testWidgets('전체 건수를 먼저 표시하고 스크롤로 31번째 결과를 자동으로 불러온다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final search = ScrollingSearchFoods();
    await tester.pumpWidget(app(
        const FoodEntryFormScreen(date: '2026-12-03', meal: 'lunch'),
        MemoryNutrition(),
        search: search));
    await tester.enterText(
        find.byKey(const ValueKey('food-search-query')), '검색 식품');
    await tester.tap(find.byKey(const ValueKey('food-search-submit')));
    await tester.pumpAndSettle();
    expect(find.text('검색 결과 31개'), findsOneWidget);
    expect(search.requested, [1]);
    await reveal(tester, find.text('검색 식품 31'));
    expect(find.text('검색 식품 31'), findsOneWidget);
    expect(search.requested, [1, 2]);
    expect(find.text('검색 결과 더 보기'), findsNothing);
  });

  testWidgets('검색에서 즐겨찾기를 저장하고 다시 열어 선택하거나 해제한다', (tester) async {
    await large(tester);
    final repo = MemoryNutrition();
    const addFood = FoodEntryFormScreen(date: '2026-12-03', meal: 'lunch');
    Future<void> openSearch() async {
      await tester.pumpWidget(app(addFood, repo,
          search: SearchFoods(foods: [FilteredSearchFoods.pizza])));
      await tester.pumpAndSettle();
    }

    final favorites = find.text('즐겨찾기');
    final pizza = find.text('피자 밀키트');
    final query = find.byKey(const ValueKey('food-search-query'));
    await openSearch();
    await tester.enterText(query, '피자');
    await tester.tap(find.byKey(const ValueKey('food-search-submit')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('피자 밀키트 즐겨찾기 추가'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('피자 밀키트 즐겨찾기 해제'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await openSearch();
    expect(pizza, findsNothing);
    await tester.tap(favorites);
    await tester.pumpAndSettle();
    expect(pizza, findsOneWidget);
    await tester.enterText(query, '김밥');
    await tester.pumpAndSettle();
    expect(pizza, findsNothing);
    await tester.tap(find.byTooltip('검색어 지우기'));
    await tester.pumpAndSettle();
    expect(pizza, findsOneWidget);
    await selectFirstFoodResult(tester);
    expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('food-quantity')))
            .controller!
            .text,
        '150');

    await tester.pumpWidget(const SizedBox());
    await openSearch();
    await tester.tap(favorites);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('피자 밀키트 즐겨찾기 해제'));
    await tester.pumpAndSettle();
    expect(pizza, findsNothing);
    expect(repo.favorites, isEmpty);
  });

  testWidgets('다음 페이지까지 스크롤한 뒤에도 처음 선택한 인분을 기록에 적용한다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(412, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app(
        const FoodEntryFormScreen(date: '2026-12-03', meal: 'lunch'),
        MemoryNutrition(),
        search: ScrollingSearchFoods()));
    await tester.enterText(
        find.byKey(const ValueKey('food-search-query')), '검색 식품');
    await tester.tap(find.byKey(const ValueKey('food-search-submit')));
    await tester.pumpAndSettle();
    final first = find.text('검색 식품 1');
    await tester.tap(first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<double>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2인분').last);
    await tester.pumpAndSettle();
    await reveal(tester, find.text('검색 식품 31'));
    expect(first, findsNothing);
    await tester.scrollUntilVisible(first, -360,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    final select = find.text('이 식품 선택');
    await tester.ensureVisible(select);
    await tester.tap(select);
    await tester.pumpAndSettle();
    final amount = find.byKey(const ValueKey('food-quantity'));
    await reveal(tester, amount);
    expect(tester.widget<TextFormField>(amount).controller!.text, '300');
  });

  testWidgets('320px 검색에서 식품군과 편의점을 바꾸고 선택한 인분을 기록으로 넘긴다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final search = FilteredSearchFoods();
    await tester.pumpWidget(app(
        const FoodEntryFormScreen(date: '2026-12-03', meal: 'lunch'),
        MemoryNutrition(),
        search: search,
        scale: const TextScaler.linear(1.3)));
    await tester.enterText(
        find.byKey(const ValueKey('food-search-query')), '피자 밀키트');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();
    final pizza = find.widgetWithText(ExpansionTile, '피자 밀키트');
    expect(pizza, findsOneWidget);
    expect(find.text('편의점'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, '배달 음식'));
    await tester.pumpAndSettle();
    expect(pizza, findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '완제품'));
    await tester.pumpAndSettle();
    expect(find.text('편의점'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'CU'));
    await tester.pumpAndSettle();
    expect(pizza, findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'GS25'));
    await tester.pumpAndSettle();
    expect(pizza, findsOneWidget);
    expect(search.requests.last,
        ('피자 밀키트', FoodGroup.packaged, ConvenienceStore.gs25));

    await tester.tap(pizza);
    await tester.pumpAndSettle();
    await reveal(tester, find.byType(DropdownButton<double>));
    await tester.tap(find.byType(DropdownButton<double>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1.5인분').last);
    await tester.pumpAndSettle();
    expect(find.text('560 kcal'), findsOneWidget);
    await reveal(tester, find.text('이 식품 선택'));
    await tester.tap(find.text('이 식품 선택'));
    await tester.pumpAndSettle();
    final amount = find.byKey(const ValueKey('food-quantity'));
    await reveal(tester, amount);
    expect(tester.widget<TextFormField>(amount).controller!.text, '225');
    expect(tester.takeException(), isNull);
  });

  testWidgets('목표가 없으면 식단의 섭취량과 체성분 입력 안내를 보여 준다', (tester) async {
    await tester.pumpWidget(
        app(const NutritionScreen(), MemoryNutrition()..entries = [entry]));
    await tester.pumpAndSettle();
    expect(find.text('먹은 칼로리 99 kcal'), findsOneWidget);
    expect(find.text('목표 없음'), findsOneWidget);
    expect(find.text('체성분을 입력하면 총 소모와 한도를 계산해요'), findsOneWidget);
    expect(find.textContaining('섭취 한도'), findsNothing);
  });

  testWidgets('공유 요약은 설정한 목표와 선택 날짜 기록으로 계산한다', (tester) async {
    await tester.pumpWidget(app(
        const Scaffold(body: CalorieSummaryCard(date: '2026-12-03')),
        MemoryNutrition()
          ..entries = [
            entry,
            const FoodEntry(
                id: 'other-day',
                date: '2026-12-04',
                meal: 'breakfast',
                food: food,
                quantity: 330),
          ]
          ..target = 90));
    await tester.pumpAndSettle();
    expect(find.text('먹은 칼로리'), findsOneWidget);
    expect(find.text('99 kcal'), findsOneWidget);
    expect(find.text('섭취 한도'), findsOneWidget);
    expect(find.text('90 kcal'), findsOneWidget);
    expect(find.text('한도 초과 칼로리'), findsOneWidget);
    expect(find.text('9 kcal'), findsOneWidget);
  });

  testWidgets('빈 기록은 미기록임을 알리고 남은 목표를 표시한다', (tester) async {
    await tester.pumpWidget(app(
        const Scaffold(body: CalorieSummaryCard(date: '2026-12-03')),
        MemoryNutrition()..target = 1800));
    await tester.pumpAndSettle();
    expect(find.text('식단 미기록'), findsOneWidget);
    expect(find.text('남은 섭취 칼로리'), findsOneWidget);
    expect(find.text('1,800 kcal'), findsNWidgets(2));
  });

  testWidgets('조회 오류와 목표 미설정은 다른 상태이며 재시도할 수 있다', (tester) async {
    final repo = MemoryNutrition()
      ..entries = [entry]
      ..failEntries = true
      ..failSettings = true;
    await tester.pumpWidget(app(
        const Scaffold(body: CalorieSummaryCard(date: '2026-12-03')), repo));
    await tester.pumpAndSettle();
    expect(find.text('식사 기록을 불러오지 못했어요.'), findsOneWidget);
    expect(find.text('식단 미기록'), findsNothing);
    repo.failEntries = false;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.text('식사 기록을 불러오지 못했어요.'), findsNothing);
    expect(find.text('섭취 한도를 불러오지 못했어요.'), findsOneWidget);
    expect(find.text('99 kcal'), findsOneWidget);
    expect(find.text('목표 없음'), findsNothing);
    repo.failSettings = false;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.text('목표 없음'), findsOneWidget);
    expect(find.text('섭취 한도를 불러오지 못했어요.'), findsNothing);
  });

  testWidgets('식단 카드의 한도 재시도는 섭취량을 유지하고 설정을 다시 읽는다', (tester) async {
    final repo = MemoryNutrition()
      ..entries = [entry]
      ..target = 1800
      ..failSettings = true;
    await tester.pumpWidget(app(const NutritionScreen(), repo));
    await tester.pumpAndSettle();
    expect(find.text('칼로리 한도를 불러오지 못했어요.'), findsOneWidget);
    expect(find.text('먹은 칼로리'), findsOneWidget);
    expect(
        find.descendant(
          of: find.widgetWithText(AppCard, '칼로리 한도를 불러오지 못했어요.'),
          matching: find.text('99 kcal'),
        ),
        findsOneWidget);

    repo.failSettings = false;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.text('칼로리 한도를 불러오지 못했어요.'), findsNothing);
    expect(find.text('남은 칼로리 1,701 kcal'), findsOneWidget);
    expect(find.text('섭취 한도 1,800 · 먹은 칼로리 99'), findsOneWidget);
  });

  testWidgets('수정 화면의 변경과 입력 복귀는 수량과 영양 기준을 보존한다', (tester) async {
    await large(tester);
    await tester.pumpWidget(app(form, MemoryNutrition()));
    expect(find.widgetWithText(TextField, '식품 이름 검색'), findsNothing);
    expect(find.byKey(const ValueKey('food-name')), findsNothing);
    expect(find.text('제조사 · 기록 제조사'), findsNothing);
    await tester.tap(find.text('영양 기준·출처'));
    await tester.pumpAndSettle();
    expect(find.text('제조사 · 기록 제조사'), findsOneWidget);
    expect(find.text('자료 기준일 · 2026-12-01'), findsOneWidget);
    await tester.tap(find.text('변경'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '식품 이름 검색'), findsOneWidget);
    expect(find.byKey(const ValueKey('food-quantity')), findsNothing);
    await tester.tap(find.text('기존 입력 이어가기'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('food-quantity')))
            .controller!
            .text,
        '165');
    await tester.tap(find.text('제품 영양표시로 직접 입력'));
    await tester.pumpAndSettle();
    for (final value in [
      ('food-name', food.name),
      ('food-unit', 'ml'),
      ('food-basis-quantity', '330'),
      ('food-basis-calories', '198'),
      ('food-quantity', '165'),
    ]) {
      expect(
          tester
              .widget<TextFormField>(find.byKey(ValueKey(value.$1)))
              .controller!
              .text,
          value.$2);
    }
    expect(find.widgetWithText(TextField, '식품 이름 검색'), findsNothing);
  });

  testWidgets('API 응답 계약 fixture를 검색·선택·소수 수량·저장까지 유지한다', (tester) async {
    await large(tester);
    var calls = 0;
    final client = ApiClient(
      const AppConfig(
          apiBaseUrl: 'https://fixture.test',
          defaultTimeout: Duration(seconds: 1),
          supabaseUrl: '',
          supabaseAnonKey: ''),
      httpClient: MockClient((request) async {
        calls++;
        expect(request.url.queryParameters['q'], '김밥');
        return http.Response(
            jsonEncode({
              'items': [
                {
                  'id': 'mfds:fixture-gimbap',
                  'name': '김밥_참치_채소와 함께 먹는 제품',
                  'unit': 'g',
                  'basisQuantity': 100,
                  'basisCalories': 161.2,
                  'source': '식약처 식품영양성분DB',
                  'sourceDate': '2026-12-01',
                  'manufacturer': null,
                  'servingQuantity': 250,
                  'servingDescription': '김밥 1줄 (250g)',
                  'servingSource': 'DISH_ONE_SERVING',
                }
              ]
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );
    addTearDown(client.dispose);
    final repo = MemoryNutrition();
    await tester.pumpWidget(app(
        const FoodEntryFormScreen(date: '2026-12-03', meal: 'lunch'), repo,
        search: FoodSearchRepository(client)));
    await tester.enterText(find.widgetWithText(TextField, '식품 이름 검색'), '김밥');
    await tester.tap(find.byKey(const ValueKey('food-search-submit')));
    await tester.pumpAndSettle();
    await selectFirstFoodResult(tester);
    expect(find.widgetWithText(TextField, '식품 이름 검색'), findsNothing);
    expect(find.byType(TextFormField), findsOneWidget);
    expect(find.text('먹은 열량 403 kcal'), findsOneWidget);
    await tester.enterText(
        find.byKey(const ValueKey('food-quantity')), '312.5');
    await tester.pumpAndSettle();
    expect(find.text('먹은 열량 504 kcal'), findsOneWidget);
    await tester
        .ensureVisible(find.byKey(const ValueKey('food-save-and-finish')));
    await tester.tap(find.byKey(const ValueKey('food-save-and-finish')));
    await tester.pumpAndSettle();
    final saved = repo.saved.single;
    expect(calls, 1);
    expect(saved.food.id, 'mfds:fixture-gimbap');
    expect(saved.food.basisQuantity, 100);
    expect(saved.food.basisCalories, 161.2);
    expect(saved.food.sourceDate, '2026-12-01');
    expect(saved.food.serving!.source, 'DISH_ONE_SERVING');
    expect(saved.quantity, 312.5);
    expect(saved.calories, 504);
  });

  for (final factor in [1.3, 1.6]) {
    testWidgets('320px 글자19 시스템배율$factor 식단 카드와 단계 입력이 넘치지 않는다',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final repo = MemoryNutrition()
        ..entries = [entry]
        ..target = 1800;
      await tester.pumpWidget(
          app(const NutritionScreen(), repo, scale: TextScaler.linear(factor)));
      await tester.pumpAndSettle();
      expect(
          Theme.of(tester.element(find.byType(NutritionScreen)))
              .textTheme
              .bodyMedium!
              .fontSize,
          19);
      final remaining = find.text('남은 칼로리 1,701 kcal');
      await reveal(tester, remaining);
      expect(remaining, findsOneWidget);
      expect(tester.takeException(), isNull);
      await reveal(tester, find.text('출처·1회량'));
      await tester.tap(find.text('출처·1회량'));
      await tester.pumpAndSettle();
      await reveal(tester, find.text('자료 기준일 · 2026-12-01'));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(app(
          const FoodEntryFormScreen(date: '2026-12-03', meal: 'lunch'), repo,
          scale: TextScaler.linear(factor)));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '식품 이름 검색'), '우유');
      await tester.tap(find.byKey(const ValueKey('food-search-submit')));
      await tester.pumpAndSettle();
      await selectFirstFoodResult(tester);
      expect(find.widgetWithText(TextField, '식품 이름 검색'), findsNothing);
      await reveal(tester, find.byKey(const ValueKey('food-quantity')));
      await tester.enterText(
          find.byKey(const ValueKey('food-quantity')), '165');
      await tester.pumpAndSettle();
      await reveal(tester, find.text('먹은 열량 99 kcal'));
      expect(tester.takeException(), isNull);
      await reveal(tester, find.byKey(const ValueKey('food-save-and-finish')));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('삭제 후 식단과 공용 요약이 함께 갱신된다', (tester) async {
    await large(tester);
    final repo = MemoryNutrition()..entries = [entry];
    await tester.pumpWidget(app(const NutritionScreen(), repo));
    await tester.pumpAndSettle();
    expect(find.text('먹은 칼로리 99 kcal'), findsOneWidget);
    await tester.tap(find.text('삭제'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('삭제').last);
    await tester.pumpAndSettle();
    expect(repo.entries, isEmpty);
    expect(find.text(food.name), findsNothing);
    expect(find.text('식사 미기록'), findsOneWidget);
    expect(find.text('식단 미기록'), findsNothing);
  });

  testWidgets('직접 입력 저장 실패와 재시도는 같은 ID와 입력 내용을 유지한다', (tester) async {
    await large(tester);
    final repo = MemoryNutrition()..failSave = true;
    await tester.pumpWidget(app(
        const FoodEntryFormScreen(date: '2026-12-03', meal: 'snack'), repo));
    await tester.tap(find.text('제품 영양표시로 직접 입력'));
    await tester.pumpAndSettle();
    for (final field in [
      (0, '직접 입력 음식'),
      (1, '개'),
      (2, '2'),
      (3, '80'),
      (4, '1.5')
    ]) {
      await tester.enterText(find.byType(TextFormField).at(field.$1), field.$2);
    }
    await tester.tap(find.byKey(const ValueKey('food-save-and-finish')));
    await tester.pumpAndSettle();
    expect(find.textContaining('저장하지 못했어요'), findsOneWidget);
    expect(repo.saved.single.calories, 60);
    expect(repo.saved.single.food.source, '제품 영양표시 직접입력');
    repo.failSave = false;
    await tester.tap(find.byKey(const ValueKey('food-save-and-finish')));
    await tester.pumpAndSettle();
    expect(repo.saveCalls, 2);
    expect(repo.saved.first.id, repo.saved.last.id);
    expect(repo.saved.first.food.id, repo.saved.last.food.id);
  });

  testWidgets('기준량 330ml의 소수 섭취량은 즉시 재계산한다', (tester) async {
    await large(tester);
    await tester.pumpWidget(app(form, MemoryNutrition()));
    expect(find.text('먹은 열량 99 kcal'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('food-quantity')), '82.5');
    await tester.pump();
    expect(find.text('먹은 열량 50 kcal'), findsOneWidget);
    expect(find.text('먹은 양 (ml)'), findsOneWidget);
  });

  testWidgets('기준 0과 음수 섭취량은 저장할 수 없다', (tester) async {
    await large(tester);
    final repo = MemoryNutrition();
    await tester.pumpWidget(app(form, repo));
    await tester.tap(find.text('제품 영양표시로 직접 입력'));
    await tester.pumpAndSettle();
    final basis = find.byKey(const ValueKey('food-basis-quantity'));
    final quantity = find.byKey(const ValueKey('food-quantity'));
    await tester.enterText(basis, '0');
    await tester.pumpAndSettle();
    await tester.enterText(quantity, '-1');
    await tester.pumpAndSettle();
    expect(tester.widget<TextFormField>(basis).controller!.text, '0');
    expect(tester.widget<TextFormField>(quantity).controller!.text, '-1');
    await tester.tap(find.byKey(const ValueKey('food-save-and-finish')));
    await tester.pumpAndSettle();
    expect(repo.saveCalls, 0);
    expect(
        find.descendant(of: basis, matching: find.text('0보다 큰 숫자를 입력해 주세요.')),
        findsOneWidget);
    expect(
        find.descendant(
            of: quantity, matching: find.text('0보다 큰 숫자를 입력해 주세요.')),
        findsOneWidget);
    expect(find.text('0보다 큰 숫자를 입력해 주세요.'), findsNWidgets(2));
  });

  testWidgets('검색 실패 뒤에도 영양표시 직접 입력을 이어갈 수 있다', (tester) async {
    await large(tester);
    await tester.pumpWidget(app(
        const FoodEntryFormScreen(date: '2026-12-03', meal: 'snack'),
        MemoryNutrition(),
        search: SearchFoods(fail: true)));
    await tester.enterText(find.widgetWithText(TextField, '식품 이름 검색'), '우유');
    await tester.tap(find.byKey(const ValueKey('food-search-submit')));
    await tester.pumpAndSettle();
    expect(find.textContaining('지금은 식품 검색'), findsOneWidget);
    expect(find.text('제품 영양표시로 직접 입력'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    await tester.tap(find.text('제품 영양표시로 직접 입력'));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsNWidgets(5));
    expect(find.widgetWithText(TextField, '식품 이름 검색'), findsNothing);
  });

  testWidgets('공식 1회 참고량을 먼저 보여 주고 횟수와 중량을 함께 계산한다', (tester) async {
    await large(tester);
    const servingFood = FoodReference(
        id: 'portion-rice',
        name: '검증용 밥',
        unit: 'g',
        source: '식약처',
        basisQuantity: 100,
        basisCalories: 150,
        serving: FoodServing(
            quantity: 210, description: '210g', source: 'DISH_ONE_SERVING'));
    final repo = MemoryNutrition();
    await tester.pumpWidget(app(
        const FoodEntryFormScreen(date: '2026-12-03', meal: 'lunch'), repo,
        search: SearchFoods(foods: const [servingFood])));
    await tester.enterText(find.widgetWithText(TextField, '식품 이름 검색'), '밥');
    await tester.tap(find.byKey(const ValueKey('food-search-submit')));
    await tester.pumpAndSettle();
    expect(find.text('1인분 210 g'), findsOneWidget);
    expect(find.text('315 kcal'), findsOneWidget);
    await selectFirstFoodResult(tester);
    expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('food-quantity')))
            .controller!
            .text,
        '210');
    expect(find.text('먹은 열량 315 kcal'), findsOneWidget);
    await tester.tap(find.text('0.5회'));
    await tester.pumpAndSettle();
    expect(find.text('먹은 열량 158 kcal'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('food-quantity')), '420');
    await tester.pump();
    expect(
        tester
            .widget<TextField>(find.byKey(const ValueKey('food-serving-count')))
            .controller!
            .text,
        '2');
    final save = find.byKey(const ValueKey('food-save-and-finish'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.saved.single.quantity, 420);
    expect(repo.saved.single.calories, 630);
    expect(repo.saved.single.food.basisQuantity, 100);
    expect(repo.saved.single.food.serving!.source, 'DISH_ONE_SERVING');
  });

  testWidgets('1회량이 없으면 100g을 가정하지 않고 내가 정한 양으로 계산한다', (tester) async {
    await large(tester);
    final repo = MemoryNutrition();
    await tester.pumpWidget(app(
        const FoodEntryFormScreen(date: '2026-12-03', meal: 'snack'), repo));
    await tester.enterText(find.widgetWithText(TextField, '식품 이름 검색'), '우유');
    await tester.tap(find.byKey(const ValueKey('food-search-submit')));
    await tester.pumpAndSettle();
    expect(find.text('1인분 확인 필요'), findsOneWidget);
    await selectFirstFoodResult(tester);
    expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('food-quantity')))
            .controller!
            .text,
        isEmpty);
    expect(find.byKey(const ValueKey('food-serving-count')), findsNothing);
    await tester.tap(find.text('내 1회량 설정'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byKey(const ValueKey('food-custom-serving')), '250');
    await tester.tap(find.text('내 1회량으로 적용'));
    await tester.pumpAndSettle();
    expect(find.text('내가 정한 1회량 · 250 ml'), findsOneWidget);
    expect(find.text('먹은 열량 150 kcal'), findsOneWidget);
    final save = find.byKey(const ValueKey('food-save-and-finish'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(repo.saved.single.food.serving!.isUserDefined, isTrue);
    expect(repo.saved.single.food.source, food.source);
    expect(repo.saved.single.food.basisQuantity, 330);
    expect(repo.saved.single.quantity, 250);
  });

  testWidgets('공식 1회량이 없는 식품은 이전에 내가 정한 양을 다시 사용한다', (tester) async {
    await large(tester);
    const rememberedFood = FoodReference(
        id: 'real-id',
        name: '테스트 제품',
        unit: 'ml',
        source: '식약처',
        basisQuantity: 100,
        basisCalories: 60,
        serving:
            FoodServing(quantity: 250, description: '250 ml', source: 'user'));
    final repo = MemoryNutrition()
      ..entries = [
        const FoodEntry(
            id: 'remembered',
            date: '2026-12-01',
            meal: 'snack',
            food: rememberedFood,
            quantity: 250)
      ];
    await tester.pumpWidget(app(
        const FoodEntryFormScreen(date: '2026-12-03', meal: 'snack'), repo));
    await tester.enterText(find.widgetWithText(TextField, '식품 이름 검색'), '우유');
    await tester.tap(find.byKey(const ValueKey('food-search-submit')));
    await tester.pumpAndSettle();
    await selectFirstFoodResult(tester);
    expect(find.text('내가 정한 1회량 · 250 ml'), findsOneWidget);
    expect(find.text('먹은 열량 150 kcal'), findsOneWidget);
    await tester.tap(find.text('영양 기준·출처'));
    await tester.pumpAndSettle();
    expect(find.text('영양성분 기준 330 ml당 198 kcal'), findsOneWidget);
  });

  testWidgets('기억한 1회량 조회 중 사용자가 바뀌면 이전 사용자의 양을 적용하지 않는다', (tester) async {
    await large(tester);
    final repo = MemoryNutrition()..pendingServing = Completer<FoodServing?>();
    const newForm = FoodEntryFormScreen(date: '2026-12-03', meal: 'snack');
    await tester.pumpWidget(app(newForm, repo));
    await tester.enterText(find.widgetWithText(TextField, '식품 이름 검색'), '우유');
    await tester.tap(find.byKey(const ValueKey('food-search-submit')));
    await tester.pumpAndSettle();
    await selectFirstFoodResult(tester);
    await tester.pumpWidget(app(newForm, repo, userId: 'other-user'));
    repo.pendingServing!.complete(const FoodServing(
        quantity: 250, description: '250 ml', source: 'user'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('food-serving-count')), findsNothing);
    expect(
        tester
            .widget<TextFormField>(find.byKey(const ValueKey('food-quantity')))
            .controller!
            .text,
        isEmpty);
  });

  testWidgets('수정 저장은 원본 식품 출처 스냅샷과 기록 ID를 보존하고 중복 제출을 막는다', (tester) async {
    await large(tester);
    final repo = MemoryNutrition()..pending = Completer<void>();
    await tester.pumpWidget(app(form, repo));
    await tester.enterText(find.byKey(const ValueKey('food-quantity')), '330');
    await tester.tap(find.byKey(const ValueKey('food-save-and-finish')));
    await tester.pump();
    expect(find.text('저장 중'), findsOneWidget);
    await tester.tap(find.text('저장 중'));
    expect(repo.saveCalls, 1);
    expect(repo.saved.single.id, entry.id);
    expect(repo.saved.single.food.basisQuantity, 330);
    expect(repo.saved.single.food.sourceDate, food.sourceDate);
    expect(repo.saved.single.food.manufacturer, food.manufacturer);
    expect(repo.saved.single.calories, 198);
    repo.pending!.complete();
    await tester.pumpAndSettle();
  });

  testWidgets('식단 날짜 이동은 공용 날짜를 바꾸고 320px 큰 글자에서도 읽을 수 있다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(app(
        const NutritionScreen(), MemoryNutrition()..entries = [entry],
        scale: const TextScaler.linear(1.5)));
    await tester.pumpAndSettle();
    expect(find.text('2026-12-03'), findsOneWidget);
    await tester.tap(find.byTooltip('다음 날짜'));
    await tester.pumpAndSettle();
    expect(find.text('2026-12-04'), findsOneWidget);
    final container =
        ProviderScope.containerOf(tester.element(find.byType(NutritionScreen)));
    expect(container.read(selectedDiaryDateProvider), DateTime(2026, 12, 4));
    expect(tester.takeException(), isNull);
  });
}
