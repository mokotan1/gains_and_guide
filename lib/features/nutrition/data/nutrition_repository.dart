import 'dart:convert';
import 'package:sqflite/sqflite.dart';

import '../../../core/database/database_helper.dart';
import '../domain/energy_budget.dart';
import '../domain/food_entry.dart';
import '../domain/food_nutrients.dart';
import '../domain/food_search_filter.dart';

class NutritionRepository {
  final DatabaseHelper _helper;
  NutritionRepository(this._helper);

  void _validateUser(String userId) {
    if (userId.trim().isEmpty) throw ArgumentError.value(userId, 'userId');
  }

  Future<List<FoodEntry>> getEntries(String userId, String date) async {
    _validateUser(userId);
    validateNutritionDate(date);
    final db = await _helper.database;
    final rows = await db.rawQuery('''
      SELECT f.*, r.nutrients_json AS recovered_nutrients
      FROM food_entries f LEFT JOIN food_nutrient_recovery r
        ON r.user_id=f.user_id AND r.entry_id=f.id AND f.nutrients_json IS NULL
      WHERE f.user_id=? AND f.date=? ORDER BY f.rowid
    ''', [userId, date]);
    return rows.map(_fromRow).toList();
  }

  Future<void> saveEntry(String userId, FoodEntry entry) async {
    _validateUser(userId);
    validateNutritionDate(entry.date);
    if (entry.id.trim().isEmpty || !nutritionMealCodes.contains(entry.meal)) {
      throw ArgumentError('음식 기록의 ID와 끼니가 필요합니다');
    }
    entry.calories; // 저장 전 계산 가능 여부를 검증한다.
    final values = <String, Object?>{
      'date': entry.date,
      'meal': entry.meal,
      'quantity': entry.quantity,
      ..._foodValues(entry.food),
    };
    final db = await _helper.database;
    await db.transaction((txn) async {
      // 동일 사용자/기록 ID만 수정한다. 재시도해도 중복 기록이 생기지 않는다.
      // Android API 26 includes SQLite 3.18, before ON CONFLICT DO UPDATE.
      final changed = await txn.update('food_entries', values,
          where: 'user_id = ? AND id = ?', whereArgs: [userId, entry.id]);
      if (changed == 0) {
        await txn.insert(
            'food_entries', {'user_id': userId, 'id': entry.id, ...values});
      }
    });
  }

  Future<List<FoodReference>> recentLabels(String userId) async {
    _validateUser(userId);
    final db = await _helper.database;
    final rows = await db.rawQuery('''
      SELECT * FROM food_entries WHERE rowid IN (
        SELECT max(rowid) FROM food_entries
        WHERE user_id = ? AND food_source = ?
        GROUP BY trim(food_name), food_unit, basis_quantity
      ) ORDER BY rowid DESC LIMIT 20
    ''', [userId, FoodReference.labelSource]);
    return rows.map(_foodFromRow).toList();
  }

  Future<List<FoodReference>> getFavoriteFoods(String userId) async {
    _validateUser(userId);
    final db = await _helper.database;
    final rows = await db.query('favorite_foods',
        where: 'user_id = ?', whereArgs: [userId], orderBy: 'rowid DESC');
    return rows.map(_foodFromRow).toList();
  }

  Future<void> setFavoriteFood(
      String userId, FoodReference food, bool favorite) async {
    _validateUser(userId);
    final db = await _helper.database;
    if (!favorite) {
      await db.delete('favorite_foods',
          where: 'user_id = ? AND food_id = ?', whereArgs: [userId, food.id]);
      return;
    }
    food.caloriesFor(food.basisQuantity);
    await db.insert(
      'favorite_foods',
      {
        'user_id': userId,
        ..._foodValues(food),
        'food_group_mask':
            food.groups.fold<int>(0, (mask, group) => mask | group.mask),
        'food_store_mask':
            food.stores.fold<int>(0, (mask, store) => mask | store.mask),
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Map<String, Object?> _foodValues(FoodReference food) {
    if (food.id.trim().isEmpty ||
        food.name.trim().isEmpty ||
        food.unit.trim().isEmpty ||
        food.source.trim().isEmpty) {
      throw ArgumentError('음식의 ID, 이름, 단위, 출처가 필요합니다');
    }
    if (food.serving != null &&
        food.caloriesFor(food.serving!.quantity) > 2147483647) {
      throw ArgumentError('1회량의 열량이 계산 범위를 초과했습니다');
    }
    return {
      'food_id': food.id,
      'food_name': food.name,
      'food_unit': food.unit,
      'food_source': food.source,
      'basis_quantity': food.basisQuantity,
      'basis_calories': food.basisCalories,
      'manufacturer': food.manufacturer,
      'source_date': food.sourceDate,
      'food_serving_json': _encodeServing(food.serving),
      'nutrients_json':
          food.nutrients.isEmpty ? null : jsonEncode(food.nutrients.toJson()),
    };
  }

  /// 식품 기준 정보는 그대로 두고, 사용자가 정한 동일 식품의 1회량만 재사용한다.
  Future<FoodServing?> getLatestUserServing(
      String userId, String foodId, String unit) async {
    _validateUser(userId);
    final db = await _helper.database;
    final rows = await db.query('food_entries',
        columns: ['food_serving_json'],
        where:
            'user_id = ? AND food_id = ? AND food_unit = ? AND food_serving_json LIKE ?',
        whereArgs: [userId, foodId, unit, '%"source":"user"%'],
        orderBy: 'date DESC, rowid DESC',
        limit: 20);
    for (final row in rows) {
      final serving = _decodeServing(row['food_serving_json']);
      if (serving?.isUserDefined ?? false) return serving;
    }
    return null;
  }

  String? _encodeServing(FoodServing? serving) {
    if (serving == null) return null;
    if (!serving.quantity.isFinite ||
        serving.quantity <= 0 ||
        serving.description.trim().isEmpty ||
        !FoodServing.sources.contains(serving.source)) {
      throw ArgumentError('1회량의 양, 설명과 출처를 확인해 주세요');
    }
    return jsonEncode({
      'quantity': serving.quantity,
      'description': serving.description,
      'source': serving.source,
    });
  }

  FoodServing? _decodeServing(Object? value,
      {double? basisQuantity, double? basisCalories}) {
    if (value is! String || value.isEmpty) return null;
    try {
      final decoded = jsonDecode(value);
      if (decoded is! Map<String, dynamic>) return null;
      final quantity = decoded['quantity'];
      final description = decoded['description'];
      final source = decoded['source'];
      if (quantity is! num ||
          !quantity.isFinite ||
          quantity <= 0 ||
          description is! String ||
          description.trim().isEmpty ||
          !FoodServing.sources.contains(source)) {
        return null;
      }
      if (basisQuantity != null && basisCalories != null) {
        final calories = basisCalories * (quantity / basisQuantity);
        if (!calories.isFinite || calories > 2147483647) return null;
      }
      return FoodServing(
          quantity: quantity.toDouble(),
          description: description,
          source: source as String);
    } catch (_) {
      // A damaged optional portion must not hide an otherwise valid old meal.
      return null;
    }
  }

  Future<void> deleteEntry(String userId, String id) async {
    _validateUser(userId);
    final db = await _helper.database;
    await db.delete('food_entries',
        where: 'user_id = ? AND id = ?', whereArgs: [userId, id]);
  }

  Future<int?> getDailyCalorieTarget(String userId) async {
    _validateUser(userId);
    final db = await _helper.database;
    final rows = await db.query('nutrition_settings',
        columns: ['daily_calorie_target'],
        where: 'user_id = ?',
        whereArgs: [userId],
        limit: 1);
    return rows.isEmpty ? null : rows.single['daily_calorie_target'] as int?;
  }

  Future<EnergyBudgetSettings> getEnergyBudgetSettings(String userId) async {
    _validateUser(userId);
    final db = await _helper.database;
    final rows = await db.query('nutrition_settings',
        where: 'user_id = ?', whereArgs: [userId], limit: 1);
    if (rows.isEmpty) return const EnergyBudgetSettings();
    final row = rows.single;
    return EnergyBudgetSettings(
      mode: IntakeTargetMode.values.asNameMap()[row['target_mode']] ??
          IntakeTargetMode.expenditureMinusDeficit,
      fixedTargetKcal: row['daily_calorie_target'] as int?,
      deficitKcal: row['deficit_kcal'] as int,
      baselineActivityFactor:
          (row['baseline_activity_factor'] as num).toDouble(),
    );
  }

  Future<void> setEnergyBudgetSettings(
      String userId, EnergyBudgetSettings settings) async {
    _validateTarget(settings.fixedTargetKcal);
    RangeError.checkValueInInterval(
        settings.deficitKcal, 0, 1000, 'deficitKcal');
    final factor = settings.baselineActivityFactor;
    if (!factor.isFinite || factor < 1.0 || factor > 1.6) {
      throw ArgumentError.value(factor, 'baselineActivityFactor');
    }
    await _writeSettings(userId, {
      'daily_calorie_target': settings.fixedTargetKcal,
      'target_mode': settings.mode.name,
      'deficit_kcal': settings.deficitKcal,
      'baseline_activity_factor': factor,
    });
  }

  Future<void> setDailyCalorieTarget(String userId, int? target) async {
    _validateTarget(target);
    await _writeSettings(userId, {'daily_calorie_target': target});
  }

  void _validateTarget(int? target) {
    if (target != null && target <= 0) {
      throw ArgumentError.value(target, 'target');
    }
  }

  Future<void> _writeSettings(
      String userId, Map<String, Object?> values) async {
    _validateUser(userId);
    final db = await _helper.database;
    await db.transaction((txn) async {
      final changed = await txn.update('nutrition_settings', values,
          where: 'user_id = ?', whereArgs: [userId]);
      if (changed == 0) {
        await txn.insert('nutrition_settings', {'user_id': userId, ...values});
      }
    });
  }

  Future<Set<String>> getRecordedDates(
      String userId, String start, String end) async {
    _validateUser(userId);
    validateNutritionDate(start);
    validateNutritionDate(end);
    if (start.compareTo(end) > 0) throw ArgumentError('시작일이 종료일보다 늦습니다');
    final db = await _helper.database;
    final rows = await db.rawQuery('''
      SELECT DISTINCT date FROM food_entries
      WHERE user_id = ? AND date >= ? AND date <= ? ORDER BY date
    ''', [userId, start, end]);
    return rows.map((row) => row['date'] as String).toSet();
  }

  FoodEntry _fromRow(Map<String, Object?> row) => FoodEntry(
        recoveredNutrients: row['recovered_nutrients'] == null
            ? null
            : FoodNutrients.fromJsonText(row['recovered_nutrients']),
        id: row['id'] as String,
        date: row['date'] as String,
        meal: row['meal'] as String,
        quantity: (row['quantity'] as num).toDouble(),
        food: _foodFromRow(row),
      );

  FoodReference _foodFromRow(Map<String, Object?> row) {
    final basisQuantity = (row['basis_quantity'] as num).toDouble();
    final basisCalories = (row['basis_calories'] as num).toDouble();
    final groups = row['food_group_mask'] as int? ?? 0;
    final stores = row['food_store_mask'] as int? ?? 0;
    return FoodReference(
      id: row['food_id'] as String,
      name: row['food_name'] as String,
      unit: row['food_unit'] as String,
      source: row['food_source'] as String,
      basisQuantity: basisQuantity,
      basisCalories: basisCalories,
      manufacturer: row['manufacturer'] as String?,
      sourceDate: row['source_date'] as String?,
      nutrients: FoodNutrients.fromJsonText(row['nutrients_json']),
      serving: _decodeServing(row['food_serving_json'],
          basisQuantity: basisQuantity, basisCalories: basisCalories),
      groups: {
        for (final group in FoodGroup.values)
          if (groups & group.mask != 0) group
      },
      stores: {
        for (final store in ConvenienceStore.values)
          if (stores & store.mask != 0) store
      },
    );
  }
}
