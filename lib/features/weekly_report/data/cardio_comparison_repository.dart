import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../../running/domain/run_record.dart';

import '../../../core/constants/health_sync_constants.dart';
import '../../../core/database/database_helper.dart';
import '../domain/cardio_progress.dart';

/// User-provided descriptions for cardio rows. Original measurement sources
/// stay authoritative for values they supplied.
class CardioComparisonRepository {
  const CardioComparisonRepository(this._database, this._userId);

  final DatabaseHelper _database;
  final String _userId;

  Future<void> _ensureTable(DatabaseExecutor db) async {
    if (_userId.trim().isEmpty) throw StateError('계정이 필요합니다.');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS cardio_comparison_details (
        user_id TEXT NOT NULL, record_key TEXT NOT NULL,
        course TEXT, distance_km REAL, rpe REAL, estimated_kcal REAL,
        PRIMARY KEY(user_id, record_key)
      )
    ''');
  }

  Future<Map<String, Map<String, Object?>>> detailsFor(DatabaseExecutor db,
      {List<String>? keys}) async {
    if (keys != null && keys.isEmpty) return const {};
    await _ensureTable(db);
    final filter = keys == null
        ? ''
        : ' AND record_key IN (${List.filled(keys.length, '?').join(',')})';
    return {
      for (final row in await db.query('cardio_comparison_details',
          where: 'user_id = ?$filter', whereArgs: [_userId, ...?keys]))
        row['record_key'] as String: row,
    };
  }

  // This derived value belongs to the editable details, never the device
  // measurement. Replacing or clearing the details also clears the estimate.
  Future<void> storeEstimate(Transaction txn, String key, double? kcal) async {
    final columns =
        await txn.rawQuery('PRAGMA table_info(cardio_comparison_details)');
    if (!columns.any((column) => column['name'] == 'estimated_kcal')) {
      await txn.execute(
          'ALTER TABLE cardio_comparison_details ADD COLUMN estimated_kcal REAL');
    }
    await txn.update('cardio_comparison_details', {'estimated_kcal': kcal},
        where: 'user_id = ? AND record_key = ?', whereArgs: [_userId, key]);
  }

  Future<List<CardioMeasurement>> attachDetails(
      List<Map<String, dynamic>> rows) async {
    if (rows.isEmpty) return const [];
    final details = await detailsFor(await _database.database);
    return [
      for (final row in rows)
        if (measurementFor(row, details[recordKey(row)])
            case final CardioMeasurement measurement)
          measurement,
    ];
  }

  Future<void> save(CardioMeasurement measurement,
      {String? course, double? distance, double? rpe}) async {
    final cleanCourse = course?.trim();
    if ((cleanCourse != null && cleanCourse.length > 100) ||
        (distance != null && _number(distance) == null) ||
        (rpe != null && _effort(rpe) == null)) {
      throw ArgumentError('비교에 사용할 기록 범위를 확인해 주세요.');
    }
    final key = jsonDecode(measurement.key) as List<dynamic>;
    if (key.length != 2 ||
        !((key[0] == 'external' && key[1] is String) ||
            (key[0] == 'local' && key[1] is int))) {
      throw ArgumentError('유산소 기록을 찾을 수 없습니다.');
    }
    final db = await _database.database;
    await _ensureTable(db);
    await db.transaction((txn) async {
      final rows = await txn.query(
        'cardio_history',
        columns: ['id'],
        where: key[0] == 'external'
            ? 'user_id = ? AND external_id = ?'
            : 'user_id = ? AND id = ? AND external_id IS NULL',
        whereArgs: [_userId, key[1]],
        limit: 1,
      );
      if (rows.isEmpty) throw StateError('유산소 기록을 찾을 수 없습니다.');
      await txn.delete('cardio_comparison_details',
          where: 'user_id = ? AND record_key = ?',
          whereArgs: [_userId, measurement.key]);
      if (cleanCourse?.isNotEmpty == true || distance != null || rpe != null) {
        await txn.insert('cardio_comparison_details', {
          'user_id': _userId,
          'record_key': measurement.key,
          'course': cleanCourse?.isNotEmpty == true ? cleanCourse : null,
          'distance_km': distance,
          'rpe': rpe,
        });
      }
    });
  }

  String? recordKey(Map<String, dynamic> row) {
    final owner = row['user_id'];
    if (owner != null && owner != _userId) return null;
    final external = row['external_id'];
    if (external is String && external.isNotEmpty) {
      return jsonEncode(['external', external]);
    }
    final id = row['id'];
    return id is int ? jsonEncode(['local', id]) : null;
  }

  CardioMeasurement? measurementFor(
      Map<String, dynamic> row, Map<String, Object?>? details) {
    final key = recordKey(row);
    final rawDate = row['date'];
    final name = row['cardio_name'];
    if (key == null ||
        rawDate is! String ||
        rawDate.length < 10 ||
        DateTime.tryParse(rawDate) == null ||
        name is! String ||
        name.trim().isEmpty) {
      return null;
    }
    final run = RunRecord.decode(row['run_json']);
    final fixedGrade = run?.kind == RunKind.treadmill &&
            run!.segments.every(
                (segment) => segment.incline == run.segments.first.incline)
        ? run.segments.first.incline
        : null;
    final distance = _number(row['distance_km']) ?? _number(run?.km);
    final rpe = _effort(row['rpe']) ?? _effort(run?.rpe);
    return CardioMeasurement(
      key: key,
      date: rawDate.substring(0, 10),
      activity: name.startsWith(kHealthSyncCardioPrefix)
          ? name.substring(kHealthSyncCardioPrefix.length).trim()
          : name,
      minutes: _number(row['duration_minutes']) ??
          (run == null ? null : _number(run.seconds / 60)),
      distance: distance ?? _number(details?['distance_km']),
      rpe: rpe ?? _effort(details?['rpe']),
      course: details?['course'] as String? ??
          run?.course ??
          (fixedGrade == null ? null : '경사 ${fixedGrade.toStringAsFixed(1)}%'),
      run: run,
      localId: row['id'] as int?,
      calories: _number(row['calories']),
      heartRate: _number(row['avg_heart_rate']),
      reportedDistance: distance,
      reportedRpe: rpe,
    );
  }

  static double? _number(Object? value) =>
      value is num && value.isFinite && value > 0 ? value.toDouble() : null;

  static double? _effort(Object? value) =>
      value is num && value.isFinite && value >= 1 && value <= 10
          ? value.toDouble()
          : null;
}
