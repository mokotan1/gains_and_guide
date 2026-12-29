import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../domain/food_search_filter.dart';

typedef CatalogRow = Map<String, Object?>;

/// Only public MFDS data crosses this boundary. No diary entries or auth session.
class MfdsRemote {
  MfdsRemote(this.client, this.base, this.publishableKey,
      {this.useWorkerApi = false});

  final http.Client client;
  final Uri base;
  final String publishableKey;
  final bool useWorkerApi;

  Future<List<dynamic>> _read(String path, Map<String, String> query) async {
    final url = base.replace(path: path, queryParameters: query);
    final response = await client.get(url, headers: {
      if (!useWorkerApi) 'apikey': publishableKey,
      'Accept': 'application/json',
    }).timeout(const Duration(seconds: 4));
    if (response.statusCode != 200 || response.bodyBytes.length > 2000000) {
      throw const HttpException('Catalog unavailable');
    }
    final data = jsonDecode(utf8.decode(response.bodyBytes));
    if (data is! List) throw const FormatException();
    return data;
  }

  CatalogRow _decode(Object? value) {
    if (value is! Map<String, dynamic> ||
        value['rid'] is! int ||
        value['nutrients_z'] is! String ||
        value['code'] is! String ||
        value['name'] is! String ||
        value['search_name'] is! String ||
        value['groups'] is! int ||
        value['stores'] is! int ||
        value['basis'] is! num ||
        value['basis'] <= 0 ||
        value['kcal'] is! num ||
        value['kcal'] < 0 ||
        !const {'g', 'ml'}.contains(value['unit']) ||
        (value['portion'] != null &&
            (value['portion'] is! num || value['evidence'] is! String))) {
      throw const FormatException();
    }
    final nutrients =
        utf8.decode(zlib.decode(base64Decode(value['nutrients_z'])));
    if (jsonDecode(nutrients) is! Map) throw const FormatException();
    return {...value, 'nutrients': nutrients}..remove('nutrients_z');
  }

  Future<({List<CatalogRow> rows, int? total})> search(
      String term, int offset, FoodSearchFilter filter) async {
    final result = await _read(
        useWorkerApi ? '/v1/foods/catalog' : '/rest/v1/rpc/search_mfds', {
      'term': term,
      'page_offset': '$offset',
      'group_mask': '${filter.group?.mask ?? 0}',
      'store_mask': '${filter.store?.mask ?? 0}',
    });
    if (result.length > 31 || result.any((row) => row is! Map)) {
      throw const FormatException();
    }
    final rows = [for (final row in result) _decode(row['item'])];
    final count = result.isEmpty ? 0 : result.first['total'];
    if (offset == 0 && count is! int) throw const FormatException();
    return (rows: rows, total: offset == 0 ? count as int : null);
  }

  Future<List<CatalogRow>> byCodes(List<String> codes) async {
    final safe =
        codes.where((c) => RegExp(r'^[A-Za-z0-9_-]{1,60}$').hasMatch(c));
    if (safe.isEmpty) return [];
    final rows = await _read(
        useWorkerApi
            ? '/v1/foods/catalog/by-codes'
            : '/rest/v1/mfds_food_catalog',
        {'code': 'in.(${safe.join(',')})'});
    return rows.map(_decode).toList();
  }
}
