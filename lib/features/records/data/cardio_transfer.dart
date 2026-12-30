import 'dart:convert';

import 'package:gains_and_guide/core/constants/cardio_source.dart';
import 'package:gains_and_guide/core/constants/health_sync_constants.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

typedef CardioEntry = ({String date, String id, Map<String, Object> data});

Future<List<CardioEntry>> readCardioEntries(
    DatabaseExecutor db, String owner) async {
  if (owner.trim().isEmpty) throw const FormatException();
  final rows = await db.rawQuery('''
    SELECT id, date, cardio_name, duration_minutes, distance_km, rpe,
           avg_heart_rate, run_json, run_id, source, external_id, started_ms,
           workout_session_id
    FROM cardio_history
    WHERE user_id = ? AND merged_into IS NULL
    ORDER BY date, id
  ''', [owner]);

  final entries = <CardioEntry>[];
  final occurrences = <String, int>{};
  for (final row in rows) {
    final stamp = row['date'];
    if (stamp is! String || stamp.length < 10) continue;
    final date = stamp.substring(0, 10);
    final day = DateTime.tryParse('${date}T00:00:00Z');
    if (day == null ||
        day.year < 1 ||
        day.toIso8601String().substring(0, 10) != date) {
      continue;
    }
    final name = row['cardio_name'];
    if (name is! String) continue;
    final activity = (name.startsWith(kHealthSyncCardioPrefix)
            ? name.substring(kHealthSyncCardioPrefix.length)
            : name)
        .trim();
    if (activity.isEmpty ||
        activity.runes.length > 60 ||
        activity.contains('\x00')) {
      continue;
    }

    final data = <String, Object>{'activity': activity};
    void include(String key, Object? value, num min, num max) {
      if (value is num && value.isFinite && value >= min && value <= max) {
        data[key] = value;
      }
    }

    include('minutes', row['duration_minutes'], 0.01, 1440);
    include('distance', row['distance_km'], 0.001, 2000);
    if (!data.containsKey('minutes') && !data.containsKey('distance')) continue;
    include('rpe', row['rpe'], 1, 10);
    include('heartRate', row['avg_heart_rate'], 1, 300);
    final course = _courseName(row['run_json']);
    if (course != null) data['course'] = course;

    // A Health Connect refresh replaces rows and assigns fresh SQLite IDs.
    // Keep source identifiers local and export only a namespaced UUID.
    final key = jsonEncode([owner, ..._sessionKey(row)]);
    final index = occurrences.update(key, (n) => n + 1, ifAbsent: () => 0);
    final id =
        const Uuid().v5('2c29c789-52bc-4fe1-9977-c742394df304', '$index:$key');
    entries.add((date: date, id: id, data: data));
  }
  return entries;
}

List<Object?> _sessionKey(Map<String, Object?> row) {
  final run = row['run_id'], external = row['external_id'];
  if (run is String && run.isNotEmpty) return ['run', run];
  if (external is String && external.isNotEmpty) return ['external', external];
  if (row['source'] == kCardioSourceHealth && row['started_ms'] != null) {
    return ['health', row['started_ms']];
  }
  return ['local', row['workout_session_id'], row['date'], row['id']];
}

String? _courseName(Object? raw) {
  if (raw is! String) return null;
  try {
    final run = jsonDecode(raw);
    if (run is! Map || run['course'] is! String) return null;
    final name = (run['course'] as String).trim();
    if (name.isNotEmpty && name.runes.length <= 100 && !name.contains('\x00')) {
      return name;
    }
  } on FormatException {
    // A damaged optional run detail does not invalidate the session summary.
  }
  return null;
}
