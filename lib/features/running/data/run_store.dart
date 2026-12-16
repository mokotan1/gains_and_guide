import 'dart:convert';
import 'dart:math' as math;
import 'package:sqflite/sqflite.dart';
import '../../../core/constants/health_sync_constants.dart';
import '../domain/run_record.dart';

Map<String, dynamic> runHistoryRow(
    RunRecord r, String name, String date, String owner) {
  if (owner.isEmpty ||
      r.seconds <= 0 ||
      r.seconds > 86400 ||
      r.segments.any((s) => s.seconds <= 0)) {
    throw ArgumentError('운동 시간을 확인해 주세요.');
  }
  return {
    'cardio_name': name,
    'date': date,
    'user_id': owner,
    'source': 'manual',
    'duration_minutes': r.seconds / 60,
    'distance_km': r.km,
    'rpe': r.rpe,
    'calories': r.estimatedKcal(r.weightKg),
    'run_json': jsonEncode(r.toJson()),
    'run_id': r.id,
    'started_ms': r.startedAt?.millisecondsSinceEpoch,
    'ended_ms': r.endedAt?.millisecondsSinceEpoch,
    if (r.points.isNotEmpty) '_points': jsonEncode(r.points),
  };
}

/// Coordinates are never returned by a normal history / export / report query.
class RunStore {
  final Database db;
  final String owner;
  RunStore(this.db, this.owner) {
    if (owner.isEmpty) throw ArgumentError('로그인이 필요합니다.');
  }
  static Future<void> migrate(DatabaseExecutor db) async {
    final routine = await db.rawQuery('PRAGMA table_info(routine_exercises)');
    if (routine.isNotEmpty && !routine.any((c) => c['name'] == 'run_plans')) {
      await db
          .execute('ALTER TABLE routine_exercises ADD COLUMN run_plans TEXT');
    }
    final columns = await db.rawQuery('PRAGMA table_info(cardio_history)');
    if (columns.isEmpty) return;
    for (final column in [
      'run_json TEXT',
      'run_id TEXT',
      'started_ms INTEGER',
      'ended_ms INTEGER',
      'merged_into INTEGER'
    ]) {
      if (!columns.any((r) => r['name'] == column.split(' ').first)) {
        await db.execute('ALTER TABLE cardio_history ADD COLUMN $column');
      }
    }
    await db.execute(
        'CREATE UNIQUE INDEX IF NOT EXISTS cardio_run_key ON cardio_history(user_id,run_id) WHERE run_id IS NOT NULL');
    await db.execute('''CREATE TABLE IF NOT EXISTS run_routes(
      cardio_id INTEGER PRIMARY KEY REFERENCES cardio_history(id) ON DELETE CASCADE,
      points_json TEXT NOT NULL)''');
    await db.execute('''CREATE TABLE IF NOT EXISTS run_matches(
      user_id TEXT NOT NULL, health_key TEXT NOT NULL, local_id INTEGER NOT NULL,
      PRIMARY KEY(user_id,health_key))''');
  }

  static Future<int> insert(
      DatabaseExecutor txn, Map<String, dynamic> row) async {
    final values = {...row};
    final points = values.remove('_points');
    final id = await txn.insert('cardio_history', values);
    if (points != null) {
      await txn.insert('run_routes', {'cardio_id': id, 'points_json': points});
    }
    return id;
  }

  // Do not overwrite the day's plan or mark a strength workout as completed.
  Future<void> save(RunRecord r, String date) async {
    if (r.id == null) throw ArgumentError('기록 ID가 필요합니다.');
    await db.transaction((txn) async {
      if ((await txn.query('cardio_history',
              columns: ['id'],
              where: 'user_id=? AND run_id=?',
              whereArgs: [owner, r.id]))
          .isNotEmpty) {
        return;
      }
      await insert(txn, runHistoryRow(r, r.kind.label, date, owner));
      await reconcile(txn, owner, date, date);
    });
  }

  Future<RunRecord?> previous(RunKind kind) async {
    final rows = await db.query('cardio_history',
        columns: ['run_json'],
        where: 'user_id=? AND run_json IS NOT NULL AND run_json LIKE ?',
        whereArgs: [owner, '%"kind":"${kind.name}"%'],
        orderBy: 'date DESC,id DESC',
        limit: 1);
    return rows.isEmpty ? null : RunRecord.decode(rows.single['run_json']);
  }

  Future<List<Map<String, dynamic>>> route(int id) async {
    final rows = await db.rawQuery(
        'SELECT points_json FROM run_routes JOIN cardio_history ON cardio_id=id WHERE cardio_id=? AND user_id=?',
        [id, owner]);
    return rows.isEmpty
        ? []
        : (jsonDecode(rows.first['points_json'] as String) as List)
            .cast<Map<String, dynamic>>();
  }

  static String _key(Map h) =>
      h['external_id'] as String? ??
      '${h['date']}|${h['started_ms'] ?? h['id']}|${h['ended_ms']}|${h['cardio_name']}';
  static bool _sameKind(Map local, Map health) {
    final kind = RunRecord.decode(local['run_json'])?.kind;
    final name = (health['cardio_name'] as String)
        .replaceFirst(kHealthSyncCardioPrefix, '');
    final other = RunKind.forName(name);
    return kind != null &&
        kind != RunKind.other &&
        (kind == other ||
            (kind == RunKind.treadmill &&
                (other == RunKind.outdoor || name == '걷기')));
  }

  static double _overlap(Map a, Map b) {
    final s = a['started_ms'] as int?,
        e = a['ended_ms'] as int?,
        start = b['started_ms'] as int?,
        end = b['ended_ms'] as int?;
    if (s == null ||
        start == null ||
        e == null ||
        end == null ||
        s >= e ||
        start >= end) {
      return 0;
    }
    return (math.min(e, end) - math.max(s, start)) /
        math.max(e - s, end - start);
  }

  static Future<void> reconcile(
      DatabaseExecutor tx, String owner, String start, String end) async {
    final rows = await tx.query('cardio_history',
        where:
            'user_id=? AND substr(date,1,10) BETWEEN ? AND ? AND (run_json IS NOT NULL OR source=?)',
        whereArgs: [owner, start, end, 'health']);
    final local = rows.where((r) => r['run_json'] != null).toList();
    if (local.isEmpty) return;
    final choices = {
      for (final d in await tx
          .query('run_matches', where: 'user_id=?', whereArgs: [owner]))
        d['health_key']: d['local_id']
    };
    final paired = <int>{};
    final imports = rows.where((r) => r['source'] == 'health').toList();
    imports.sort((a, b) => (choices.containsKey(_key(b)) ? 1 : 0)
        .compareTo(choices.containsKey(_key(a)) ? 1 : 0));
    for (final h in imports) {
      final choice = choices[_key(h)];
      final candidates = local
          .where((r) =>
              r['date'] == h['date'] &&
              _sameKind(r, h) &&
              (choice == null ? _overlap(r, h) >= .85 : choice == r['id']))
          .toList();
      final match =
          candidates.length == 1 && paired.add(candidates.single['id'] as int)
              ? candidates.single
              : null;
      if (h['merged_into'] != match?['id']) {
        await tx.update('cardio_history', {'merged_into': match?['id']},
            where: 'id=? AND user_id=?', whereArgs: [h['id'], owner]);
      }
      if (match != null) {
        await tx.update(
            'cardio_history',
            {
              'avg_heart_rate': h['avg_heart_rate'],
              'max_heart_rate': h['max_heart_rate']
            },
            where: 'id=? AND user_id=?',
            whereArgs: [match['id'], owner]);
      }
    }
    for (final l in local.where((r) =>
        !paired.contains(r['id']) &&
        (r['avg_heart_rate'] != null || r['max_heart_rate'] != null))) {
      await tx.update(
          'cardio_history', {'avg_heart_rate': null, 'max_heart_rate': null},
          where: 'id=? AND user_id=?', whereArgs: [l['id'], owner]);
    }
  }

  Future<List<Map<String, dynamic>>> matches(int id, String date) async {
    final rows = await db.query('cardio_history',
        where: 'user_id=? AND substr(date,1,10)=?', whereArgs: [owner, date]);
    final local =
        rows.where((r) => r['id'] == id && r['run_json'] != null).firstOrNull;
    if (local == null) return [];
    final linked = rows.where((h) => h['merged_into'] == id).toList();
    if (linked.isNotEmpty) return linked;
    return rows
        .where((h) =>
            h['source'] == 'health' &&
            h['merged_into'] == null &&
            _sameKind(local, h))
        .toList();
  }

  Future<void> decide(int id, Map<String, dynamic> h, bool merge) async {
    if (h['user_id'] != owner || h['source'] != 'health') throw ArgumentError();
    final date = h['date'] as String;
    await db.transaction((tx) async {
      await tx.insert('run_matches',
          {'user_id': owner, 'health_key': _key(h), 'local_id': merge ? id : 0},
          conflictAlgorithm: ConflictAlgorithm.replace);
      await reconcile(tx, owner, date, date);
    });
  }
}
