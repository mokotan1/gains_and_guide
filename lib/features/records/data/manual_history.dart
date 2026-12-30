import 'package:supabase_flutter/supabase_flutter.dart';
import 'records_api.dart';

typedef TransferTotals = ({int saved, int skipped, int invalid});

/// Each row is insert-only, including retries after a network interruption.
Future<TransferTotals> insertHistory({
  required List<Transfer> entries,
  required String kind,
  required bool Function() current,
  required Future<void> Function(Transfer row, int version) save,
  required void Function(TransferTotals totals) progress,
}) async {
  if (entries.any((r) => r['kind'] != kind)) throw const FormatException();
  int saved = 0, skipped = 0, invalid = 0;
  TransferTotals totals() => (saved: saved, skipped: skipped, invalid: invalid);
  for (final row in entries) {
    if (!current()) throw StateError('login');
    try {
      await save(row, 0);
      saved++;
    } on PostgrestException catch (e) {
      if (e.code == 'PT409') {
        skipped++;
      } else if (e.code == '22023' || e.code == 'PT400') {
        invalid++;
      } else {
        rethrow;
      }
    }
    if (!current()) throw StateError('login');
    progress(totals());
  }
  return totals();
}

Future<TransferTotals> sendHistory({
  required List<Transfer> entries,
  required String kind,
  required SupabaseClient api,
  required String uid,
  required bool Function() current,
  required void Function(TransferTotals totals) progress,
}) async {
  // save_record_v1 gets the owner from the bearer. Never let a new login
  // provide a token for a batch approved by the previous account.
  final client = SupabaseClient(recordsUrl, recordsKey, accessToken: () async {
    final session = api.auth.currentSession;
    if (!current() ||
        session == null ||
        session.user.id != uid ||
        session.isExpired) {
      throw StateError('login');
    }
    return session.accessToken;
  });
  try {
    return await insertHistory(
        entries: entries,
        kind: kind,
        current: current,
        progress: progress,
        save: (row, version) => sendRecord(client, row, version));
  } finally {
    await client.dispose();
  }
}
