import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/records/data/local_records.dart';
import 'package:gains_and_guide/features/records/data/records_api.dart'
    show Transfer;

/// Intake settings use one global transfer date per local owner.
Future<List<Transfer>> goalHistory(DatabaseHelper helper, String owner) async {
  final records = await LocalRecords(helper).read(owner, '1970-01-01');
  return records.where((record) => record['kind'] == 'goal').toList();
}
