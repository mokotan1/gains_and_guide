import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../../core/data/exercise_name_ko.dart';
import '../../../core/database/database_helper.dart';
import '../../nutrition/domain/energy_budget.dart';
import '../../nutrition/domain/food_entry.dart';
import '../../nutrition/domain/food_nutrients.dart';

typedef _Json = Map<String, dynamic>;
typedef _Row = Map<String, Object?>;

/// Exchanges only confirmed strength sets, meal snapshots and intake settings.
/// The signed-in account never selects or changes the local SQLite owner.
class LocalRecords {
  const LocalRecords(this._helper);
  final DatabaseHelper _helper;

  Future<List<Map<String, dynamic>>> read(String owner, String date) async {
    _checkOwner(owner);
    validateNutritionDate(date);
    final db = await _helper.database;
    return db.transaction((tx) => _read(tx, owner, date));
  }

  Future<List<_Json>> _read(Transaction tx, String owner, String date) async {
    final extras = (await tx.rawQuery("""
      SELECT name FROM sqlite_master WHERE type='table'
      AND name IN ('exchange_food','exchange_strength')
    """)).map((row) => row['name']).toSet();
    final goal = await tx.query('nutrition_settings',
        where: 'user_id = ?', whereArgs: [owner], limit: 1);
    final foodMeta = extras.contains('exchange_food');
    final food = await tx.rawQuery('''
      SELECT f.*, ${foodMeta ? 'm.barcode,m.custom,m.entry_id' : 'null as entry_id'}
      FROM resolved_food_entries f
      ${foodMeta ? 'LEFT JOIN exchange_food m ON m.user_id=f.user_id AND m.entry_id=f.id AND m.food_id=f.food_id' : ''}
      WHERE f.user_id=? AND f.date=? ORDER BY f.id
    ''', [owner, date]);
    final strengthMeta = extras.contains('exchange_strength');
    final rows = await tx.rawQuery('''
      SELECT h.name,h.date,h.weight,h.reps,t.session_id,t.set_id,
        c.activity_timing_json
        ${strengthMeta ? ',m.exercise_id,m.started_at' : ''}
      FROM workout_history h
      JOIN set_timing t ON t.history_id=h.id
      LEFT JOIN workout_session_commits c
        ON c.user_id=h.user_id AND c.session_id=t.session_id AND c.date=?
      ${strengthMeta ? 'LEFT JOIN exchange_strength m ON m.history_id=h.id' : ''}
      WHERE h.user_id=? AND substr(h.date,1,10)=? AND h.reps>0
        AND length(trim(h.name))>0 AND h.weight IS NOT NULL
      ORDER BY h.id
    ''', [date, owner, date]);
    return [
      if (goal.isNotEmpty)
        _record('goal', 'goal', '1970-01-01', {
          'mode': goal.single['target_mode'],
          'factor': goal.single['baseline_activity_factor'],
          'deficit': goal.single['deficit_kcal'],
          if (goal.single['daily_calorie_target'] case final int target)
            'fixed': target,
        }),
      for (final row in food) _food(row, date),
      ..._workouts(rows, date),
    ];
  }

  /// [expectedLocal] is the snapshot displayed at confirmation time. An empty
  /// map requires a new record. Passing null skips the optional comparison.
  Future<void> importRecord(String owner, Map<String, dynamic> record,
      {Map<String, dynamic>? expectedLocal}) async {
    _checkOwner(owner);
    _keys(record, const {'kind', 'date', 'id', 'data', 'version'});
    final kind = _text(record['kind'], 12);
    final date = _text(record['date'], 10);
    validateNutritionDate(date);
    final id = _text(record['id'], 128);
    _integer(record['version'], 1, 2147483647);
    final data = _object(record['data']);
    final db = await _helper.database;
    await db.transaction((tx) async {
      if (expectedLocal != null) {
        final current = (await _read(tx, owner, date))
            .where((row) => row['kind'] == kind && row['id'] == id);
        if (!_equal(
            current.isEmpty ? const {} : current.single, expectedLocal)) {
          throw StateError('기기에 저장된 기록이 바뀌었어요. 다시 조회해 주세요.');
        }
        // Reimporting an unchanged meal must not clear daily completion or
        // discard its separately recovered nutrient provenance.
        if (kind == 'food' &&
            current.isNotEmpty &&
            _equal(current.single['data'], data)) {
          return;
        }
      }
      switch (kind) {
        case 'workout':
          await _importWorkout(tx, owner, id, date, data);
        case 'food':
          await _importFood(tx, owner, id, date, data);
        case 'goal':
          if (id != 'goal' || date != '1970-01-01') _invalid();
          await _importGoal(tx, owner, data);
        default:
          _invalid();
      }
    });
  }
}

_Json _record(String kind, String id, String date, _Json data) =>
    {'kind': kind, 'id': id, 'date': date, 'data': data};

_Json _food(_Row row, String date) {
  final id = row['food_id'] as String;
  final source = row['food_source'];
  final imported = row['entry_id'] != null;
  final code = imported
      ? row['barcode']
      : id.startsWith('barcode:')
          ? id.substring(8)
          : null;
  final custom = imported
      ? row['custom']
      : const {
          FoodReference.customSource,
          FoodReference.labelSource,
          '제품 영양표시 직접입력'
        }.contains(source)
          ? 1
          : null;
  final portion = _decode(row['food_serving_json'])?['quantity'];
  return _record('food', row['id'] as String, date, {
    'meal': row['meal'],
    'quantity': row['quantity'],
    'food': {
      'id': id,
      'name': row['food_name'],
      'source': source,
      'unit': row['food_unit'],
      'basis': row['basis_quantity'],
      'kcal': row['basis_calories'],
      'nutrients':
          FoodNutrients.fromJsonText(row['effective_nutrients_json']).toJson(),
      if (portion is num && portion.isFinite && portion > 0) 'portion': portion,
      if (code is String && _barcode.hasMatch(code)) 'barcode': code,
      if (custom != null) 'custom': custom == 1,
      if (row['manufacturer'] case final String m when m.trim().isNotEmpty)
        'manufacturer': m,
      if (row['source_date'] case final String d when d.trim().isNotEmpty)
        'sourceDate': d,
    }
  });
}

Future<void> _importFood(
    Transaction tx, String owner, String id, String date, _Json data) async {
  _keys(data, const {'meal', 'quantity', 'food'});
  if (!nutritionMealCodes.contains(data['meal'])) _invalid();
  final quantity = _number(data['quantity'], 1e-6, 1e7);
  final f = _object(data['food']);
  _keys(f, const {
    'id',
    'name',
    'source',
    'unit',
    'basis',
    'kcal',
    'nutrients',
    'portion',
    'custom',
    'barcode',
    'manufacturer',
    'sourceDate'
  });
  final foodId = _text(f['id'], 256);
  final basis = _number(f['basis'], 1e-6, 1e7);
  final kcal = _number(f['kcal'], 0, 1e7);
  if (!const {'g', 'ml', '회'}.contains(f['unit']) ||
      kcal * quantity > 2147483647 * basis) {
    _invalid();
  }
  if (f.containsKey('custom') && f['custom'] is! bool) _invalid();
  if (f.containsKey('barcode') && !_barcode.hasMatch(_text(f['barcode'], 14))) {
    _invalid();
  }
  final nutrients = _object(f['nutrients']);
  final valid = FoodNutrients.fromJson(nutrients).toJson();
  if (!_equal(valid, nutrients)) _invalid();
  final portion =
      f.containsKey('portion') ? _number(f['portion'], 1e-6, 1e7) : null;
  if (portion != null && portion * kcal > 2147483647 * basis) _invalid();
  final values = {
    'meal': data['meal'],
    'quantity': quantity,
    'food_id': foodId,
    'food_name': _text(f['name'], 200),
    'food_unit': f['unit'],
    'food_source': _text(f['source'], 256),
    'basis_quantity': basis,
    'basis_calories': kcal,
    'manufacturer':
        f.containsKey('manufacturer') ? _text(f['manufacturer'], 256) : null,
    'source_date':
        f.containsKey('sourceDate') ? _text(f['sourceDate'], 64) : null,
    'nutrients_json': valid.isEmpty ? null : jsonEncode(valid),
    'food_serving_json': portion == null
        ? null
        : jsonEncode({
            'quantity': portion,
            'description': '$portion ${f['unit']}',
            'source': 'user',
          }),
  };
  final existing = await tx.query('food_entries',
      columns: ['date'], where: 'user_id=? AND id=?', whereArgs: [owner, id]);
  if (existing.isEmpty) {
    await tx.insert(
        'food_entries', {'user_id': owner, 'id': id, 'date': date, ...values});
  } else {
    if (existing.single['date'] != date) {
      throw StateError('같은 식사 ID가 다른 날짜에 저장돼 있어요.');
    }
    await tx.update('food_entries', values,
        where: 'user_id=? AND id=? AND date=?', whereArgs: [owner, id, date]);
  }
  // Keep the original barcode length and optional custom flag without
  // changing the nutrition repository's snapshot format.
  await tx.execute('''CREATE TABLE IF NOT EXISTS exchange_food (
    user_id TEXT NOT NULL,entry_id TEXT NOT NULL,food_id TEXT NOT NULL,
    barcode TEXT,custom INTEGER,PRIMARY KEY(user_id,entry_id),
    FOREIGN KEY(user_id,entry_id) REFERENCES food_entries(user_id,id) ON DELETE CASCADE
  )''');
  await tx.insert(
      'exchange_food',
      {
        'user_id': owner,
        'entry_id': id,
        'food_id': foodId,
        'barcode': f['barcode'],
        'custom': f['custom'] == null
            ? null
            : f['custom'] == true
                ? 1
                : 0,
      },
      conflictAlgorithm: ConflictAlgorithm.replace);
}

Future<void> _importGoal(Transaction tx, String owner, _Json data) async {
  _keys(data, const {'mode', 'factor', 'deficit', 'fixed'});
  if (!IntakeTargetMode.values.asNameMap().containsKey(data['mode'])) {
    _invalid();
  }
  final values = {
    'target_mode': data['mode'],
    'baseline_activity_factor': _number(data['factor'], 1, 1.6),
    'deficit_kcal': _integer(data['deficit'], 0, 1000),
    'daily_calorie_target':
        data.containsKey('fixed') ? _integer(data['fixed'], 1, 1000000) : null,
  };
  if (await tx.update('nutrition_settings', values,
          where: 'user_id=?', whereArgs: [owner]) ==
      0) {
    await tx.insert('nutrition_settings', {'user_id': owner, ...values});
  }
}

List<_Json> _workouts(List<_Row> rows, String date) {
  final grouped = <String, List<_Row>>{};
  // Before v31 there is no reliable set-to-session mapping. Keep the legacy
  // day together under its first persistent set UUID instead of guessing one.
  String? legacy;
  for (final row in rows) {
    final session = row['session_id'] as String?;
    final key = session != null && session.trim().isNotEmpty
        ? session
        : (legacy ??= 'legacy-${row['set_id']}');
    (grouped[key] ??= []).add(row);
  }
  return [
    for (final entry in grouped.entries)
      _record('workout', entry.key, date, {
        'started_at': _started(entry.value.first, date),
        'sets': [
          for (final row in entry.value)
            {
              'id': row['set_id'],
              'exercise_id': row['exercise_id'] ??
                  ExerciseNameKo.reverse(row['name'] as String),
              'name': row['exercise_id'] != null
                  ? row['name']
                  : ExerciseNameKo.get(row['name'] as String),
              'kg': row['weight'],
              'reps': row['reps'],
            }
        ]
      })
  ];
}

String _started(_Row row, String date) {
  if (row['started_at'] case final String imported) return imported;
  final timing = _decode(row['activity_timing_json'])?['start'];
  final measured = timing is String ? DateTime.tryParse(timing) : null;
  final raw = row['date'] as String;
  final timestamp = raw.length > 10 ? DateTime.tryParse(raw) : null;
  // Date-only legacy history needs a sortable instant. The date field is
  // authoritative, and this placeholder never enters timing/energy tables.
  return (measured ?? timestamp ?? DateTime.parse('${date}T12:00:00'))
      .toUtc()
      .toIso8601String();
}

Future<void> _importWorkout(
    Transaction tx, String owner, String id, String date, _Json data) async {
  _keys(data, const {'started_at', 'sets'});
  final start = _text(data['started_at'], 27);
  if (!RegExp(r'^\d{4}-\d\d-\d\dT([01]\d|2[0-3]):[0-5]\d:[0-5]\d(\.\d{1,6})?Z$')
      .hasMatch(start)) {
    _invalid();
  }
  validateNutritionDate(start.substring(0, 10));
  final sets = data['sets'];
  if (sets is! List || sets.isEmpty || sets.length > 500) _invalid();

  final existing = await tx.rawQuery('''
    SELECT 1 FROM workout_session_commits WHERE user_id=? AND session_id=?
    UNION ALL
    SELECT 1 FROM set_timing t JOIN workout_history h ON h.id=t.history_id
      WHERE h.user_id=? AND (t.session_id=? OR
        (coalesce(trim(t.session_id),'')='' AND 'legacy-' || t.set_id=?))
    LIMIT 1
  ''', [owner, id, owner, id, id]);
  if (existing.isNotEmpty) throw StateError('이미 저장된 운동은 덮어쓸 수 없어요.');

  // A web workout should not overwrite today's routine, progression, review,
  // deload or activity estimates. Only append completed history and its IDs.
  await tx.execute('''CREATE TABLE IF NOT EXISTS exchange_strength(
    history_id INTEGER PRIMARY KEY REFERENCES workout_history(id) ON DELETE CASCADE,
    exercise_id TEXT NOT NULL, started_at TEXT NOT NULL
  )''');
  final ordinals = <String, int>{};
  for (final raw in sets) {
    final item = _object(raw);
    _keys(item, const {'id', 'exercise_id', 'name', 'kg', 'reps'});
    final key = _text(item['id'], 128);
    final exercise = _text(item['exercise_id'], 256);
    final kg = _number(item['kg'], 0, 9999.999);
    if (double.parse(kg.toStringAsFixed(3)) != kg) _invalid();
    final history = await tx.insert('workout_history', {
      'user_id': owner,
      'name': _text(item['name'], 256),
      'date': date,
      'sets': ordinals.update(exercise, (n) => n + 1, ifAbsent: () => 1),
      'reps': _integer(item['reps'], 1, 9999),
      'weight': kg,
    });
    // create_set_timing runs on INSERT. Preserve its uniqueness constraint so
    // a reused set key rolls back the whole session, even on another owner.
    final changed = await tx.update(
        'set_timing', {'set_id': key, 'session_id': id},
        where: 'history_id=?', whereArgs: [history]);
    if (changed != 1) throw StateError('세트 연결 정보를 저장할 수 없어요.');
    await tx.insert('exchange_strength',
        {'history_id': history, 'exercise_id': exercise, 'started_at': start});
  }
  await tx.insert('workout_session_commits',
      {'user_id': owner, 'session_id': id, 'date': date});
}

final _barcode = RegExp(r'^(?:\d{8}|\d{12,14})$');
void _checkOwner(String value) {
  if (value.trim().isEmpty) throw ArgumentError('기기 사용자를 확인해 주세요.');
}

Never _invalid() => throw const FormatException('기록 형식을 확인해 주세요.');
_Json _object(Object? value) => value is _Json ? value : _invalid();
void _keys(_Json value, Set<String> keys) {
  if (!keys.containsAll(value.keys)) _invalid();
}

String _text(Object? value, int max) =>
    value is String && value.trim().isNotEmpty && value.runes.length <= max
        ? value
        : _invalid();
num _number(Object? value, num min, num max) =>
    value is num && value.isFinite && value >= min && value <= max
        ? value
        : _invalid();
int _integer(Object? value, int min, int max) {
  final number = _number(value, min, max);
  return number == number.toInt() ? number.toInt() : _invalid();
}

_Json? _decode(Object? raw) {
  if (raw is! String) return null;
  try {
    final value = jsonDecode(raw);
    return value is _Json ? value : null;
  } on FormatException {
    return null;
  }
}

bool sameRecordData(Map<String, dynamic> a, Map<String, dynamic> b) =>
    a['kind'] == b['kind'] &&
    a['date'] == b['date'] &&
    a['id'] == b['id'] &&
    _equal(a['data'], b['data']);

bool _equal(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((key) => b.containsKey(key) && _equal(a[key], b[key]));
  }
  if (a is List && b is List) {
    return a.length == b.length &&
        a.asMap().entries.every((e) => _equal(e.value, b[e.key]));
  }
  return a == b;
}
