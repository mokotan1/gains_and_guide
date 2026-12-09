import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as path;
import 'package:sqflite/sqflite.dart';

import '../domain/food_entry.dart';
import '../domain/food_nutrients.dart';
import '../domain/food_search_filter.dart';

const _asset = 'assets/data/mfds_foods.sqlite.gz';
const _databaseName = 'mfds-foods-2026-11-25-v3.sqlite';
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

class MfdsFoodCatalog {
  MfdsFoodCatalog(
      {Future<Database> Function() openDatabase = _openBundledCatalog})
      : _openDatabase = openDatabase;

  final Future<Database> Function() _openDatabase;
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
    final order = key.isEmpty
        ? 'rowid'
        : 'CASE WHEN search_name = ?1 THEN 0 WHEN search_alias = ?1 THEN 1 '
            'WHEN instr(search_name, ?1) = 1 THEN 2 ELSE 3 END, '
            'length(search_name), rowid';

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
    return result;
  }

  Future<void> close() async {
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
      id: 'mfds:${row['code']}',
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

Future<Database> _openBundledCatalog() async {
  final directory = Directory(await getDatabasesPath());
  final databasePath = path.join(directory.path, _databaseName);
  if (!await File(databasePath).exists()) {
    await directory.create(recursive: true);
    final data = await rootBundle.load(_asset);
    final bytes =
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    await Isolate.run(() => _installCatalog(bytes, databasePath));
  }
  return openReadOnlyDatabase(databasePath, singleInstance: false);
}

Future<void> _installCatalog(Uint8List bytes, String destination) async {
  final target = File(destination);
  final temporary = await target.parent.createTemp('mfds-foods-');
  try {
    final unpacked = File(path.join(temporary.path, 'catalog.sqlite'));
    // The expanded v3 catalog is much larger than the gzip asset.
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
