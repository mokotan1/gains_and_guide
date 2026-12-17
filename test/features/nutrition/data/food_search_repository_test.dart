import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:gains_and_guide/core/config/app_config.dart';
import 'package:gains_and_guide/core/error/app_exception.dart';
import 'package:gains_and_guide/core/network/api_client.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/nutrition/data/food_search_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/mfds_food_catalog.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';

class _Catalog extends MfdsFoodCatalog {
  _Catalog({this.fail = false});

  final bool fail;
  final requests = <List<String>>[];

  // The catalog values here are per 100 ml; two live rows have a different
  // denominator or unit, and one row is not in the catalog.
  @override
  Future<Map<String, CatalogNutrients>> nutrientsByCodes(
      List<String> codes) async {
    requests.add(codes);
    if (fail) throw StateError('Catalog unavailable');
    final nutrients = FoodNutrients.fromJson({
      'p': 8,
      'fi': 3,
      '_e': {
        'ca': [10, 5, 15, 20, '대표식품:음료', 'm'],
        'fe': [4, 1, 7, 20, '대표식품:음료', 'm'],
      },
      '_r': {
        'kcal': [0.8, 1.2]
      },
      '_rs': '대표식품:음료',
    });
    return {
      for (final code in ['known', 'blank', 'otherUnit'])
        code: (nutrients: nutrients, basisQuantity: 100, unit: 'ml'),
    };
  }
}

void main() {
  test('default food search uses Supabase independently of legacy login',
      () async {
    final environment = AppConfig.fromEnvironment();
    expect(environment.foodSearchConfigured, isTrue);
    expect(environment.foodSearchBaseUrl,
        'https://hbblyyqewpajplfcnrmw.supabase.co/functions/v1');
    expect(environment.foodSearchPublishableKey, startsWith('sb_publishable_'));
    await http.runWithClient(() async {
      final container = ProviderContainer(overrides: [
        appConfigProvider.overrideWithValue(environment),
        apiClientProvider.overrideWith((ref) =>
            throw StateError('Food search must not use the legacy client')),
      ]);
      addTearDown(container.dispose);
      final found =
          await container.read(foodSearchRepositoryProvider).search('밥 & 국');
      expect(found.single.caloriesFor(250), 350);
    },
        () => MockClient((request) async {
              expect(request.url.toString(),
                  '${environment.foodSearchBaseUrl}/foods/search?q=%EB%B0%A5+%26+%EA%B5%AD');
              expect(request.headers['apikey'],
                  environment.foodSearchPublishableKey);
              expect(request.headers.containsKey('Authorization'), isFalse);
              return http.Response(
                  jsonEncode({
                    'items': [
                      {
                        'id': 'mfds:fixture',
                        'name': '검증용 식품',
                        'basisQuantity': 100,
                        'unit': 'g',
                        'basisCalories': 140,
                        'source': '식약처',
                      }
                    ]
                  }),
                  200,
                  headers: {'content-type': 'application/json; charset=utf-8'});
            }));
  });

  test('food endpoint and publishable key participate in config identity', () {
    const a = AppConfig(
        apiBaseUrl: '',
        defaultTimeout: Duration(seconds: 1),
        supabaseUrl: '',
        supabaseAnonKey: '',
        foodSearchBaseUrl: 'https://a.test',
        foodSearchPublishableKey: 'public-a');
    const b = AppConfig(
        apiBaseUrl: '',
        defaultTimeout: Duration(seconds: 1),
        supabaseUrl: '',
        supabaseAnonKey: '',
        foodSearchBaseUrl: 'https://b.test',
        foodSearchPublishableKey: 'public-a');
    const c = AppConfig(
        apiBaseUrl: '',
        defaultTimeout: Duration(seconds: 1),
        supabaseUrl: '',
        supabaseAnonKey: '',
        foodSearchBaseUrl: 'https://a.test',
        foodSearchPublishableKey: 'public-b');
    expect(a, isNot(b));
    expect(a, isNot(c));
  });
  const config = AppConfig(
      apiBaseUrl: 'https://example.test',
      defaultTimeout: Duration(seconds: 1),
      supabaseUrl: '',
      supabaseAnonKey: '');
  final item = <String, dynamic>{
    'id': 'fixture',
    'name': '검증용',
    'basisQuantity': 100,
    'unit': 'ml',
    'basisCalories': 50,
    'source': '식약처',
    'manufacturer': null,
    'sourceDate': '2026-01-01'
  };
  FoodSearchRepository repository(
          http.Response Function(http.Request) handler) =>
      FoodSearchRepository(
          ApiClient(config, httpClient: MockClient((r) async => handler(r))));
  test(
      'search encodes Korean and reserved query characters without unit conversion',
      () async {
    final repo = repository((r) {
      expect(r.url.path, '/foods/search');
      expect(r.url.queryParameters['q'], '밥 & 국');
      return http.Response(
          jsonEncode({
            'items': [item]
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'});
    });
    final found = await repo.search(' 밥 & 국 ');
    expect(found.single.unit, 'ml');
    expect(found.single.basisQuantity, 100);
    expect(found.single.caloriesFor(200), 100);
  });
  test('upstream failure propagates and is not an empty search', () async {
    final repo = repository((_) => http.Response('{}', 503));
    await expectLater(repo.search('밥'), throwsA(isA<ServerException>()));
  });
  test('official portions preserve the 100ml nutrient basis and source',
      () async {
    final repo = repository((_) => http.Response(
        jsonEncode({
          'items': [
            {
              ...item,
              'servingQuantity': 200,
              'servingDescription': '200ml',
              'servingSource': 'NUTRI_AMOUNT_SERVING',
              'nutrients': {
                'p': 3.5,
                'na': 0,
                'ca': '',
                'fe': -1,
                'unknown': 1
              },
            }
          ]
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'}));
    final food = (await repo.search('우유')).single;
    expect(food.basisQuantity, 100);
    expect(food.serving!.quantity, 200);
    expect(food.serving!.label, '1회 섭취참고량');
    expect(food.caloriesFor(food.serving!.quantity), 100);
    expect(food.nutrients.toJson(), {'p': 3.5, 'na': 0.0});
    expect(
        food.nutrientAmountFor(NutrientId.protein, food.serving!.quantity), 7);
  });
  test('old API responses have no assumed portion and partial metadata fails',
      () async {
    for (final metadata in [
      {'servingQuantity': 200},
      {
        'servingQuantity': 200,
        'servingDescription': '200ml',
        'servingSource': 'package'
      },
      {
        'servingQuantity': 0,
        'servingDescription': '0ml',
        'servingSource': 'DISH_ONE_SERVING'
      },
    ]) {
      final repo = repository((_) => http.Response(
          jsonEncode({
            'items': [
              {...item, ...metadata}
            ]
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'}));
      await expectLater(repo.search('우유'), throwsA(isA<ParseException>()));
    }
    final repo = repository((_) => http.Response(
        jsonEncode({
          'items': [item]
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'}));
    final legacy = (await repo.search('우유')).single;
    expect(legacy.serving, isNull);
    expect(legacy.nutrients.isEmpty, isTrue);
  });
  test('unknown denominator or missing energy does not become zero', () async {
    for (final bad in [
      {'basisQuantity': 0},
      {'basisCalories': null},
      {'unit': 'g/ml'}
    ]) {
      final repo = repository((_) => http.Response(
          jsonEncode({
            'items': [
              {...item, ...bad}
            ]
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'}));
      await expectLater(repo.search('밥'), throwsA(isA<ParseException>()));
    }
  });
  test('empty and overlong terms fail before HTTP', () async {
    final repo = repository((_) => throw StateError('HTTP must not run'));
    await expectLater(repo.search(' '), throwsArgumentError);
    await expectLater(repo.search('x' * 81), throwsArgumentError);
  });

  test('pagination metadata carries the upstream term and next page', () async {
    final repo = repository((request) {
      expect(request.url.queryParameters, {'q': '닭가슴살', 'page': '2'});
      return http.Response(
        jsonEncode({
          'items': [item],
          'query': '닭가슴살',
          'nextPage': 3
        }),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });
    final results = await repo.searchPage('닭가슴살', page: 2);
    expect(results.items.single.name, '검증용');
    expect(results.query, '닭가슴살');
    expect(results.nextPage, 3);
  });

  test('live search joins catalog nutrients in one batch by code', () async {
    final catalog = _Catalog();
    final repo = FoodSearchRepository(
        ApiClient(config, httpClient: MockClient((_) async {
          return http.Response(
              jsonEncode({
                'items': [
                  {
                    ...item,
                    'id': 'mfds:known',
                    'basisQuantity': 50,
                    'nutrients': {'p': 2, 'ca': 0}
                  },
                  {...item, 'id': 'mfds:blank'},
                  {
                    ...item,
                    'id': 'mfds:otherUnit',
                    'unit': 'g',
                    'nutrients': {'p': 6}
                  },
                  {
                    ...item,
                    'id': 'mfds:new',
                    'nutrients': {
                      '_e': {
                        'k': [80, 20, 150, 30, '소분류:음료', 'l']
                      },
                    }
                  },
                  item,
                ],
                'nextPage': 3,
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        })),
        catalog: catalog);
    final page =
        await repo.searchPage('음료', page: 2, source: FoodSearchSource.live);
    expect(catalog.requests, [
      ['known', 'blank', 'otherUnit', 'new']
    ]);
    expect(page.nextPage, 3);
    final known = page.items.first.nutrients;
    expect(known.toJson(), {
      'p': 2,
      'fi': 1.5,
      'ca': 0,
      '_e': {
        'fe': [2, 0.5, 3.5, 20, '대표식품:음료', 'm']
      },
      '_r': {
        'kcal': [0.8, 1.2]
      },
      '_rs': '대표식품:음료',
    });
    expect(page.items[1].nutrients.perBasis[NutrientId.protein], 8);
    expect(page.items[2].nutrients.toJson(), {'p': 6});
    expect(page.items[3].nutrients.estimates[NutrientId.potassium]?.value, 80);
    expect(page.items[4].nutrients.isEmpty, isTrue);
  });

  test('catalog lookup failure still returns the live nutrients', () async {
    final catalog = _Catalog(fail: true);
    final repo = FoodSearchRepository(
        ApiClient(config, httpClient: MockClient((_) async {
          return http.Response(
              jsonEncode({
                'items': [
                  {
                    ...item,
                    'id': 'mfds:new',
                    'nutrients': {'p': 3}
                  }
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        })),
        catalog: catalog);
    final food = (await repo.search('음료')).single;
    expect(catalog.requests, [
      ['new']
    ]);
    expect(food.nutrients.toJson(), {'p': 3});
  });
}
