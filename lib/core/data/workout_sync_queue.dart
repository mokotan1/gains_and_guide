import 'package:sqflite/sqflite.dart';

/// Optional, additive SQLite migration. Install and seed in one transaction
/// before the first push. The original workout rows and SELECT * stay intact.
class WorkoutSyncQueue {
  WorkoutSyncQueue(this.db);

  final Database db;

  Future<void> initialize() => db.transaction((txn) async {
        final exists = await txn.rawQuery(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name='workout_sync'");
        if (exists.isNotEmpty) return;

        // A null history_id keeps a deleted set's key until DELETE succeeds.
        await txn.execute('''
          CREATE TABLE workout_sync (
            client_row_key TEXT PRIMARY KEY NOT NULL DEFAULT (lower(hex(randomblob(16)))),
            history_id INTEGER UNIQUE,
            user_id TEXT,
            revision INTEGER NOT NULL DEFAULT 0,
            synced_at TEXT
          )
        ''');
        await txn.execute('''
          CREATE INDEX workout_sync_pending ON workout_sync(user_id, history_id)
          WHERE synced_at IS NULL
        ''');
        await txn.execute('''
          INSERT INTO workout_sync(history_id, user_id)
          SELECT id, user_id FROM workout_history
        ''');
        await txn.execute('''
          CREATE TRIGGER workout_sync_insert AFTER INSERT ON workout_history
          BEGIN
            INSERT INTO workout_sync(history_id, user_id) VALUES (NEW.id, NEW.user_id);
          END
        ''');
        await txn.execute('''
          CREATE TRIGGER workout_sync_update AFTER UPDATE ON workout_history
          BEGIN
            UPDATE workout_sync
            SET history_id = CASE WHEN OLD.user_id IS NEW.user_id THEN NEW.id END,
                revision = revision + 1, synced_at = NULL
            WHERE history_id = OLD.id;
            INSERT INTO workout_sync(history_id, user_id)
            SELECT NEW.id, NEW.user_id WHERE OLD.user_id IS NOT NEW.user_id;
          END
        ''');
        await txn.execute('''
          CREATE TRIGGER workout_sync_delete AFTER DELETE ON workout_history
          BEGIN
            UPDATE workout_sync
            SET history_id = NULL, revision = revision + 1, synced_at = NULL
            WHERE history_id = OLD.id;
          END
        ''');
      });

  Future<List<Map<String, Object?>>> pending(String userId,
          {required int limit, int? skipThrough}) =>
      db.rawQuery('''
    SELECT q.client_row_key, q.revision, q.history_id, h.*
    FROM workout_sync q LEFT JOIN workout_history h
      ON h.id = q.history_id AND h.user_id = q.user_id
    WHERE q.user_id = ? AND q.synced_at IS NULL
      AND (q.history_id IS NULL OR (h.id IS NOT NULL AND (? IS NULL OR h.id > ?)))
    ORDER BY q.history_id LIMIT ?
  ''', [userId, skipThrough, skipThrough, limit]);

  /// An edit or deletion during a request must survive the older response.
  Future<void> acknowledge(List<Map<String, Object?>> rows, String now) async {
    final batch = db.batch();
    for (final row in rows) {
      const where = 'client_row_key = ? AND revision = ?';
      final args = [row['client_row_key'], row['revision']];
      if (row['history_id'] == null) {
        batch.delete('workout_sync', where: where, whereArgs: args);
      } else {
        batch.update('workout_sync', {'synced_at': now},
            where: where, whereArgs: args);
      }
    }
    await batch.commit(noResult: true);
  }
}
