import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../../../core/providers/repository_providers.dart';
import 'mfds_remote.dart';
import 'catalog_filename.dart';
import '../domain/food_entry.dart';
import '../domain/food_nutrients.dart';
import '../domain/food_scan.dart';
import '../domain/food_search_filter.dart';

const _asset = 'assets/data/mfds_seed.sqlite.gz';
const foodSearchPageSize = 30;
final _searchSeparators = RegExp(
    r'[\s_\u00a0\u1680\u2000-\u200d\u2028\u2029\u202f\u205f\u3000\ufeff]+');

String normalizeFoodSearch(String value) =>
    value.toLowerCase().replaceAll(_searchSeparators, '');

typedef CatalogNutrients = ({
  FoodNutrients nutrients,
  double basisQuantity,
  String unit,
});

final mfdsFoodCatalogProvider = Provider<MfdsFoodCatalog>((ref) {
  final config = ref.watch(appConfigProvider);
  final endpoint = Uri.tryParse(config.foodSearchBaseUrl);
  MfdsRemote? remote;
  if (config.foodSearchConfigured &&
      endpoint != null &&
      (config.useWorkerApi ||
          (endpoint.scheme == 'https' && endpoint.path == '/functions/v1'))) {
    final client = http.Client();
    ref.onDispose(client.close);
    remote = MfdsRemote(client, endpoint, config.foodSearchPublishableKey,
        useWorkerApi: config.useWorkerApi);
  }
  final catalog = MfdsFoodCatalog(remote: remote);
  ref.onDispose(() => unawaited(catalog.close()));
  return catalog;
});

class MfdsFoodCatalog {
  static const _idPrefix = 'mfds:';

  MfdsFoodCatalog(
      {this.remote,
      Future<Database> Function() openDatabase = _openBundledCatalog})
      : _openDatabase = openDatabase;

  final MfdsRemote? remote;
  final Future<Database> Function() _openDatabase;

  Future<void> _remember(List<CatalogRow> rows) async {
    if (rows.isEmpty) return;
    try {
      final db = await _open();
      final batch = db.batch();
      for (final row in rows) {
        final data = {...row};
        final rid = data.remove('rid') as int;
        // The snapshot uses positive shared nutrient IDs. Cache rows own a
        // negative ID so refreshing one product cannot change another.
        batch.insert('catalog_nutrients',
            {'id': -rid, 'nutrients': data.remove('nutrients')},
            conflictAlgorithm: ConflictAlgorithm.replace);
        batch.insert(
            'catalog_foods', {...data, 'rowid': rid, 'nutrient_id': -rid},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await batch.commit(noResult: true);
      _profiles = null;
    } on Exception {
      // Disk full or cache locked. The online page is still usable.
    }
  }

  Future<Database>? _database;

  Future<Database> _open() async {
    final opening = _database ??= _openDatabase();
    try {
      return await opening;
    } catch (_) {
      if (identical(_database, opening)) _database = null;
      rethrow;
    }
  }

  Future<({List<FoodReference> items, int? total})> search(String query,
      {required int offset, required FoodSearchFilter filter}) async {
    final key = normalizeFoodSearch(query);
    final server = remote;
    if (server != null) {
      try {
        final page = await server.search(key, offset, filter);
        if (page.rows.isNotEmpty || offset > 0) {
          final items = page.rows.map(_reference).toList();
          await _remember(page.rows);
          return (items: items, total: page.total);
        }
      } on Exception {
        // Offline, quota or transient server failure. Search the local snapshot.
      }
    }
    final group = filter.group;
    final store = filter.store;
    final where = <String>[
      if (key.isNotEmpty)
        '(instr(search_name, ?1) > 0 OR instr(search_alias, ?1) > 0)',
      if (group != null) '(groups & ${group.mask}) != 0',
      if (store != null) '(stores & ${store.mask}) != 0',
    ];
    final predicate = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
    final arguments = <Object?>[if (key.isNotEmpty) key];
    final natural = FoodGroup.natural.mask;
    final packaged = FoodGroup.packaged.mask;
    // Match the ingredient segment in names such as 토마토_방울토마토_생것.
    // Prefer the weighed entry when an unbranded exact match has both units.
    final order = key.isEmpty
        ? 'rowid'
        : '''
          CASE WHEN (groups & $natural) != 0 AND (groups & $packaged) = 0
                    AND (search_name = ?1 OR search_alias = ?1
                         OR instr(name, '_' || ?1 || '_생것') > 0
                         OR name = ?1 || '_생것') THEN 0
               WHEN search_name = ?1 THEN 1
               WHEN search_alias = ?1 THEN 2
               WHEN instr(search_name, ?1) = 1 THEN 3 ELSE 4 END,
          CASE WHEN search_name = ?1 AND (groups & $packaged) = 0
                    AND manufacturer IS NULL AND unit = 'g' THEN 0 ELSE 1 END,
          length(search_name), rowid
          ''';

    final db = await _open();
    // Rank the page using the catalog's search-key index before reading food
    // records. A search can scan the index without reading nutrient JSON.
    final rows = await db.rawQuery('''
      SELECT code, name, groups, stores, basis, unit, kcal, portion, evidence,
             manufacturer, source_date, nutrients
      FROM foods
      WHERE rowid IN (
        SELECT rowid FROM catalog_foods
        $predicate
        ORDER BY $order
        LIMIT ? OFFSET ?
      )
      ORDER BY $order
    ''', [...arguments, foodSearchPageSize + 1, offset]);
    final total = offset == 0
        ? (await db.rawQuery(
                'SELECT count(*) AS total FROM catalog_foods $predicate',
                arguments))
            .single['total'] as int
        : null;
    return (items: rows.map(_reference).toList(), total: total);
  }

  Future<List<_MacroRow>>? _profiles;

  /// Rank across the local catalog, including foods with no printed portion.
  /// Do not assume SQLite JSON functions exist on older Android devices.
  Future<List<FoodReference>> matchMacros(MacroProfile target) async {
    final db = await _open();
    final pending = _profiles ??= _loadProfiles(db);
    final List<_MacroRow> profiles;
    try {
      profiles = await pending;
    } catch (_) {
      if (identical(_profiles, pending)) _profiles = null;
      rethrow;
    }
    final ids = _closestProfiles(profiles, target);
    if (ids.isEmpty) return [];
    final rows = await db.query('foods',
        where: 'rowid IN (${List.filled(ids.length, '?').join(',')})',
        whereArgs: ids);
    final byId = {for (final row in rows) row['rowid']: row};
    final seen = <String>{};
    final matches = <FoodReference>[];
    for (final id in ids) {
      final row = byId[id];
      if (row == null) continue;
      final food = _reference(row);
      if (!labelMacros.every(food.nutrients.has)) continue;
      if (!seen.add(normalizeFoodSearch(food.name))) continue;
      matches.add(food);
      if (matches.length == 6) break;
    }
    return matches;
  }

  /// Bound the rows transferred from SQLite before ranking by measured
  /// macronutrients. This runs only when the user asks for suggestions.
  Future<List<FoodReference>> similarTo(FoodReference label) async {
    if (!const {'g', 'ml'}.contains(label.unit) ||
        label.basisQuantity <= 0 ||
        label.nutrients.perBasis.isEmpty) {
      return [];
    }
    final kcal = label.basisCalories * 100 / label.basisQuantity;
    final db = await _open();
    final rows = await db.rawQuery('''
      SELECT * FROM foods WHERE rowid IN (
        SELECT rowid FROM catalog_foods
        WHERE unit = ? AND basis > 0 AND nutrient_id IS NOT NULL
          AND kcal * 100.0 / basis BETWEEN ? AND ?
        ORDER BY abs(kcal * 100.0 / basis - ?), rowid LIMIT 512
      )
    ''',
        [label.unit, kcal - (kcal + 20) * .18, kcal + (kcal + 20) * .18, kcal]);
    final ranked = <(double, FoodReference)>[];
    for (final row in rows) {
      final candidate = _reference(row);
      final score = similarFoodScore(label, candidate);
      if (score != null &&
          labelNutrients.any((id) =>
              !label.nutrients.has(id) && candidate.nutrients.has(id))) {
        ranked.add((score, candidate));
      }
    }
    ranked.sort((a, b) => a.$1.compareTo(b.$1));
    final seen = <String>{};
    return ranked
        .map((e) => e.$2)
        .where((e) => seen.add(e.name))
        .take(3)
        .toList();
  }

  Future<Map<String, CatalogNutrients>> nutrientsByCodes(
      List<String> codes) async {
    final unique = codes.toSet().toList();
    if (unique.isEmpty) return {};
    final db = await _open();
    final result = <String, CatalogNutrients>{};
    // Stay below the parameter limit of older Android SQLite versions.
    const batchSize = 900;
    for (var offset = 0; offset < unique.length; offset += batchSize) {
      final batch = unique.skip(offset).take(batchSize).toList();
      final rows = await db.query(
        'foods',
        columns: ['code', 'basis', 'unit', 'nutrients'],
        where: 'code IN (${List.filled(batch.length, '?').join(',')})',
        whereArgs: batch,
      );
      for (final row in rows) {
        result[row['code'] as String] = (
          nutrients: FoodNutrients.fromJsonText(row['nutrients']),
          basisQuantity: (row['basis'] as num).toDouble(),
          unit: row['unit'] as String,
        );
      }
    }
    final server = remote;
    if (server != null) {
      final missing = unique.where((c) => !result.containsKey(c)).toList();
      for (var i = 0; i < missing.length; i += 30) {
        try {
          final rows = await server.byCodes(missing.skip(i).take(30).toList());
          await _remember(rows);
          for (final row in rows) {
            result[row['code'] as String] = (
              nutrients: FoodNutrients.fromJsonText(row['nutrients']),
              basisQuantity: (row['basis'] as num).toDouble(),
              unit: row['unit'] as String,
            );
          }
        } on Exception {
          break; // Keep any local values already available.
        }
      }
    }
    return result;
  }

  Future<Map<(String, String), CatalogNutrients>> nutrientsForFoods(
      Iterable<FoodReference> foods) async {
    final codes = [
      for (final food in foods)
        if (food.id.startsWith(_idPrefix) && food.id.length > _idPrefix.length)
          food.id.substring(_idPrefix.length),
    ];
    try {
      final matches = await nutrientsByCodes(codes);
      return {
        for (final entry in matches.entries)
          ('$_idPrefix${entry.key}', entry.value.unit): entry.value,
      };
    } catch (_) {
      // The saved record or live search response is usable without the catalog.
      return {};
    }
  }

  Future<void> close() async {
    _profiles = null;
    final pending = _database;
    _database = null;
    if (pending == null) return;
    final Database db;
    try {
      db = await pending;
    } catch (_) {
      return;
    }
    await db.close();
  }

  static FoodReference _reference(Map<String, Object?> row) {
    final portion = row['portion'] as num?;
    final groups = row['groups'] as int;
    final stores = row['stores'] as int;
    return FoodReference(
      id: '$_idPrefix${row['code']}',
      name: row['name'] as String,
      unit: row['unit'] as String,
      basisQuantity: (row['basis'] as num).toDouble(),
      basisCalories: (row['kcal'] as num).toDouble(),
      source: '식품의약품안전처 식품영양성분DB',
      manufacturer: row['manufacturer'] as String?,
      sourceDate: row['source_date'] as String?,
      nutrients: FoodNutrients.fromJsonText(row['nutrients']),
      groups: {
        for (final group in FoodGroup.values)
          if (groups & group.mask != 0) group
      },
      stores: {
        for (final store in ConvenienceStore.values)
          if (stores & store.mask != 0) store
      },
      serving: portion == null
          ? null
          : FoodServing(
              quantity: portion.toDouble(),
              description: row['evidence'] as String,
              source: FoodServing.catalogSource,
            ),
    );
  }
}

typedef _MacroRow = (int, MacroProfile);

Future<List<_MacroRow>> _loadProfiles(Database db) async {
  final profiles = <_MacroRow>[];
  var last = 0;
  const page = 4096;
  while (true) {
    final rows = await db.rawQuery('''
      SELECT rowid, nutrients, kcal, COALESCE(portion, basis) / basis AS scale
      FROM foods WHERE rowid > ? AND basis > 0 AND nutrients IS NOT NULL
      ORDER BY rowid LIMIT ?
    ''', [last, page]);
    if (rows.isEmpty) break;
    profiles.addAll(await Isolate.run(() => _decodeProfiles(rows)));
    if (rows.length < page) break;
    last = rows.last['rowid'] as int;
  }
  return profiles;
}

List<_MacroRow> _decodeProfiles(List<Map<String, Object?>> rows) {
  final profiles = <_MacroRow>[];
  for (final row in rows) {
    try {
      final data = jsonDecode(row['nutrients'] as String);
      if (data is! Map) continue;
      final scale = row['scale'] as num;
      num? amount(String key) =>
          data[key] is num ? (data[key] as num) * scale : null;
      final profile =
          MacroProfile.fromGrams(amount('c'), amount('p'), amount('f'));
      if (profile == null) continue;
      // Some catalog rows contain placeholder zeros. Allow rounding and
      // fibre, but skip internally inconsistent profiles for suggestions.
      final kcal = row['kcal'] as num;
      final gap = (profile.energy / scale - kcal).abs();
      if (kcal <= 0 || (gap > 5 && gap > kcal * .20)) continue;
      profiles.add((row['rowid'] as int, profile));
    } on FormatException {
      continue;
    }
  }
  return profiles;
}

List<int> _closestProfiles(List<_MacroRow> profiles, MacroProfile target) {
  // Leave room for multiple brands and duplicate g/ml entries of one food.
  const limit = 64;
  final best = <(double, int)>[];
  for (final (id, profile) in profiles) {
    final score = target.distanceTo(profile);
    if (score == null || (best.length == limit && score >= best.last.$1)) {
      continue;
    }
    final index = best.indexWhere((entry) => entry.$1 > score);
    best.insert(index < 0 ? best.length : index, (score, id));
    if (best.length > limit) best.removeLast();
  }
  return [for (final entry in best) entry.$2];
}

Future<Database> _openBundledCatalog() async {
  final directory = Directory(await getDatabasesPath());
  final databasePath = path.join(directory.path, catalogFilename);
  if (!await File(databasePath).exists()) {
    await directory.create(recursive: true);
    final data = await rootBundle.load(_asset);
    final bytes =
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    await Isolate.run(() => _installCatalog(bytes, databasePath));
  }
  return openDatabase(databasePath, singleInstance: false);
}

Future<void> _installCatalog(Uint8List bytes, String destination) async {
  final target = File(destination);
  final temporary = await target.parent.createTemp('mfds-foods-');
  try {
    final unpacked = File(path.join(temporary.path, 'catalog.sqlite'));
    // Compatible with existing v3 installations, including full offline copies.
    await _compressedChunks(bytes)
        .transform(gzip.decoder)
        .pipe(unpacked.openWrite());
    if (!await target.exists()) {
      try {
        await unpacked.rename(destination);
      } on FileSystemException {
        if (!await target.exists()) rethrow;
      }
    }
  } finally {
    await temporary.delete(recursive: true);
  }
}

Stream<List<int>> _compressedChunks(Uint8List bytes) async* {
  const chunkSize = 32 * 1024;
  for (var start = 0; start < bytes.length; start += chunkSize) {
    final end = (start + chunkSize).clamp(0, bytes.length);
    yield Uint8List.sublistView(bytes, start, end);
  }
}
