import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/config/app_config.dart';
import '../../../core/error/app_exception.dart';
import '../../../core/network/api_client.dart';
import '../../../core/providers/repository_providers.dart';
import '../domain/food_entry.dart';
import '../domain/food_nutrients.dart';
import '../domain/food_search_filter.dart';
import 'mfds_food_catalog.dart';

enum FoodSearchSource { catalog, live }

typedef FoodSearchPage = ({
  List<FoodReference> items,
  String query,
  FoodSearchSource source,
  int? nextPage,
  int? total,
});

final foodSearchRepositoryProvider = Provider<FoodSearchRepository>((ref) {
  final config = ref.watch(appConfigProvider);
  final catalog = MfdsFoodCatalog();
  ref.onDispose(() => unawaited(catalog.close()));
  if (!config.foodSearchConfigured) {
    return FoodSearchRepository(ref.watch(apiClientProvider), catalog: catalog);
  }
  final client = ApiClient(
    AppConfig(
      apiBaseUrl: config.foodSearchBaseUrl,
      defaultTimeout: config.defaultTimeout,
      supabaseUrl: '',
      supabaseAnonKey: '',
    ),
    extraHeaders: () => {'apikey': config.foodSearchPublishableKey},
  );
  ref.onDispose(client.dispose);
  return FoodSearchRepository(client, catalog: catalog);
});

class FoodSearchRepository {
  static const _mfdsPrefix = 'mfds:';
  final ApiClient _api;
  final MfdsFoodCatalog? _catalog;
  FoodSearchRepository(this._api, {MfdsFoodCatalog? catalog})
      : _catalog = catalog;

  Future<List<FoodReference>> search(String query) async =>
      (await _livePage(query)).items;

  Future<FoodSearchPage> searchPage(String query,
      {int page = 1,
      FoodSearchSource? source,
      FoodSearchFilter filter = const FoodSearchFilter()}) async {
    final catalog = _catalog;
    final trimmed = query.trim();
    if (trimmed.length > 80) throw ArgumentError('음식 이름을 80자 이하로 입력해 주세요.');
    if (page < 1) throw ArgumentError.value(page, 'page');
    if (catalog == null || source == FoodSearchSource.live) {
      if (trimmed.isEmpty || !filter.isUnfiltered) {
        return (
          items: <FoodReference>[],
          query: trimmed,
          source: FoodSearchSource.live,
          nextPage: null,
          total: null
        );
      }
      return _livePage(query, page: page);
    }
    final result = await catalog.search(trimmed,
        offset: (page - 1) * foodSearchPageSize, filter: filter);
    final rows = result.items;
    if (rows.isEmpty && filter.isUnfiltered && source == null) {
      final compact = normalizeFoodSearch(trimmed);
      if (compact.isNotEmpty) {
        if (page > 1) return _livePage(trimmed, page: page);
        final live = await _livePage(compact);
        if (live.items.isEmpty && live.nextPage == null && compact != trimmed) {
          return _livePage(trimmed);
        }
        return live;
      }
    }
    return (
      items: rows.take(foodSearchPageSize).toList(),
      query: trimmed,
      source: FoodSearchSource.catalog,
      nextPage: rows.length > foodSearchPageSize ? page + 1 : null,
      total: result.total,
    );
  }

  Future<FoodSearchPage> _livePage(String query, {int page = 1}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty || trimmed.length > 80) {
      throw ArgumentError('음식 이름을 1–80자로 입력해 주세요.');
    }
    if (page < 1) throw ArgumentError.value(page, 'page');
    final parameters = {'q': trimmed, if (page != 1) 'page': '$page'};
    final response = await _api.get(
      '/foods/search?${Uri(queryParameters: parameters).query}',
      timeout: const Duration(seconds: 12),
    );
    final items = response['items'];
    if (items is! List || items.length > 30) throw const ParseException();
    final effectiveQuery = response['query'] ?? trimmed;
    final nextPage = response['nextPage'];
    if (effectiveQuery is! String ||
        effectiveQuery.trim().isEmpty ||
        effectiveQuery.length > 80 ||
        (nextPage != null && (nextPage is! int || nextPage != page + 1))) {
      throw const ParseException();
    }
    final foods = items.map((raw) {
      if (raw is! Map<String, dynamic>) throw const ParseException();
      final quantity = raw['basisQuantity'];
      final calories = raw['basisCalories'];
      final unit = raw['unit'];
      for (final key in ['id', 'name', 'source']) {
        if (raw[key] is! String || (raw[key] as String).trim().isEmpty) {
          throw const ParseException();
        }
      }
      if (quantity is! num ||
          !quantity.isFinite ||
          quantity <= 0 ||
          calories is! num ||
          !calories.isFinite ||
          calories < 0 ||
          (unit != 'g' && unit != 'ml') ||
          (raw['manufacturer'] != null && raw['manufacturer'] is! String) ||
          (raw['sourceDate'] != null && raw['sourceDate'] is! String)) {
        throw const ParseException();
      }
      FoodServing? serving;
      final servingQuantity = raw['servingQuantity'];
      final servingDescription = raw['servingDescription'];
      final servingSource = raw['servingSource'];
      if (servingQuantity != null ||
          servingDescription != null ||
          servingSource != null) {
        if (servingQuantity is! num ||
            !servingQuantity.isFinite ||
            servingQuantity <= 0 ||
            !(calories * (servingQuantity / quantity)).isFinite ||
            calories * (servingQuantity / quantity) > 2147483647 ||
            servingDescription is! String ||
            servingDescription.trim().isEmpty ||
            !const {'DISH_ONE_SERVING', 'NUTRI_AMOUNT_SERVING'}
                .contains(servingSource)) {
          throw const ParseException();
        }
        serving = FoodServing(
            quantity: servingQuantity.toDouble(),
            description: servingDescription,
            source: servingSource as String);
      }
      return FoodReference(
        id: raw['id'] as String,
        name: raw['name'] as String,
        unit: unit as String,
        source: raw['source'] as String,
        basisQuantity: quantity.toDouble(),
        basisCalories: calories.toDouble(),
        manufacturer: raw['manufacturer'] as String?,
        sourceDate: raw['sourceDate'] as String?,
        serving: serving,
        nutrients: FoodNutrients.fromJson(raw['nutrients']),
      );
    }).toList();
    return (
      items: await _addCatalogNutrients(foods),
      query: effectiveQuery,
      source: FoodSearchSource.live,
      nextPage: nextPage as int?,
      total: null
    );
  }

  Future<List<FoodReference>> _addCatalogNutrients(
      List<FoodReference> foods) async {
    final catalog = _catalog;
    if (catalog == null) return foods;
    final codes = [
      for (final food in foods)
        if (food.id.startsWith(_mfdsPrefix) &&
            food.id.length > _mfdsPrefix.length)
          food.id.substring(_mfdsPrefix.length),
    ];
    if (codes.isEmpty) return foods;
    final Map<String, CatalogNutrients> matches;
    try {
      matches = await catalog.nutrientsByCodes(codes);
    } catch (_) {
      // Catalog enrichment is optional for a valid live response.
      return foods;
    }
    return foods.map((food) {
      if (!food.id.startsWith(_mfdsPrefix)) return food;
      final match = matches[food.id.substring(_mfdsPrefix.length)];
      if (match == null || match.unit != food.unit) return food;
      return food.withNutrients(food.nutrients.withFallback(match.nutrients,
          basisQuantity: food.basisQuantity,
          fallbackBasisQuantity: match.basisQuantity));
    }).toList();
  }
}
