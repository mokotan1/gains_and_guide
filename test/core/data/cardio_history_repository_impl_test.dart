import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/user_identity.dart';
import 'package:gains_and_guide/core/data/cardio_history_repository_impl.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Identity implements UserIdentity {
  @override
  final String userId;
  const _Identity(this.userId);
}

String _date(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-${value.month.toString().padLeft(2, '0')}-${value.day.toString().padLeft(2, '0')}';

Map<String, Object?> _record(String user, String name, String date,
        {double minutes = 20, double? rpe, String source = 'health'}) =>
    {
      'user_id': user,
      'cardio_name': name,
      'date': date,
      'duration_minutes': minutes,
      'rpe': rpe,
      'source': source,
      'external_id': 'shared-external-id',
    };

void main() {
  late Directory directory;
  late Database db;
  late DatabaseHelper helper;
  late CardioHistoryRepositoryImpl accountA;
  late CardioHistoryRepositoryImpl accountB;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('cardio_accounts_');
    helper = await DatabaseHelper.openForTesting('${directory.path}/cardio.db');
    db = await helper.database;
    accountA =
        CardioHistoryRepositoryImpl(helper, userIdentity: const _Identity('a'));
    accountB =
        CardioHistoryRepositoryImpl(helper, userIdentity: const _Identity('b'));
  });
  tearDown(() async {
    await db.close();
    await directory.delete(recursive: true);
  });

  test('같은 날짜의 A/B 계정 기록을 기간 양끝까지 분리한다', () async {
    for (final user in ['a', 'b']) {
      for (final date in [
        '2026-11-30T23:59:59',
        '2026-12-01T00:00:00',
        '2026-12-03T23:59:59',
        '2026-12-04T00:00:00',
      ]) {
        await db.insert('cardio_history', _record(user, '$user 걷기', date));
      }
    }
    for (final (repository, user) in [(accountA, 'a'), (accountB, 'b')]) {
      final rows =
          await repository.getHistoryForDateRange('2026-12-01', '2026-12-03');
      expect(rows, hasLength(2));
      expect(rows.every((row) => row['user_id'] == user), isTrue);
      expect(rows.map((row) => row['date']), [
        '2026-12-01T00:00:00',
        '2026-12-03T23:59:59',
      ]);
    }
  });

  test('주간 부하는 동일 기간의 다른 계정을 합산하지 않는다', () async {
    final now = DateTime.now();
    final end = now.subtract(Duration(days: 7 - (7 - now.weekday % 7)));
    final first = _date(end);
    final previous = _date(end.subtract(const Duration(days: 7)));
    await db.insert(
        'cardio_history', _record('a', 'A 첫주', first, minutes: 30, rpe: 4));
    await db.insert('cardio_history', _record('a', 'A RPE 미기록', first));
    await db.insert(
        'cardio_history', _record('b', 'B 첫주', first, minutes: 90, rpe: 8));
    await db.insert(
        'cardio_history', _record('a', 'A 이전주', previous, minutes: 15, rpe: 6));
    await db.insert(
        'cardio_history', _record('b', 'B 이전주', previous, minutes: 5, rpe: 9));
    expect(await accountA.getWeeklyCardioLoads(2), [140, 90]);
    expect(await accountB.getWeeklyCardioLoads(2), [720, 45]);
  });

  test('저장·동기화 표시·삭제 모두 현재 계정에만 적용한다', () async {
    await db.insert('cardio_history', _record('a', 'A 건강', '2026-12-02'));
    await db.insert('cardio_history', _record('b', 'B 건강', '2026-12-02'));
    await db.insert(
        'cardio_history', _record('a', 'A 수동', '2026-12-02', source: 'manual'));
    await accountA.updateSyncedAtForExternalIds(
        ['shared-external-id'], '2026-12-04T10:00:00Z');
    expect(
        (await accountA.getHistoryForDateRange('2026-12-01', '2026-12-03'))
            .every((row) => row['synced_at'] != null),
        isTrue);
    expect(
        (await accountB.getHistoryForDateRange('2026-12-01', '2026-12-03'))
            .single['synced_at'],
        isNull);
    await expectLater(
        accountA.replaceCardioBySourceInDateRange(
            'b', '2026-12-01', '2026-12-03', 'health', []),
        throwsArgumentError);
    await accountA.replaceCardioBySourceInDateRange(
        'a', '2026-12-01', '2026-12-03', 'health', []);
    expect(
        (await accountA.getHistoryForDateRange('2026-12-01', '2026-12-03'))
            .single['cardio_name'],
        'A 수동');
    expect(
        (await accountB.getHistoryForDateRange('2026-12-01', '2026-12-03'))
            .single['cardio_name'],
        'B 건강');
    await expectLater(
        accountA.saveCardioHistory([
          {'cardio_name': 'A 미저장', 'date': '2026-12-02', 'duration_minutes': 5},
          {
            'user_id': 'b',
            'cardio_name': 'B 변경 금지',
            'date': '2026-12-02',
            'duration_minutes': 5
          },
        ]),
        throwsArgumentError);
    expect((await db.query('cardio_history')).length, 2);
    await accountA.saveCardioHistory([
      {'cardio_name': 'A 새 기록', 'date': '2026-12-02', 'duration_minutes': 5},
    ]);
    expect(
        (await accountA.getHistoryForDateRange('2026-12-01', '2026-12-03'))
            .length,
        2);
    expect(
        (await accountB.getHistoryForDateRange('2026-12-01', '2026-12-03'))
            .length,
        1);
  });

  test('구간 교체 중 삽입 오류가 나면 기존 기록을 복원한다', () async {
    const day = '2026-12-02';
    await db.insert('cardio_history', _record('a', '기존 걷기', day));
    await expectLater(
        accountA.replaceCardioBySourceInDateRange('a', day, day, 'health', [
          _record('a', '달리기', day),
          _record('a', '잘못된 기록', day)..remove('duration_minutes'),
        ]),
        throwsA(isA<DatabaseException>()));
    expect(
        (await accountA.getHistoryForDateRange(day, day)).single['cardio_name'],
        '기존 걷기');
  });

  test('빈 계정으로는 전체 계정 조회나 수정을 실행하지 않는다', () async {
    final empty = CardioHistoryRepositoryImpl(helper,
        userIdentity: const _Identity('  '));
    await expectLater(empty.getHistoryForDateRange('2026-12-01', '2026-12-03'),
        throwsStateError);
    await expectLater(empty.getWeeklyCardioLoads(1), throwsStateError);
    await expectLater(empty.saveCardioHistory([]), throwsStateError);
    await expectLater(
        empty.updateSyncedAtForExternalIds([], '2026-12-04'), throwsStateError);
    await expectLater(
        empty.replaceCardioBySourceInDateRange(
            'a', '2026-12-01', '2026-12-03', 'health', []),
        throwsStateError);
  });
}
