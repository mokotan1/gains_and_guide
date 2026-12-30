import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart'
    show validateNutritionDate;
import 'package:gains_and_guide/features/records/data/local_records.dart';
import 'package:gains_and_guide/features/records/data/records_api.dart';

/// SQLite stores only references and acknowledged server versions. Changes and
/// queue entries commit together, even if the app closes before the next poll.
class RecordsOutbox {
  RecordsOutbox(this.helper, this.owner, this.account);
  final DatabaseHelper helper;
  final String owner, account;
  List<String> get _scope => [owner, account];

  Future<void> enable({required bool includeHistory}) async {
    if (owner.trim().isEmpty || account.trim().isEmpty) {
      throw StateError('owner');
    }
    final db = await helper.database;
    await db.transaction((tx) async {
      await tx.execute(
          'CREATE TABLE IF NOT EXISTS sync_link (owner TEXT PRIMARY KEY, account TEXT NOT NULL)');
      await tx.execute('''CREATE TABLE IF NOT EXISTS sync_items (
        owner TEXT NOT NULL, account TEXT NOT NULL, kind TEXT NOT NULL,
        item TEXT NOT NULL, day TEXT NOT NULL, revision INTEGER NOT NULL DEFAULT 1,
        confirmed INTEGER NOT NULL DEFAULT 0, state TEXT NOT NULL DEFAULT 'pending',
        PRIMARY KEY(owner,account,kind,item))''');
      await tx.execute(
          'CREATE INDEX IF NOT EXISTS sync_pending ON sync_items(owner,account,state,day)');
      await tx.insert('sync_link', {'owner': owner, 'account': account},
          conflictAlgorithm: ConflictAlgorithm.replace);
      for (final (table, kind, id, day, events) in [
        (
          'workout_session_commits',
          'workout',
          'NEW.session_id',
          'NEW.date',
          ['INSERT']
        ),
        ('food_entries', 'food', 'NEW.id', 'NEW.date', ['INSERT', 'UPDATE']),
        (
          'nutrition_settings',
          'goal',
          "'goal'",
          "'1970-01-01'",
          ['INSERT', 'UPDATE']
        )
      ]) {
        for (final event in events) {
          await tx.execute('''CREATE TRIGGER IF NOT EXISTS sync_${table}_$event
            AFTER $event ON $table BEGIN
            UPDATE sync_items SET revision=revision+1,state='pending',day=$day
              WHERE owner=NEW.user_id AND kind='$kind' AND item=$id AND account=(
                SELECT account FROM sync_link WHERE owner=NEW.user_id);
            INSERT INTO sync_items(owner,account,kind,item,day)
              SELECT l.owner,l.account,'$kind',$id,$day FROM sync_link l WHERE l.owner=NEW.user_id
              AND NOT EXISTS (SELECT 1 FROM sync_items s WHERE s.owner=l.owner
                AND s.account=l.account AND s.kind='$kind' AND s.item=$id);
            END''');
        }
      }
      if (includeHistory) {
        // Re-scan even an existing link. Ignore known keys so pending edits,
        // server versions and unresolved conflicts survive every resume.
        for (final select in [
          "SELECT ?,?,'food',id,date FROM food_entries WHERE user_id=?",
          "SELECT ?,?,'goal','goal','1970-01-01' FROM nutrition_settings WHERE user_id=?",
          // Match LocalRecords: preserve exact session IDs and use the first
          // eligible set in history order for each day of ungrouped sets.
          """SELECT ?,?,'workout',coalesce(g.session_key,'legacy-'||s.set_id),g.day
          FROM (
            SELECT substr(h.date,1,10) AS day, min(h.id) AS first_id,
              CASE WHEN trim(t.session_id,char(9,10,11,12,13,32))<>''
                THEN t.session_id END AS session_key
            FROM workout_history h JOIN set_timing t ON t.history_id=h.id
            WHERE h.user_id=? AND h.reps>0 AND h.weight IS NOT NULL AND length(trim(h.name))>0
            GROUP BY day,session_key
          ) g JOIN set_timing s ON s.history_id=g.first_id
          WHERE date(g.day,'+0 days')=g.day"""
        ]) {
          await tx.execute(
              'INSERT OR IGNORE INTO sync_items(owner,account,kind,item,day) $select',
              [..._scope, owner]);
        }
      }
    });
  }

  Future<bool> linked() async {
    final db = await helper.database;
    if ((await db.rawQuery(
            "SELECT 1 FROM sqlite_master WHERE type='table' AND name='sync_link'"))
        .isEmpty) {
      return false;
    }
    return (await db.query('sync_link',
            where: 'owner=? AND account=?', whereArgs: _scope))
        .isNotEmpty;
  }

  Future<void> disable() async {
    final db = await helper.database;
    await db.delete('sync_link',
        where: 'owner=? AND account=?', whereArgs: _scope);
  }

  Future<({int pending, String? conflict})> flush({
    required Future<List<Transfer>> Function(String date) read,
    required Future<void> Function(Transfer item, int version) save,
    required bool Function() active,
  }) async {
    final db = await helper.database;
    const scope = 'owner=? AND account=?';
    final jobs = await db.query('sync_items',
        where: "$scope AND state='pending'",
        whereArgs: _scope,
        orderBy: "CASE WHEN kind='goal' THEN 0 ELSE 1 END, day DESC, rowid",
        limit: 16);
    final remote = <String, Map<String, Transfer>>{};
    final local = <String, Map<String, Transfer>>{};
    for (final job in jobs) {
      if (!active()) break;
      final day = job['day'] as String;
      final key = "${job['kind']}:${job['item']}";
      final args = [..._scope, job['kind'], job['item'], job['revision']];
      const match = '$scope AND kind=? AND item=? AND revision=?';
      // Older queues may already contain impossible legacy dates. Keep those
      // entries for review without blocking every subsequent valid day.
      try {
        validateNutritionDate(day);
      } on ArgumentError {
        await db.update('sync_items', {'state': 'conflict'},
            where: match, whereArgs: args);
        continue;
      }
      local[day] ??= {
        for (final r in await LocalRecords(helper).read(owner, day))
          recordKey(r): r
      };
      final item = local[day]![key];
      if (item == null) {
        // A meal removed before upload, or a cardio-only session.
        await db.delete('sync_items', where: match, whereArgs: args);
        continue;
      }
      if (!active()) break;
      remote[day] ??= {for (final r in await read(day)) recordKey(r): r};
      final existing = remote[day]![key];
      var version = existing?['version'] as int? ?? 0;
      final same = existing != null && sameRecordData(existing, item);
      var conflict = !same &&
          (version != job['confirmed'] ||
              existing != null && item['kind'] == 'workout');
      if (!conflict && !same) {
        final unchanged =
            await db.query('sync_items', where: match, whereArgs: args);
        if (!active() || unchanged.isEmpty) continue;
        try {
          await save(item, version);
          version++;
        } on PostgrestException catch (e) {
          if (!{'PT409', '40001', '22023', 'PT400'}.contains(e.code)) rethrow;
          conflict = true;
        }
      }
      if (!active()) break;
      // A newer edit must stay queued even if this upload succeeded.
      if (!conflict) {
        await db.rawUpdate(
            'UPDATE sync_items SET confirmed=max(confirmed,?) WHERE $scope AND kind=? AND item=?',
            [version, ..._scope, job['kind'], job['item']]);
      }
      await db.update('sync_items', {'state': conflict ? 'conflict' : 'done'},
          where: match, whereArgs: args);
    }
    final counts = await db.rawQuery(
        """SELECT count(CASE WHEN state='pending' THEN 1 END) AS pending,
      max(CASE WHEN state='conflict' THEN day END) AS conflict FROM sync_items
      WHERE $scope AND state IN ('pending','conflict')""", _scope);
    return (
      pending: counts.first['pending'] as int,
      conflict: counts.first['conflict'] as String?
    );
  }

  Future<void> acknowledge(Transfer item, int version) async {
    final db = await helper.database;
    await db.rawUpdate(
        """UPDATE sync_items SET confirmed=max(confirmed,?), state='pending', revision=revision+1
      WHERE owner=? AND account=? AND kind=? AND item=?""",
        [version, ..._scope, item['kind'], item['id']]);
  }
}
