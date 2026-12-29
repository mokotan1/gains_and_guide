import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/home/data/workout_log_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('근력 요약과 상세는 본인과 소유자 미지정 구버전 세트만 표시한다', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    const date = '2026-11-01';
    await helper.saveWorkoutHistory([
      {'name': '내 스쿼트', 'user_id': 'a', 'date': date},
      {'name': '구버전', 'date': date},
      {'name': '미지정', 'user_id': '', 'date': date},
      {'name': '다른 스쿼트', 'user_id': 'b', 'date': date},
      {'name': '다른 날짜', 'user_id': 'b', 'date': '2026-11-02'},
    ]);
    final log = WorkoutLogRepository(helper);
    expect((await log.getDays('a')).single.strengthSets, 3);
    expect((await log.getDay('a', date)).strength.map((s) => s['name']),
        ['내 스쿼트', '구버전', '미지정']);
    expect((await log.getDay('b', date)).strength.map((s) => s['name']),
        ['구버전', '미지정', '다른 스쿼트']);
    expect((await log.getDay('a', '2026-11-02')).strength, isEmpty);
  });

  test('날짜별 세트와 유산소 시간을 합산하고 현재 사용자의 유산소만 조회한다', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final directory = await Directory.systemTemp.createTemp('workout_log_');
    final previousPath = await databaseFactory.getDatabasesPath();
    await databaseFactory.setDatabasesPath(directory.path);
    final helper = DatabaseHelper.instance;
    final db = await helper.database;
    addTearDown(() async {
      await db.close();
      await databaseFactory.setDatabasesPath(previousPath);
      await directory.delete(recursive: true);
    });
    final log = WorkoutLogRepository(helper);
    expect(await log.getDays('me'), isEmpty);

    await helper.saveWorkoutHistory([
      {'name': '스쿼트', 'sets': 1, 'date': '2026-06-10'},
      {'name': '스쿼트', 'sets': 2, 'date': '2026-06-10 11:00:00'},
      {'name': '런지', 'sets': 1, 'date': '2026-06-09'},
    ]);
    Map<String, dynamic> cardio(String user, String date, double minutes) => {
          'user_id': user,
          'cardio_name': '달리기',
          'duration_minutes': minutes,
          'date': date,
        };
    await helper.saveCardioHistory([
      cardio('me', '2026-06-11', 25),
      cardio('me', '2026-06-10T10:00:00', 12.5),
      cardio('me', '2026-06-10', 3),
      cardio('other', '2026-06-10', 70),
      cardio('other', '2026-06-12', 45),
    ]);

    expect(await log.getDays('me'), [
      (
        date: '2026-06-11',
        strengthSets: 0,
        cardioMinutes: 25.0,
        cardioSessions: 1
      ),
      (
        date: '2026-06-10',
        strengthSets: 2,
        cardioMinutes: 15.5,
        cardioSessions: 2
      ),
      (
        date: '2026-06-09',
        strengthSets: 1,
        cardioMinutes: 0.0,
        cardioSessions: 0
      ),
    ]);
    final mixed = await log.getDay('me', '2026-06-10');
    expect(mixed.strength.map((r) => r['sets']), [1, 2]);
    expect(mixed.cardio.map((r) => r['duration_minutes']), [3.0, 12.5]);
    expect((await log.getDay('me', '2026-06-12')).cardio, isEmpty);
  });
}
