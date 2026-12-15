import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../database/database_helper.dart';
import 'workout_remote_sync.dart';
import 'workout_sync_queue.dart';

class SupabaseWorkoutRemoteSync implements WorkoutRemoteSync {
  SupabaseWorkoutRemoteSync({
    required SupabaseClient client,
    required DatabaseHelper databaseHelper,
  })  : _client = client,
        _db = databaseHelper;

  final SupabaseClient _client;
  final DatabaseHelper _db;
  Future<void> _tail = Future.value();

  // Serialize startup, resume and save requests. A save arriving during the
  // last query gets another pass, even if that query returned no pending rows.
  @override
  Future<void> syncPending({required String userId}) {
    return _tail = _tail.then((_) async {
      try {
        await _push(userId);
      } catch (error) {
        // Do not log payloads or server details containing health data.
        debugPrint('SupabaseWorkoutRemoteSync deferred (${error.runtimeType})');
      }
    });
  }

  bool _ownsSession(String userId) =>
      _client.auth.currentSession?.user.id == userId;

  Future<void> _push(String userId) async {
    if (userId.trim().isEmpty || !_ownsSession(userId)) return;
    final queue = WorkoutSyncQueue(await _db.database);
    await queue.initialize();
    const batchSize = 100;
    var limit = batchSize;
    int? skipThrough;
    while (_ownsSession(userId)) {
      final rows =
          await queue.pending(userId, limit: limit, skipThrough: skipThrough);
      if (rows.isEmpty) return;
      final now = DateTime.now().toUtc().toIso8601String();
      final deleted = rows.where((r) => r['history_id'] == null).toList();
      final active = rows.where((r) => r['history_id'] != null).toList();
      if (deleted.isNotEmpty) {
        if (!_ownsSession(userId)) return;
        await _client
            .from('workout_history')
            .delete()
            .eq('user_id', userId)
            .inFilter('client_row_key',
                deleted.map((r) => r['client_row_key']!).toList());
        if (!_ownsSession(userId)) return;
        await queue.acknowledge(deleted, now);
      }
      if (active.isNotEmpty) {
        if (!_ownsSession(userId)) return;
        try {
          await _client.from('workout_history').upsert(
                active.map((row) => _toSupabaseRow(row, now)).toList(),
                onConflict: 'user_id,client_row_key',
              );
        } on PostgrestException catch (error) {
          // PostgreSQL data exceptions (e.g. a malformed legacy date) must
          // not block the entire backlog. Keep the rejected set pending.
          if (error.code?.startsWith('22') != true) rethrow;
          if (active.length > 1) {
            limit = active.length ~/ 2;
          } else {
            skipThrough = active.single['history_id'] as int;
            limit = batchSize;
          }
          continue;
        }
        await queue.acknowledge(active, now);
        limit = batchSize;
      }
    }
  }

  static Map<String, dynamic> _toSupabaseRow(
      Map<String, Object?> row, String now) {
    final date = row['date']?.toString();
    return {
      for (final field in [
        'user_id',
        'client_row_key',
        'name',
        'sets',
        'reps',
        'weight',
        'rpe'
      ])
        field: row[field],
      'date': date != null && date.length >= 10 ? date.substring(0, 10) : null,
      for (final flag in ['is_deload', 'is_failed', 'is_bodyweight'])
        flag: row[flag] == null ? null : row[flag] == 1,
      'synced_at': now,
    };
  }
}
