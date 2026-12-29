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
      config.foodSearchPublishableKey, ref.watch(userIdentityProvider).userId,
      useWorkerApi: config.useWorkerApi);
});

bool validBarcode(String value) {
  if (!RegExp(r'^(?:\d{8}|\d{12,14})$').hasMatch(value)) return false;
  var sum = 0;
  for (var i = 0; i < value.length; i++) {
    sum += int.parse(value[value.length - 1 - i]) * (i.isOdd ? 3 : 1);
  }
  return sum > 0 && sum % 10 == 0;
}

enum ProductIssue implements Exception { incomplete, ambiguous, nameMismatch }

class ProductChoices implements Exception {
  const ProductChoices(this.items);
  final List<IncompleteProduct> items;

  static ProductChoices? parse(Object? value, String code) {
    if (value is! List || value.length < 2 || value.length > 8) return null;
    final items = <IncompleteProduct>[];
    for (final row in value) {
      final item = IncompleteProduct.parse(row, code);
      if (item == null || item.retired || item.reference?.byReport != true) {
        return null;
      }
      items.add(item);
    }
    return ProductChoices(List.unmodifiable(items));
  }
}

// A possible identity is deliberately separate from FoodReference. A hint
// cannot enter the food cache or the diary until the label has been reviewed.
class IncompleteProduct implements Exception {
  const IncompleteProduct._(this.code, this.name, this.manufacturer,
      this.category, this.retired, this.reference, this.nameMismatch);
  final bool nameMismatch;
  final String code, name, manufacturer, category;
  final bool retired;
  final BarcodeReference? reference;

  static IncompleteProduct? parse(Object? data, String code,
      {bool nameMismatch = false}) {
    if (data is! Map || data['code'] != code || data['retired'] is! bool) {
      return null;
    }
    for (final field in ['name', 'manufacturer', 'category']) {
      final value = data[field];
      if (value is! String ||
          value.length > 300 ||
          RegExp(r'[\x00-\x1f\x7f]').hasMatch(value)) {
        return null;
      }
    }
    final name = (data['name'] as String).trim();
    if (name.isEmpty) return null;
    final maker = (data['manufacturer'] as String).trim();
    return IncompleteProduct._(
        code,
        name,
        maker,
        (data['category'] as String).trim(),
        data['retired'],
        maker.isEmpty ? null : BarcodeReference.parse(data['reference']),
        nameMismatch);
  }
}

class BarcodeReference {
  const BarcodeReference._(
      this.basis, this.unit, this.kcal, this.macros, this.year, this.byReport);
  final double basis, kcal;
  final String unit;
  final Map<NutrientId, double> macros;
  final int year;
  final bool byReport;

  static BarcodeReference? parse(Object? value) {
    if (value is! Map) return null;
    final basis = value['basis'], kcal = value['kcal'], year = value['year'];
    final nutrients = value['nutrients'];
    bool amount(Object? v) => v is num && v.isFinite && v >= 0 && v <= 1000000;
    if (!amount(basis) ||
        basis == 0 ||
        basis > 10000 ||
        !amount(kcal) ||
        kcal > 9.2 * basis ||
        !const {'g', 'ml'}.contains(value['unit']) ||
        !const {'report', 'name'}.contains(value['match']) ||
        year is! int ||
        year < 1900 ||
        year > 2100 ||
        nutrients is! Map ||
        !['c', 'p', 'f'].every((k) => amount(nutrients[k]))) {
      return null;
    }
    return BarcodeReference._(
        basis.toDouble(),
        value['unit'],
        kcal.toDouble(),
        Map.unmodifiable({
          NutrientId.carbs: (nutrients['c'] as num).toDouble(),
          NutrientId.protein: (nutrients['p'] as num).toDouble(),
          NutrientId.fat: (nutrients['f'] as num).toDouble(),
        }),
        year,
        value['match'] == 'report');
  }
}

class BarcodeProducts {
  BarcodeProducts(this._client, this._base, this._key, this._owner,
      {bool useWorkerApi = false})
      : _useWorkerApi = useWorkerApi;
  final http.Client _client;
  final String _base, _key, _owner;
  final bool _useWorkerApi;

  String _storage(String code) =>
      'food.product.v1.${Uri.encodeComponent(_owner)}.${code.padLeft(14, '0')}';
  static const off = 'Open Food Facts · ODbL';
  static const usda = 'USDA FoodData Central';
  static const mfds = '식약처 식품영양성분DB · C005 바코드';

  Future<FoodReference?> find(String code,
      {bool refresh = false, bool scanned = false}) async {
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
    if (_base.isEmpty || (!_useWorkerApi && _key.isEmpty)) {
      throw const HttpException('Unavailable');
    }
    final url = Uri.parse('$_base/products').replace(queryParameters: {
      'code': code,
      'platform': 'app',
      'input_method': scanned ? 'scan' : 'manual',
    });
    final response = await _client.get(url, headers: {
      if (!_useWorkerApi) 'apikey': _key
    }).timeout(const Duration(seconds: 13));
    if (response.statusCode != 200 || response.bodyBytes.length > 64000) {
      throw const HttpException('Product unavailable');
    }
    final result = jsonDecode(utf8.decode(response.bodyBytes));
    if (result is! Map || !result.containsKey('item')) {
      throw const FormatException();
    }
    if (result['item'] == null) {
      switch (result['status']) {
        case 'ambiguous':
          if (result['reason'] == 'name_mismatch') {
            throw ProductIssue.nameMismatch;
          }
          if (result['reason'] == 'multiple') {
            final choices = ProductChoices.parse(result['candidates'], code);
            if (choices != null) throw choices;
          }
          throw ProductIssue.ambiguous;
        case 'incomplete':
          final hint = IncompleteProduct.parse(result['hint'], code,
              nameMismatch: result['reason'] == 'name_mismatch');
          if (hint != null) throw hint;
          throw ProductIssue.incomplete;
        case 'not_found':
          return null;
        default:
          throw const FormatException();
      }
    }
    if (result.containsKey('status') && result['status'] != 'found') {
      throw const FormatException();
    }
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
    final domestic = item['source'] == 'mfds';
    final basis = local || domestic ? item['basis'] : 100;
    if (domestic &&
        (item['unit'] == '회' ||
            (item['manufacturer'] != null && item['manufacturer'] is! String) ||
            (item['sourceDate'] != null && item['sourceDate'] is! String))) {
      throw const FormatException();
    }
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
      'mfds' => mfds,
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
        manufacturer: (domestic || local) && item['manufacturer'] is String
            ? item['manufacturer'] as String
            : null,
        sourceDate: domestic ? item['sourceDate'] as String? : null,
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
              mfds => 'mfds',
              _ => 'label'
            },
            'basis': food.basisQuantity,
            if (food.manufacturer != null) 'manufacturer': food.manufacturer,
            if (food.source == mfds) 'sourceDate': food.sourceDate,
            'kcal': food.basisCalories,
            'nutrients': food.nutrients.toJson(),
          }));
    } on Exception {
      return false;
    }
  }
}
