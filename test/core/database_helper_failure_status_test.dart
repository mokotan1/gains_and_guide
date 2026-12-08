import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('신규 스키마는 실패 여부를 저장하고 최근 세션 조회에도 보존한다', () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    await helper.saveWorkoutHistory([
      {'name': '백 스쿼트', 'date': '2026-03-18', 'rpe': 10, 'is_failed': 0},
      {'name': '백 스쿼트', 'date': '2026-03-18', 'rpe': 10, 'is_failed': 1},
      {'name': '백 스쿼트', 'date': '2026-03-17', 'rpe': 10},
      {
        'name': '백 스쿼트',
        'date': '2026-03-19',
        'rpe': 10,
        'is_failed': 1,
        'is_deload': 1
      },
    ]);
    final rows = await helper.getRecentSessions(2, excludeDeload: true);
    expect(rows.map((row) => row['is_failed']), [0, 1, null]);
    final exerciseRows = await helper.getRecentSessionsByExercise(
      '백 스쿼트',
      2,
      excludeDeload: true,
    );
    expect(exerciseRows.map((row) => row['is_failed']), [0, 1, null]);
  });

  test('v17 마이그레이션은 기존 RPE10을 미상으로 유지한다', () async {
    final directory = await Directory.systemTemp.createTemp('deload_failure_');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/history.db';
    final legacy =
        await openDatabase(path, version: 17, onCreate: (db, _) async {
      await db.execute('CREATE TABLE workout_history ('
          'id INTEGER PRIMARY KEY, name TEXT, date TEXT, rpe INTEGER, '
          'is_deload INTEGER NOT NULL DEFAULT 0)');
      await db.insert('workout_history',
          {'id': 1, 'name': '백 스쿼트', 'date': '2026-03-18', 'rpe': 10});
    });
    await legacy.close();
    final helper = await DatabaseHelper.openForTesting(path);
    final db = await helper.database;
    addTearDown(db.close);
    expect(await db.getVersion(), 27);
    final row = (await helper.getRecentSessions(1)).single;
    expect(row['rpe'], 10);
    expect(row.containsKey('is_failed'), true);
    expect(row['is_failed'], isNull);
    await helper.saveWorkoutHistory([
      {'name': '백 스쿼트', 'date': '2026-03-19', 'rpe': 10, 'is_failed': 0},
    ]);
    expect((await helper.getRecentSessions(1)).single['is_failed'], 0);
  });

  test('여러 버전을 건너뛰어도 디로드·기록 열이 중복 추가되지 않는다', () async {
    final directory = await Directory.systemTemp.createTemp('deload_v1_');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/legacy.db';
    final old =
        await openDatabase(path, version: 1, onCreate: (db, version) async {
      await db.execute('CREATE TABLE exercises (id TEXT PRIMARY KEY)');
    });
    await old.close();
    final helper = await DatabaseHelper.openForTesting(path);
    final db = await helper.database;
    addTearDown(db.close);
    await helper.saveWorkoutHistory([
      {'name': '스쿼트', 'is_failed': 0, 'date': '2026-03-10'}
    ]);
    expect((await helper.getRecentSessions(1)).single['is_failed'], 0);
    expect(await db.getVersion(), 27);
  });
}
