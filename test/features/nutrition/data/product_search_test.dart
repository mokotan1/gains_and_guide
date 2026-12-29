import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/nutrition/data/barcode_products.dart';
import 'package:gains_and_guide/features/nutrition/data/mfds_food_catalog.dart';
import 'package:gains_and_guide/features/nutrition/data/mfds_remote.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_nutrients.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_search_filter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const url = 'https://example.test/functions/v1';
  const code = '3017620422003';
  test('checks barcode lengths and check digits', () {
    for (final c in [code, '96385074', '016000275287', '00016000275287']) {
      expect(validBarcode(c), isTrue);
    }
    for (final c in ['00000000', '3017620422004', '123', 'X017620422003']) {
      expect(validBarcode(c), isFalse);
    }
  });
  test('only a confirmed product is reused offline and only by the same user',
      () async {
    SharedPreferences.setMockInitialValues({});
    var calls = 0;
    final client = MockClient((req) async {
      calls++;
      expect(req.url.queryParameters,
          {'code': code, 'platform': 'app', 'input_method': 'manual'});
      expect(req.headers['apikey'], 'key');
      return http.Response(
          jsonEncode({
            'item': {
              'code': code,
              'name': 'Example',
              'source': 'off',
              'unit': 'g',
              'kcal': 539,
              'nutrients': {'su': 0, 'p': 6.3}
            }
          }),
          200);
    });
    final service = BarcodeProducts(client, url, 'key', 'a');
    final food = await service.find(code);
    expect(food!.source, BarcodeProducts.off);
    expect(food.nutrients.perBasis[NutrientId.sugar], 0);
    expect(food.nutrients.has(NutrientId.sodium), isFalse);
    expect(await service.remember(code, food), isTrue);
    expect((await service.find(code))!.basisCalories, 539);
    expect(calls, 1);
    const corrected = FoodReference(
        id: 'label:1',
        name: '영양표',
        unit: 'ml',
        source: FoodReference.labelSource,
        basisQuantity: 230,
        basisCalories: 123,
        nutrients: FoodNutrients({NutrientId.sodium: 12}));
    await service.remember(code, corrected);
    final again = await service.find('0$code');
    expect(again!.basisQuantity, 230);
    expect(again.nutrients.perBasis[NutrientId.sodium], 12);
    expect(calls, 1);
    await BarcodeProducts(client, url, 'key', 'b').find(code);
    expect(calls, 2);
    await service.find(code, refresh: true);
    expect(calls, 3);
  });
  test('scan and retry send no account or image to the product server',
      () async {
    SharedPreferences.setMockInitialValues({});
    final service = BarcodeProducts(MockClient((req) async {
      expect(req.url.queryParameters,
          {'code': code, 'platform': 'app', 'input_method': 'scan'});
      expect(req.bodyBytes, isEmpty);
      return http.Response('{"item":null,"status":"not_found"}', 200);
    }), url, 'key', 'owner');
    expect(await service.find(code, scanned: true), isNull);
    expect(await service.find(code, scanned: true, refresh: true), isNull);
  });
  test('ambiguous and incomplete products are distinct from a miss', () async {
    for (final issue in ProductIssue.values) {
      final service = BarcodeProducts(
          MockClient((_) async => http.Response(
              jsonEncode({
                'item': null,
                'status': issue == ProductIssue.nameMismatch
                    ? 'ambiguous'
                    : issue.name,
                if (issue == ProductIssue.nameMismatch)
                  'reason': 'name_mismatch',
              }),
              200)),
          url,
          'key',
          'owner');
      await expectLater(service.find(code), throwsA(issue));
    }
  });
  test('Worker products and catalog routes do not send an API key', () async {
    SharedPreferences.setMockInitialValues({});
    final base = Uri.parse('http://127.0.0.1:55331/v1');
    final paths = <String>[];
    final client = MockClient((request) async {
      expect(request.headers['apikey'], isNull);
      expect(request.headers['authorization'], isNull);
      paths.add(request.url.path);
      return request.url.path == '/v1/products'
          ? http.Response('{"item":null,"status":"not_found"}', 200)
          : http.Response('[]', 200);
    });
    await BarcodeProducts(client, '$base', '', 'owner', useWorkerApi: true)
        .find(code);
    final catalog = MfdsRemote(client, base, '', useWorkerApi: true);
    await catalog.search('현미밥', 0, const FoodSearchFilter());
    await catalog.byCodes(['PTEST']);
    expect(paths, [
      '/v1/products',
      '/v1/foods/catalog',
      '/v1/foods/catalog/by-codes',
    ]);
  });
  test('invalid product results never become food', () async {
    final service = BarcodeProducts(
        MockClient((req) async => http.Response(
            '{"item":{"code":"96385074","source":"usda","name":"Different","unit":"g","kcal":0,"nutrients":{}}}',
            200)),
        url,
        'key',
        'c');
    expect(service.find(code), throwsFormatException);
  });
  test('a Supabase page persists across restarts and filtering works offline',
      () async {
    sqfliteFfiInit();
    sqflite.databaseFactory = databaseFactoryFfi;
    final dir = await Directory.systemTemp.createTemp('mfds-cache-');
    addTearDown(() => dir.delete(recursive: true));
    await databaseFactoryFfi.setDatabasesPath(dir.path);
    final client = MockClient((req) async {
      expect(req.url.path, '/rest/v1/rpc/search_mfds');
      expect(req.url.queryParameters['term'], '새상품');
      expect(req.url.queryParameters['store_mask'], '2');
      return http.Response.bytes(
          utf8.encode(jsonEncode([
            {
              'total': 1,
              'item': {
                'rid': 500001,
                'code': 'PTEST',
                'name': '새 상품',
                'search_name': '새상품',
                'groups': 4,
                'stores': 2,
                'basis': 100,
                'unit': 'g',
                'kcal': 234,
                'nutrients_z':
                    base64Encode(zlib.encode(utf8.encode('{"p":10.5,"na":0}'))),
              }
            }
          ])),
          200);
    });
    final online =
        MfdsFoodCatalog(remote: MfdsRemote(client, Uri.parse(url), 'key'));
    const filter = FoodSearchFilter(
        group: FoodGroup.packaged, store: ConvenienceStore.gs25);
    final match = await online.search('새 상품', offset: 0, filter: filter);
    expect(match.items.single.id, 'mfds:PTEST');
    await online.close();
    final offline = MfdsFoodCatalog(
        remote: MfdsRemote(MockClient((_) async => http.Response('', 503)),
            Uri.parse(url), 'key'));
    addTearDown(offline.close);
    final cached = await offline.search('새 상품', offset: 0, filter: filter);
    expect(cached.items.single.nutrients.perBasis[NutrientId.protein], 10.5);
    expect(
        (await offline.nutrientsByCodes(['PTEST']))['PTEST']!
            .nutrients
            .perBasis[NutrientId.sodium],
        0);
    expect(
        (await offline.search('김밥',
                offset: 0, filter: const FoodSearchFilter()))
            .items,
        isNotEmpty);
  });
}
