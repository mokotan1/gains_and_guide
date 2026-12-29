import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/config/api_origin.dart';
import 'package:gains_and_guide/core/config/records_target.dart';

void main() {
  test('기록 서버와 기기 DB는 같은 환경을 사용한다', () {
    const personal = String.fromEnvironment('RECORDS_TARGET') == 'personal';
    final workerRecords = workerApiOrigin.isNotEmpty &&
        (personal || isLoopbackApiHost(Uri.parse(workerApiOrigin).host));
    expect(localRecordsMode, !personal);
    expect(
        recordsDatabaseName, personal ? 'gains_v5.db' : 'gains_local_test.db');
    expect(
        recordsUrl,
        workerRecords
            ? workerApiOrigin
            : personal
                ? 'https://ckueipwreznrmwiuuegk.supabase.co'
                : 'http://127.0.0.1:55321');
    if (workerRecords) {
      expect(recordsKey, 'worker-client');
    } else {
      expect(recordsKey.startsWith('sb_publishable_'), personal);
    }
  });

  test('Worker 설정은 원본 주소만 허용한다', () {
    expect(parseWorkerApiOrigin(''), '');
    expect(parseWorkerApiOrigin('http://127.0.0.1:55331/'),
        'http://127.0.0.1:55331');
    expect(parseWorkerApiOrigin('https://api.example.test'),
        'https://api.example.test');
    for (final invalid in [
      'http://api.example.test',
      'https://user@api.example.test',
      'https://api.example.test/auth',
      'https://api.example.test#',
    ]) {
      expect(() => parseWorkerApiOrigin(invalid), throwsArgumentError);
    }
  });
}
