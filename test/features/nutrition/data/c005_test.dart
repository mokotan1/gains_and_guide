import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/config/app_config.dart';
import 'package:gains_and_guide/features/nutrition/data/barcode_products.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const code = '8801007001647';
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('국내 제품의 기준량과 출처를 보존하고 모호한 빈 응답은 미등록으로 처리하지 않는다', () async {
    var calls = 0;
    final products = BarcodeProducts(MockClient((req) async {
      calls++;
      if (calls > 1) return http.Response('{"item":null}', 200);
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'status': 'found',
            'item': {
              'code': code,
              'name': '제품',
              'manufacturer': '제조사',
              'source': 'mfds',
              'unit': 'ml',
              'basis': 230,
              'kcal': 150,
              'nutrients': {'na': 10},
            }
          })),
          200);
    }), 'https://example.test', 'key', 'test');
    final item = (await products.find(code, scanned: true))!;
    expect(item.caloriesFor(115), 75);
    expect(await products.remember(code, item), isTrue);
    final cached = (await products.find('0$code'))!;
    expect(cached.source, BarcodeProducts.mfds);
    expect(cached.manufacturer, '제조사');
    expect(cached.basisQuantity, 230);
    expect(calls, 1);
    await expectLater(
        products.find(code, refresh: true), throwsFormatException);
  });

  test('서울 운영 DB에서 스캔과 직접 입력으로 햇반을 조회한다', () async {
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previous);
    final config = AppConfig.fromEnvironment();
    final client = http.Client();
    addTearDown(client.close);
    final products = BarcodeProducts(client, config.foodSearchBaseUrl,
        config.foodSearchPublishableKey, 'test');
    for (final scanned in [false, true]) {
      final item = (await products.find(code, scanned: scanned))!;
      expect(item.name, '햇반');
      expect(item.source, BarcodeProducts.mfds);
      expect(item.caloriesFor(210), 315);
    }
  }, skip: !const bool.fromEnvironment('LIVE_FOOD_API'));
}
