import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../../core/config/records_target.dart';
import '../../../core/providers/repository_providers.dart';

export '../../../core/config/records_target.dart'
    show recordsUrl, recordsKey, localRecordsMode;

class RecordsAuthStorage extends GotrueAsyncStorage {
  final _values = <String, String>{};
  @override
  Future<String?> getItem({required String key}) async => _values[key];
  @override
  Future<void> setItem({required String key, required String value}) async {
    _values[key] = value;
  }

  @override
  Future<void> removeItem({required String key}) async {
    _values.remove(key);
  }
}

// Keep this session independent of AuthSession.subject and older app features.
final recordsClientProvider = Provider<SupabaseClient>((ref) {
  ref.watch(userIdentityProvider.select((identity) => identity.userId));
  final client = SupabaseClient(recordsUrl, recordsKey,
      authOptions: AuthClientOptions(pkceAsyncStorage: RecordsAuthStorage()));
  ref.onDispose(client.dispose);
  return client;
});

typedef Transfer = Map<String, dynamic>;

String recordKey(Transfer item) => '${item['kind']}:${item['id']}';
String describeRecord(Transfer item) {
  final data = item['data'] as Map;
  if (item['kind'] == 'food') {
    final food = data['food'] as Map;
    return "${food['name']} · ${data['quantity']}${food['unit']}";
  }
  if (item['kind'] == 'workout') {
    final sets = data['sets'] as List;
    return "${sets.first['name']} 등 · ${sets.length}세트";
  }
  return data['mode'] == 'expenditureMinusDeficit'
      ? "섭취 목표 · 활동계수 ${data['factor']} · 적자 ${data['deficit']} kcal"
          "${data['fixed'] == null ? '' : ' · 대체 목표 ${data['fixed']} kcal'}"
      : "고정 목표 · ${data['fixed'] ?? '미설정'} kcal${data['mode'] == 'fixedPlusExercise' ? ' + 운동' : ''}";
}

Future<List<Transfer>> readRecords(SupabaseClient client, String date) async {
  final response = await client.rpc('read_records_v1', params: {
    'p_input': {'date': date}
  }).timeout(const Duration(seconds: 20));
  final rows = (response['records'] as List).cast<Transfer>();
  for (final item in rows) {
    if (!{'food', 'workout', 'goal'}.contains(item['kind']) ||
        item['date'] != (item['kind'] == 'goal' ? '1970-01-01' : date) ||
        item['id'] is! String ||
        item['version'] is! int ||
        item['data'] is! Map) {
      throw const FormatException();
    }
    describeRecord(item);
  }
  return rows;
}

Future<void> sendRecord(
    SupabaseClient client, Transfer local, int version) async {
  final response = await client.rpc('save_record_v1', params: {
    'p_input': {
      'request_id': const Uuid().v4(),
      'expected_version': version,
      'kind': local['kind'],
      'id': local['id'],
      'date': local['date'],
      'data': local['data']
    }
  }).timeout(const Duration(seconds: 20));
  if (response['version'] != version + 1) throw const FormatException();
}
