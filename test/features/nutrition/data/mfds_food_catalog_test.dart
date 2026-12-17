import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/config/app_config.dart';
import 'package:gains_and_guide/core/network/api_client.dart';
import 'package:gains_and_guide/features/nutrition/data/food_search_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/mfds_food_catalog.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_scan.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_search_filter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late FoodSearchRepository repository;
  late MfdsFoodCatalog catalog;

  setUpAll(() async {
    final directory =
        await Directory.systemTemp.createTemp('mfds-search-test-');
    addTearDown(() => directory.delete(recursive: true));
    sqflite.databaseFactory = databaseFactoryFfi;
    await databaseFactoryFfi.setDatabasesPath(directory.path);
    // Keep exercising the complete public snapshot as an existing v3 install.
    await File('assets/data/mfds_foods.sqlite.gz')
        .openRead()
        .transform(gzip.decoder)
        .pipe(File('${directory.path}/mfds-foods-2026-11-25-v3.sqlite')
            .openWrite());
    await File('${directory.path}/mfds-foods-2026-11-25-v2.sqlite')
        .writeAsString('old extraction');
    catalog = MfdsFoodCatalog();
    addTearDown(catalog.close);
    final api = ApiClient(
      const AppConfig(
        apiBaseUrl: 'https://example.test',
        defaultTimeout: Duration(seconds: 1),
        supabaseUrl: '',
        supabaseAnonKey: '',
      ),
      httpClient: MockClient((request) async =>
          throw StateError('Catalog results must not require a network call')),
    );
    addTearDown(api.dispose);
    repository = FoodSearchRepository(api, catalog: catalog);
  });

  test('탄단지는 열량 비율, 비슷한 분량 순으로 비교하고 미측정과 0을 구분한다', () {
    final target = MacroProfile.fromGrams(30, 10, 0)!;
    expect(target.carbs, .75);
    expect(target.distanceTo(target), 0);
    expect(target.distanceTo(MacroProfile.fromGrams(60, 20, 0)!),
        lessThan(target.distanceTo(MacroProfile.fromGrams(26, 14, 0)!)!));
    expect(target.distanceTo(MacroProfile.fromGrams(10, 30, 0)!), isNull);
    expect(MacroProfile.fromGrams(30, 10, null), isNull);
    expect(MacroProfile.fromGrams(0, 0, 0), isNull);
    expect(MacroProfile.fromGrams(1, -1, 1), isNull);
    expect(MacroProfile.fromGrams(1, double.nan, 1), isNull);
  });

  test('신규 설치 DB에서 탄단지로 중복 없이 실제 식품을 찾는다', () async {
    final seed = File(
        '${await databaseFactoryFfi.getDatabasesPath()}/macro-seed.sqlite');
    await File('assets/data/mfds_seed.sqlite.gz')
        .openRead()
        .transform(gzip.decoder)
        .pipe(seed.openWrite());
    final local = MfdsFoodCatalog(
        openDatabase: () => databaseFactoryFfi.openDatabase(seed.path));
    addTearDown(local.close);
    for (final target in [
      MacroProfile.fromGrams(30, 12, 6)!,
      MacroProfile.fromGrams(0, 20, 0)!
    ]) {
      final foods = await local.matchMacros(target);
      expect(foods, isNotEmpty);
      expect(foods.length, lessThanOrEqualTo(6));
      expect(foods.map((f) => normalizeFoodSearch(f.name)).toSet(),
          hasLength(foods.length));
      double last = -1;
      for (final food in foods) {
        final q = food.serving?.quantity ?? food.basisQuantity;
        final values =
            labelMacros.map((id) => food.nutrientAmountFor(id, q)).toList();
        final other = MacroProfile.fromGrams(values[0], values[1], values[2])!;
        final energy = food.unroundedCaloriesFor(q);
        final gap = (energy - other.energy).abs();
        expect(
            gap <= 5 * q / food.basisQuantity || gap <= energy * .20, isTrue);
        final score = target.distanceTo(other)!;
        expect(score, greaterThanOrEqualTo(last));
        last = score;
      }
    }
  });

  test('미등록 영양표를 실제 DB의 유사 성분과 비교하고 단위·원본 수치를 보존한다', () async {
    const label = FoodReference(
        id: 'unknown',
        name: '테스트 음료',
        source: FoodReference.labelSource,
        unit: 'ml',
        basisQuantity: 200,
        basisCalories: 120,
        nutrients: FoodNutrients({NutrientId.protein: 6}));
    final options = await catalog.similarTo(label);
    expect(options, isNotEmpty);
    expect(options.length, lessThanOrEqualTo(3));
    for (final option in options) {
      expect(option.unit, 'ml');
      final filled = supplementLabel(label, option);
      expect(filled.nutrients.perBasis, label.nutrients.perBasis);
      expect(filled.nutrients.hasEstimates, true);
    }
  });

  test('real ingredient results ignore whitespace and keep portion evidence',
      () async {
    const natural = FoodSearchFilter(group: FoodGroup.natural);
    final first = await repository.searchPage('삼겹살', filter: natural);
    final spaced = await repository.searchPage(' 삼겹\u2009 살 ', filter: natural);
    expect(spaced.items.map((food) => food.id),
        first.items.map((food) => food.id));
    final food =
        first.items.firstWhere((food) => food.id == 'mfds:R209-014001201-0000');
    expect(food.serving?.quantity, 60);
    expect(food.serving?.description, '칼로리코디 삼겹살');
    expect(food.servingCalories, closeTo(235.2, 0.001));
  });

  test('the same MFDS pizza kit appears under delivery and packaged food',
      () async {
    const id = 'mfds:D302-120000000-0006';
    for (final group in [FoodGroup.delivery, FoodGroup.packaged]) {
      final page = await repository.searchPage('피자 밀키트',
          filter: FoodSearchFilter(group: group));
      final food = page.items.firstWhere((food) => food.id == id);
      expect(food.groups, {FoodGroup.delivery, FoodGroup.packaged});
      expect(food.serving?.quantity, 150);
      expect(food.servingCalories, closeTo(373.5, 0.001));
    }
  });

  test('raw cherry tomatoes and weighed rice lead their catalog searches',
      () async {
    final tomatoes = await repository.searchPage('방울토마토');
    expect(tomatoes.items.first.id, 'mfds:R106-186010001-0000');
    expect(tomatoes.items.first.basisCalories, 25);
    expect(tomatoes.items.first.groups, contains(FoodGroup.natural));
    final product = tomatoes.items
        .firstWhere((food) => food.id == 'mfds:P102-301030000-1085');
    expect(product.manufacturer, '메종담금(주)');
    expect(product.groups, contains(FoodGroup.packaged));

    final rice = await repository.searchPage('쌀밥');
    expect(rice.items.first.id, 'mfds:D301-022000000-0001');
    expect(rice.items.first.unit, 'g');
    final byVolume =
        rice.items.firstWhere((food) => food.id == 'mfds:D501-022000000-0001');
    expect((byVolume.unit, byVolume.basisCalories), ('ml', 120));
    for (final result in [tomatoes, rice]) {
      final next = await repository.searchPage(result.query,
          page: result.nextPage!, source: result.source);
      expect(next.items, isNotEmpty);
      expect(next.items.map((food) => food.id),
          isNot(contains(result.items.first.id)));
    }
  });

  test('all four store filters work on the packaged dataset', () async {
    for (final store in ConvenienceStore.values) {
      final page = await repository.searchPage('',
          filter: FoodSearchFilter(group: FoodGroup.packaged, store: store));
      expect(page.items, isNotEmpty);
      for (final food in page.items) {
        expect(food.stores, contains(store));
        expect(food.groups, contains(FoodGroup.packaged));
      }
    }
    final gs25 = await repository.searchPage('혜자로운 집밥통통쏘야',
        filter: const FoodSearchFilter(
            group: FoodGroup.packaged, store: ConvenienceStore.gs25));
    final lunchbox =
        gs25.items.firstWhere((food) => food.id == 'mfds:P123-201020200-0324');
    expect(lunchbox.servingCalories, closeTo(382.2, 0.001));
  });

  test('unverified portions remain empty and pagination does not repeat codes',
      () async {
    final porridge = (await repository.searchPage('흰 죽')).items.first;
    expect(porridge.id, 'mfds:D504-212000000-0001');
    expect(porridge.serving, isNull);
    expect(porridge.basisCalories, 64);
    expect(porridge.nutrients.toJson(), containsPair('va', 0));
    expect(porridge.nutrients.has(NutrientId.transFat), isFalse);
    expect(porridge.nutrientAmountFor(NutrientId.protein, 200), 2.4);
    expect(porridge.nutrientAmountFor(NutrientId.carbs, 200), 26.98);
    final first = await repository.searchPage('닭 가슴 살');
    expect(first.nextPage, 2);
    expect(first.total, greaterThan(first.items.length));
    final next = await repository.searchPage('닭가슴살', page: first.nextPage!);
    expect(next.items, isNotEmpty);
    expect(
        first.items
            .map((food) => food.id)
            .toSet()
            .intersection(next.items.map((food) => food.id).toSet()),
        isEmpty);
  });

  test('the total counts all matching rows, including beyond the first batch',
      () async {
    final all = await repository.searchPage('');
    expect(all.total, 358532);
    final store = await repository.searchPage('',
        filter: const FoodSearchFilter(
            group: FoodGroup.packaged, store: ConvenienceStore.gs25));
    expect(store.total, 104);
    expect(store.nextPage, 2);
  });

  test('batch code lookup returns the real nutrient snapshot and denominator',
      () async {
    const code = 'P123-201020200-0324';
    final found = await catalog.nutrientsByCodes([code, 'no-such-code', code]);
    final page = await repository.searchPage('혜자로운 집밥통통쏘야');
    final lunchbox = page.items.firstWhere((food) => food.id == 'mfds:$code');
    expect(found.keys, [code]);
    expect(found[code]!.basisQuantity, lunchbox.basisQuantity);
    expect(found[code]!.unit, lunchbox.unit);
    expect(found[code]!.nutrients.toJson(), lunchbox.nutrients.toJson());
    expect(found[code]!.nutrients.kcalRange, isNotNull);
    expect(found[code]!.nutrients.hasEstimates, isTrue);
  });

  for (final compactMatches in [true, false]) {
    test(
        'live pagination keeps the first matching spelling (compact match: $compactMatches)',
        () async {
      const original = '새 식품 QA';
      final compact = normalizeFoodSearch(original);
      final matched = compactMatches ? compact : original;
      final requests = <(String, int)>[];
      final api = ApiClient(
        const AppConfig(
            apiBaseUrl: 'https://example.test',
            defaultTimeout: Duration(seconds: 1),
            supabaseUrl: '',
            supabaseAnonKey: ''),
        httpClient: MockClient((request) async {
          final params = request.url.queryParameters;
          final query = params['q']!;
          final page = int.parse(params['page'] ?? '1');
          requests.add((query, page));
          if (page == 2 && query != matched) return http.Response('{}', 503);
          final firstMatch = page == 1 && query == matched;
          return http.Response(
              jsonEncode({
                'query': query,
                'nextPage': firstMatch ? 2 : null,
                'items': [
                  if (firstMatch)
                    {
                      'id': 'live-product',
                      'name': original,
                      'source': '식약처',
                      'basisQuantity': 100,
                      'unit': 'g',
                      'basisCalories': 50,
                    },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }),
      );
      addTearDown(api.dispose);
      final search = FoodSearchRepository(api, catalog: catalog);
      final first = await search.searchPage(original);
      expect(first.items.single.id, 'live-product');
      expect(first.source, FoodSearchSource.live);
      expect(first.query, matched);
      final last = await search.searchPage(first.query,
          page: first.nextPage!, source: first.source);
      expect(last.items, isEmpty);
      expect(last.nextPage, isNull);
      expect(requests,
          [(compact, 1), if (!compactMatches) (original, 1), (matched, 2)]);
    });
  }
}
