import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('DatabaseHelper 실제 디로드 SQL', () {
    test('미완료 취소는 중복 활성 행을 제거하고 이전 완료 이력을 유지한다', () async {
      final db = await openDatabase(inMemoryDatabasePath);
      await db.execute('CREATE TABLE deload_history ('
          'id INTEGER PRIMARY KEY, user_id TEXT, remaining_sessions INTEGER, end_date TEXT)');
      await db.insert('deload_history',
          {'id': 1, 'remaining_sessions': 0, 'end_date': '2026-01-01'});
      await db.insert('deload_history',
          {'id': 2, 'remaining_sessions': 2, 'end_date': 'old'});
      await db.insert('deload_history',
          {'id': 3, 'remaining_sessions': 3, 'end_date': 'old'});
      final helper = DatabaseHelper.forTesting(db);
      await helper.endActiveDeload();
      expect(await helper.isCurrentlyInDeload(), false);
      expect(await helper.getActiveDeloadRecord(), isNull);
      expect((await helper.getLastCompletedDeloadRecord())!['end_date'],
          '2026-01-01');
      await helper.endActiveDeload();
      expect((await db.query('deload_history')).length, 1);
      await db.close();
    });

    test('동시 마지막 차감도 음수 없이 정확히 종료한다', () async {
      final db = await openDatabase(inMemoryDatabasePath);
      await db.execute('CREATE TABLE deload_history ('
          'id INTEGER PRIMARY KEY, user_id TEXT, remaining_sessions INTEGER, end_date TEXT)');
      await db.insert('deload_history',
          {'id': 1, 'remaining_sessions': 1, 'end_date': 'old'});
      final helper = DatabaseHelper.forTesting(db);
      await Future.wait(
          [helper.decrementDeloadSession(), helper.decrementDeloadSession()]);
      final row = (await db.query('deload_history')).single;
      expect(row['remaining_sessions'], 0);
      expect(DateTime.tryParse(row['end_date'] as String), isNotNull);
      await db.close();
    });

    test('레거시 다회차와 중복 활성 행도 한 번의 완료로 종료', () async {
      final db = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE deload_history (
              id INTEGER PRIMARY KEY AUTOINCREMENT, user_id TEXT,
              start_date TEXT NOT NULL,
              end_date TEXT NOT NULL,
              reason TEXT,
              fatigue_score REAL NOT NULL,
              remaining_sessions INTEGER NOT NULL DEFAULT 0
            )
          ''');
        },
      );

      await db.insert('deload_history', {
        'start_date': '2026-01-01',
        'end_date': '2026-01-01',
        'reason': 'old',
        'fatigue_score': 70.0,
        'remaining_sessions': 2,
      });
      await db.insert('deload_history', {
        'start_date': '2026-02-01',
        'end_date': '2026-02-01',
        'reason': 'new',
        'fatigue_score': 75.0,
        'remaining_sessions': 3,
      });

      await DatabaseHelper.forTesting(db).decrementDeloadSession();

      final rows = await db.query('deload_history', orderBy: 'id ASC');
      expect(rows.length, 2);
      expect(rows[0]['remaining_sessions'], 0);
      expect(rows[1]['remaining_sessions'], 0);

      await db.close();
    });

    test('마지막 차감으로 remaining_sessions 가 0이면 end_date 가 오늘로 갱신', () async {
      final db = await openDatabase(
        inMemoryDatabasePath,
        version: 1,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE deload_history (
              id INTEGER PRIMARY KEY AUTOINCREMENT, user_id TEXT,
              start_date TEXT NOT NULL,
              end_date TEXT NOT NULL,
              reason TEXT,
              fatigue_score REAL NOT NULL,
              remaining_sessions INTEGER NOT NULL DEFAULT 0
            )
          ''');
        },
      );

      await db.insert('deload_history', {
        'start_date': '2026-03-23',
        'end_date': '2026-03-23',
        'reason': 'deload',
        'fatigue_score': 80.0,
        'remaining_sessions': 1,
      });

      await DatabaseHelper.forTesting(db).decrementDeloadSession();

      final rows = await db.query('deload_history');
      expect(rows.first['remaining_sessions'], 0);
      expect(
        (rows.first['end_date'] as String).substring(0, 10),
        DateTime.now().toIso8601String().substring(0, 10),
      );

      await db.close();
    });
  });
}
