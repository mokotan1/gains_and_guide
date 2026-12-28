import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/config/records_target.dart';

void main() {
  test('기록 서버와 기기 DB는 같은 환경을 사용한다', () {
    const personal = String.fromEnvironment('RECORDS_TARGET') == 'personal';
    expect(localRecordsMode, !personal);
    expect(
        recordsDatabaseName, personal ? 'gains_v5.db' : 'gains_local_test.db');
    expect(
        recordsUrl,
        personal
            ? 'https://ckueipwreznrmwiuuegk.supabase.co'
            : 'http://127.0.0.1:55321');
    expect(recordsKey.startsWith('sb_publishable_'), personal);
  });
}
