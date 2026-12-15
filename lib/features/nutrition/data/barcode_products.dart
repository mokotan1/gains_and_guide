import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/providers/repository_providers.dart';
import '../domain/food_entry.dart';
import '../domain/food_nutrients.dart';

final barcodeProductsProvider = Provider<BarcodeProducts>((ref) {
  final config = ref.watch(appConfigProvider);
  final client = http.Client();
  ref.onDispose(client.close);
  return BarcodeProducts(client, config.foodSearchBaseUrl,
      config.foodSearchPublishableKey, ref.watch(userIdentityProvider).userId);
});

bool validBarcode(String value) {
  if (!RegExp(r'^(?:\d{8}|\d{12,14})$').hasMatch(value)) return false;
  var sum = 0;
  for (var i = 0; i < value.length; i++) {
    sum += int.parse(value[value.length - 1 - i]) * (i.isOdd ? 3 : 1);
  }
  return sum > 0 && sum % 10 == 0;
}

class BarcodeProducts {
  BarcodeProducts(this._client, this._base, this._key, this._owner);
  final http.Client _client;
  final String _base, _key, _owner;

  String _storage(String code) =>
      'food.product.v1.${Uri.encodeComponent(_owner)}.${code.padLeft(14, '0')}';
  static const off = 'Open Food Facts · ODbL';
  static const usda = 'USDA FoodData Central';

  Future<FoodReference?> find(String code, {bool refresh = false}) async {
    if (!validBarcode(code)) throw const FormatException();
    if (!refresh) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(_storage(code));
        if (raw != null) return _decode(jsonDecode(raw), code, local: true);
      } on Exception {
        // A damaged local entry can be replaced with a newly confirmed one.
      }
    }
    if (_base.isEmpty || _key.isEmpty) throw const HttpException('Unavailable');
    final url =
        Uri.parse('$_base/products').replace(queryParameters: {'code': code});
    final response = await _client.get(url,
        headers: {'apikey': _key}).timeout(const Duration(seconds: 10));
    if (response.statusCode != 200 || response.bodyBytes.length > 64000) {
      throw const HttpException('Product unavailable');
    }
    final result = jsonDecode(utf8.decode(response.bodyBytes));
    if (result is! Map || !result.containsKey('item')) {
      throw const FormatException();
    }
    if (result['item'] == null) return null;
    return _decode(result['item'], code, local: false);
  }

  FoodReference _decode(dynamic item, String code, {required bool local}) {
    if (item is! Map ||
        item['code'] is! String ||
        !validBarcode(item['code']) ||
        (item['code'] as String).padLeft(14, '0') != code.padLeft(14, '0') ||
        item['name'] is! String ||
        (item['name'] as String).trim().isEmpty ||
        !const {'g', 'ml', '회'}.contains(item['unit']) ||
        item['nutrients'] is! Map) {
      throw const FormatException();
    }
    final kcal = item['kcal'];
    final basis = local ? item['basis'] : 100;
    if (kcal is! num ||
        !kcal.isFinite ||
        kcal < 0 ||
        basis is! num ||
        !basis.isFinite ||
        basis <= 0) {
      throw const FormatException();
    }
    final source = switch (item['source']) {
      'off' => off,
      'usda' => usda,
      'label' when local => FoodReference.labelSource,
      _ => throw const FormatException(),
    };
    return FoodReference(
        id: 'barcode:${code.padLeft(14, '0')}',
        name: item['name'],
        source: source,
        unit: item['unit'],
        basisQuantity: basis.toDouble(),
        basisCalories: kcal.toDouble(),
        nutrients: FoodNutrients.fromJson(item['nutrients']),
        serving: source == FoodReference.labelSource
            ? FoodServing(
                quantity: basis.toDouble(),
                description: '$basis ${item['unit']}',
                source: FoodServing.labelSource)
            : null);
  }

  // Only a user-confirmed product is remembered. Never store OCR text or photos.
  Future<bool> remember(String code, FoodReference food) async {
    if (!validBarcode(code)) return false;
    try {
      final prefs = await SharedPreferences.getInstance();
      return await prefs.setString(
          _storage(code),
          jsonEncode({
            'code': code,
            'name': food.name,
            'unit': food.unit,
            'source': switch (food.source) {
              off => 'off',
              usda => 'usda',
              _ => 'label'
            },
            'basis': food.basisQuantity,
            'kcal': food.basisCalories,
            'nutrients': food.nutrients.toJson(),
          }));
    } on Exception {
      return false;
    }
  }
}
