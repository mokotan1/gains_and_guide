import 'dart:convert';

import 'package:gains_and_guide/core/config/records_target.dart'
    show recordsUrl;
import 'package:gains_and_guide/features/records/data/activity_transfer.dart';
import 'package:gains_and_guide/features/records/data/body_entries.dart';
import 'package:gains_and_guide/features/records/data/cardio_transfer.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'package:uuid/uuid.dart';

const _table = 'health_sync_receipts';

// Neither the date-based item IDs nor the measurement values belong in the
// receipt table. Use deterministic identifiers scoped to this link.
String _fingerprint(List<Object> parts) =>
    const Uuid().v5('f5f037a6-9a7e-44d5-8aa7-87371ac04de3', jsonEncode(parts));

/// Run only for a link with explicit health-history consent. The caller pins
/// the transport to this account and checks that consent is still active.
Future<({int saved, int skipped, int pending})> syncHealthAuto(
  Database db,
  String owner,
  String account, {
  required bool Function() current,
  required Future<dynamic> Function(Map<String, dynamic> params) save,
}) async {
  if (owner.trim().isEmpty || account.trim().isEmpty) {
    throw const FormatException();
  }
  void checkActive() {
    if (!current()) throw StateError('계정 또는 동기화 설정이 바뀌었어요.');
  }

  checkActive();
  final scope = _fingerprint([recordsUrl, owner, account]);
  int saved = 0, skipped = 0, pending = 0, attempted = 0;
  final snapshot = await db.transaction((tx) async {
    await tx.execute('''CREATE TABLE IF NOT EXISTS $_table (
      scope TEXT NOT NULL, receipt TEXT NOT NULL, fingerprint TEXT NOT NULL,
      version INTEGER NOT NULL, PRIMARY KEY(scope, receipt))''');
    final receipts =
        await tx.query(_table, where: 'scope = ?', whereArgs: [scope]);
    final body = await readBodyEntries(tx, owner, onInvalid: () => skipped++);
    final activity = await readActivityEntries(tx, owner);
    final cardio = await readCardioEntries(tx, owner);
    return (
      receipts: {for (final row in receipts) row['receipt'] as String: row},
      rows: [
        for (final e in body)
          (kind: 'body', id: e.date, date: e.date, data: e.data),
        for (final e in activity)
          (kind: 'activity', id: e.date, date: e.date, data: e.data),
        for (final e in cardio)
          (kind: 'cardio', id: e.id, date: e.date, data: e.data),
      ],
    );
  });
  checkActive();
  for (final e in snapshot.rows) {
    final item = _fingerprint([scope, e.kind, e.id]);
    final fingerprint = _fingerprint([item, e.date, e.data]);
    final previous = snapshot.receipts[item];
    if (previous?['fingerprint'] == fingerprint ||
        snapshot.receipts.containsKey(fingerprint)) {
      continue;
    }
    if (attempted >= 16) {
      pending++;
      continue;
    }
    checkActive();
    attempted++;
    final expected = previous?['version'] as int? ?? 0;
    int version;
    try {
      final response = await save({
        'p_input': {
          'account_id': account,
          'consent': true,
          'kind': e.kind,
          'id': e.id,
          'date': e.date,
          'data': e.data,
          'expected_version': expected,
        },
      });
      if (response is! Map ||
          response['version'] is! int ||
          response['version'] != expected + 1) {
        throw const FormatException();
      }
      version = expected + 1;
      saved++;
    } on PostgrestException catch (error) {
      if (!{'PT409', '22023', 'PT400'}.contains(error.code)) rethrow;
      version = 0;
      skipped++;
    }
    checkActive();
    // Keep one latest acknowledgement per item. Remember each rejection
    // separately so reverting a local edit cannot replay erased content.
    await db.insert(
        _table,
        {
          'scope': scope,
          'receipt': version == 0 ? fingerprint : item,
          'fingerprint': fingerprint,
          'version': version,
        },
        conflictAlgorithm: ConflictAlgorithm.replace);
  }
  checkActive();
  return (saved: saved, skipped: skipped, pending: pending);
}
