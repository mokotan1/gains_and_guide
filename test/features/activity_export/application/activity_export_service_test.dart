import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/user_identity.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/activity_export/application/activity_export_service.dart';
import 'package:gains_and_guide/features/activity_export/application/activity_share_service.dart';
import 'package:share_plus/share_plus.dart';
import 'package:gains_and_guide/features/activity_export/domain/activity_export.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const currentUser = 'account-secret-current';
const otherUser = 'account-secret-other';

class _Identity implements UserIdentity {
  @override
  final String userId;
  const _Identity(this.userId);
}

Map<String, Object?> _food(
  String id,
  String date, {
  String user = currentUser,
  String name = '현미밥',
  double quantity = 100,
}) =>
    {
      'user_id': user,
      'id': id,
      'date': date,
      'meal': 'lunch',
      'quantity': quantity,
      'food_id': 'food-id-private',
      'food_name': name,
      'food_unit': 'g',
      'food_source': '식품성분표',
      'basis_quantity': 100,
      'basis_calories': 150,
      'manufacturer': '제조사',
      'source_date': '2026-11-01',
    };

Map<String, Object?> _plan({String name = '스쿼트'}) => {
      'id': 'exercise-id-private',
      'name': name,
      'sets': 2,
      'reps': 8,
      'weight': 40,
      'setReps': [8, 6],
      'setWeights': [40, 42.5],
      'setStatus': [true, false],
      'setFailed': [false, true],
      'setRpe': [null, 9],
      'isBodyweight': false,
      'isCardio': false,
    };

SessionReview _review(String date, {double? fatigueScore}) => SessionReview(
      date: date,
      goalLabel: '스트렝스 향상',
      plannedStrengthSets: 2,
      recordedStrengthSets: 1,
      successfulStrengthSets: 1,
      failedStrengthSets: 0,
      cardioMinutes: 0,
      plannedCardioMinutes: 0,
      averageRpe: null,
      rpeSampleCount: 0,
      fatigueScore: fatigueScore,
      hasTrainingData: true,
      isDeloadSession: false,
      exercises: const [],
    );

String _file(ActivityExportDocument document, String prefix) =>
    document.files.singleWhere((file) => file.name.startsWith(prefix)).content;

void main() {
  late Directory directory;
  late DatabaseHelper helper;
  late Database db;
  late ActivityExportService service;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('activity_export_');
    helper = await DatabaseHelper.openForTesting('${directory.path}/export.db');
    db = await helper.database;
    service = ActivityExportService(helper,
        userIdentity: const _Identity(currentUser));
  });
  tearDown(() async {
    await db.close();
    await directory.delete(recursive: true);
  });

  ActivityExportOptions options(
          {bool nutrition = false,
          bool body = false,
          bool weights = true,
          SessionReview? review}) =>
      ActivityExportOptions(
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 3),
        includeNutrition: nutrition,
        includeBodyProfile: body,
        includeRecordedWeights: weights,
        review: review,
      );

  test('세트 순번과 무관하게 행 수와 시간을 합산하고 누락값을 구분한다', () async {
    for (final (day, counts, minutes, total) in [
      (10, [3, 3, 3, 3, 3, 4], [10, 12, 23, 13], 58),
      (14, [3, 3, 3, 3], [40, 17], 57),
    ]) {
      final date = '2026-12-$day';
      final when = DateTime(2026, 12, day);
      for (final (index, count) in counts.indexed) {
        final last = index == counts.length - 1;
        for (var i = 0; i < count; i++) {
          await db.insert('workout_history', {
            'date': date,
            'user_id': currentUser,
            'name': last ? '행잉 레그 레이즈' : '운동 $index',
            'sets': i + 1,
            'reps': last ? 12 : 8,
            'weight': last ? 0 : 12.5,
            'is_bodyweight': last && day == 14 ? 1 : 0,
            'rpe': [6, 1, null, null][i],
          });
        }
      }
      for (final (i, time) in minutes.indexed) {
        await db.insert('cardio_history', {
          'date': date,
          'user_id': currentUser,
          'cardio_name': 'HealthSync|걷기',
          'source': 'health',
          'duration_minutes': time,
          'distance_km': i == 0 ? null : 2.387,
        });
      }
      final workout = await service.loadWorkout(when, when);
      final summary = workout.dayText(sets: false, includeWeight: true);
      final details = workout.dayText(sets: true, includeWeight: true);
      expect(summary, contains('근력 ${day == 10 ? 19 : 12}세트 · 유산소 ${minutes.length}건 · $total분'));
      expect(summary, contains('최고 12.5kg'));
      expect(summary, contains('맨몸 · 최고 12회'));
      expect(summary, isNot(contains('RPE')));
      expect(details, isNot(contains('0kg')));
      expect(details, contains('2세트 · 맨몸 × 12회 · RPE 1'));
      expect(details, contains('3세트 · 맨몸 × 12회 · RPE -'));
      if (day == 10) expect(details, contains('4세트 · 맨몸 × 12회 · RPE -'));
      expect(details, contains('걷기 · ${minutes.first}분 · 거리 미기록'));
      expect(details, contains('2.387km'));
      expect(workout.csv.content, contains('2.387'));
      final document = await service.generate(ActivityExportOptions(start: when, end: when));
      expect(document.summary, contains('거리 미기록'));
      expect(document.summary, contains('RPE -'));
      expect(document.details, isNot(contains('미기록km')));
      expect(document.summary, isNot(contains('0.0kg')));
    }
  });

  test('하루 공유와 기간 CSV는 수행한 운동만 날짜와 요일로 내보낸다', () async {
    Future<void> strength(String day, String name, String? owner) async {
      await db.insert('workout_history', {
        'date': day,
        'name': name,
        'sets': 1,
        'reps': 8,
        'weight': 42.5,
        'is_bodyweight': 0,
        'user_id': owner,
      });
    }

    await strength('2026-12-07', '지난 월요일 운동', currentUser);
    await strength('2026-12-14', '오늘 운동', currentUser);
    await strength('2026-12-14', '다른 계정 운동', otherUser);
    await strength('2026-12-14', '기기 운동', null);
    await db.insert('cardio_history', {
      'date': '2026-12-14',
      'cardio_name': '실내 자전거',
      'duration_minutes': 18,
      'user_id': currentUser,
    });
    await db.insert('workout_day_plans', {
      'user_id': currentUser,
      'date': '2026-12-14',
      'exercises_json': jsonEncode([_plan(name: '아직 안 한 운동')]),
    });
    await db.insert('food_entries', _food('one', '2026-12-14'));
    final day = DateTime(2026, 12, 14);
    final workout = await service.loadWorkout(day, day);
    final text = workout.dayText(sets: true, includeWeight: false);
    expect(workout.rows.map((row) => row.name), ['오늘 운동', '실내 자전거']);
    expect(text, contains('2026-12-14 (월)'));
    expect(text, contains('8회'));
    expect(text, isNot(contains('42.5')));
    expect(text, isNot(contains('현미밥')));
    expect(workout.csv.content, isNot(contains('아직 안 한 운동')));
    final withDevice =
        await service.loadWorkout(day, day, includeDeviceHistory: true);
    expect(
        withDevice.rows.map((row) => row.name), ['오늘 운동', '기기 운동', '실내 자전거']);
    final week = await service.loadWorkout(DateTime(2026, 12, 7), day);
    expect(week.days, 2);
    expect(week.csv.content, contains('2026-12-07,월,근력,지난 월요일 운동'));
    expect(week.csv.content, contains('2026-12-14,월,근력,오늘 운동'));
    expect(
        () => week.dayText(sets: true, includeWeight: true), throwsStateError);
  });

  test('공유 글에 구형 기록의 세트별 무게·횟수와 식단 상세를 기본 포함한다', () async {
    for (final (set, reps, weight) in [(1, 10, 40.0), (2, 6, 42.5)]) {
      await db.insert('workout_history', {
        'name': '스쿼트',
        'date': '2026-12-02',
        'sets': set,
        'reps': reps,
        'weight': weight,
        'rpe': set == 1 ? 7 : null,
        'is_failed': set == 1 ? 0 : 1,
        'is_bodyweight': null,
      });
    }
    await db
        .insert('body_profile', {'id': 1, 'weight': 91.7, 'muscle_mass': 37.8});
    await db.insert('food_entries', _food('rice', '2026-12-02', quantity: 150));
    await db.insert('food_entries',
        _food('other', '2026-12-02', user: otherUser, name: '다른 계정 음식'));
    await db.insert('nutrition_settings',
        {'user_id': currentUser, 'daily_calorie_target': 2000});
    final document = await service.generate(ActivityExportOptions(
        start: DateTime(2026, 12, 2), end: DateTime(2026, 12, 2)));
    expect(document.summary, contains('스쿼트 · 1세트: 40.0kg'));
    expect(document.summary, contains('× 10회'));
    expect(document.summary, contains('스쿼트 · 2세트: 42.5kg'));
    expect(document.summary, contains('× 6회'));
    expect(document.summary, contains('현미밥 · 150.0g · 225kcal'));
    expect(document.summary, contains('남음 1775kcal'));
    expect(document.summary, isNot(contains('다른 계정 음식')));
    expect(document.summary, isNot(contains('91.7')));
    expect(document.summary, isNot(contains('37.8')));
    expect(document.foodRecordCount, 1);
    expect(_file(document, 'workouts_'), contains(',42.5,'));
    expect(_file(document, 'nutrition_'), contains('현미밥'));
    ShareParams? captured;
    final share = ActivityShareService(invoke: (params) async {
      captured = params;
      return const ShareResult('test', ShareResultStatus.success);
    });
    await share.shareSummary(document);
    expect(captured!.text, contains('스쿼트 · 2세트: 42.5kg'));
    expect(captured!.text, contains('× 6회'));
    expect(captured!.text, contains('현미밥 · 150.0g · 225kcal'));
  });

  test('중량 공유와 신체 프로필·식단 선택을 독립적으로 적용한다', () async {
    await db.insert('workout_history', {
      'name': '로우',
      'date': '2026-12-02',
      'sets': 1,
      'reps': 6,
      'weight': 47.25,
      'is_bodyweight': 0
    });
    await db
        .insert('body_profile', {'id': 1, 'weight': 91.7, 'muscle_mass': 37.8});
    await db.insert('food_entries', _food('rice', '2026-12-02'));
    final document = await service.generate(ActivityExportOptions(
        start: DateTime(2026, 12, 2),
        end: DateTime(2026, 12, 2),
        includeRecordedWeights: false,
        includeNutrition: false,
        includeBodyProfile: true));
    final output = [
      document.summary,
      document.details,
      ...document.files.map((f) => f.content)
    ].join('\n');
    expect(output, isNot(contains('47.25')));
    expect(document.summary, contains('× 6회'));
    expect(document.summary, contains('91.7kg'));
    expect(output, isNot(contains('현미밥')));
    expect(document.files.any((f) => f.name.startsWith('nutrition_')), isFalse);
  });

  test('실제 v21 DB에서 날짜 양끝과 계정 범위를 적용하고 읽기만 수행한다', () async {
    expect(await db.getVersion(), 31);
    for (final record in [
      ('2026-11-30T23:59:59', '이전 근력'),
      ('2026-12-01T00:00:00', '기기 근력 첫날'),
      ('2026-12-03T23:59:59', '기기 근력 마지막날'),
      ('2026-12-04T00:00:00', '다음 근력'),
    ]) {
      await db.insert('workout_history', {
        'name': record.$2,
        'date': record.$1,
        'sets': 1,
        'reps': 8,
        'weight': 40,
        'is_failed': 0,
      });
    }
    for (final record in [
      (currentUser, '2026-12-01', '내 걷기'),
      (currentUser, '2026-12-03T23:59:59', '내 달리기'),
      (otherUser, '2026-12-02', '타계정 유산소'),
      (currentUser, '2026-11-30', '이전 유산소'),
      (currentUser, '2026-12-04', '다음 유산소'),
    ]) {
      await db.insert('cardio_history', {
        'user_id': record.$1,
        'date': record.$2,
        'cardio_name': record.$3,
        'duration_minutes': 20.5,
        'avg_heart_rate': 130,
        'max_heart_rate': 155,
        'external_id': 'external-id-private',
      });
    }
    for (final record in [
      (currentUser, '2026-12-01', <Map<String, Object?>>[]),
      (currentUser, '2026-12-03', [_plan()]),
      (otherUser, '2026-12-02', [_plan(name: '타계정 계획')]),
      (currentUser, '2026-12-04', [_plan(name: '다음 계획')]),
    ]) {
      await db.insert('workout_day_plans', {
        'user_id': record.$1,
        'date': record.$2,
        'exercises_json': jsonEncode(record.$3),
      });
    }
    await db.insert('food_entries', _food('food-id-secret', '2026-12-01'));
    await db.insert('food_entries',
        _food('other', '2026-12-02', user: otherUser, name: '타계정 음식'));
    await db.insert(
        'food_entries', _food('previous', '2026-11-30', name: '이전 음식'));
    await db.insert('food_entries', _food('next', '2026-12-04', name: '다음 음식'));
    await db.insert('nutrition_settings',
        {'user_id': currentUser, 'daily_calorie_target': 1800});
    await db.insert('nutrition_settings',
        {'user_id': otherUser, 'daily_calorie_target': 2900});
    await db.insert('user_profile', {
      'id': 1,
      'goal': 'fatLoss',
      'level': 'beginner',
      'frequency': 'moderate',
      'equipment': '[]',
      'created_at': '2026-11-01',
      'birth_year': 1967,
    });
    await db.execute('CREATE TABLE auth_secrets (token TEXT, nickname TEXT)');
    await db.insert('auth_secrets',
        {'token': 'auth-token-private', 'nickname': 'nickname-private'});
    final tables = [
      'workout_history',
      'cardio_history',
      'workout_day_plans',
      'food_entries',
      'nutrition_settings',
      'body_profile',
      'user_profile',
      'auth_secrets',
    ];
    final rowsBefore = <String, List<Map<String, Object?>>>{};
    for (final table in tables) {
      rowsBefore[table] = await db.query(table, orderBy: 'rowid');
    }
    final changesBefore =
        (await db.rawQuery('SELECT total_changes() AS count')).single['count'];

    final document = await service.generate(options(nutrition: true));

    expect(
        (await db.rawQuery('SELECT total_changes() AS count')).single['count'],
        changesBefore);
    for (final table in tables) {
      expect(await db.query(table, orderBy: 'rowid'), rowsBefore[table],
          reason: '$table 행을 변경하면 안 됩니다');
    }
    expect(document.strengthSetCount, 2);
    expect(document.cardioRecordCount, 2);
    expect(document.foodRecordCount, 1);
    expect(document.planDayCount, 2);
    expect(document.hasRecords, isTrue);
    expect(document.summary.length, lessThan(2000));
    expect(document.summary, contains('기간: 2026-12-01 ~ 2026-12-03'));
    expect(document.summary, contains('현재 운동 목적: 체지방 감소'));
    expect(document.summary, contains('현재 설정, 과거 목표 아님'));
    expect(document.summary, contains('2세트 · 성공 2 · 미달 0 · 미상 0'));
    expect(document.summary, contains('유산소(현재 계정): 2건 · 총 41분'));
    expect(document.summary, contains('저장 계획(현재 계정): 2일'));
    expect(document.summary, contains('기기 근력 첫날'));
    expect(document.summary, contains('내 걷기'));
    expect(document.details, contains('계정별 기록이 아닙니다'));
    expect(document.details, contains('체지방 감소'));
    expect(document.details, contains('130bpm'));
    expect(document.details, contains('155bpm'));
    expect(document.details, contains('빈 계획(휴식일)'));
    expect(_file(document, 'workouts_'), contains('이 기기의 기록 (계정 구분 없음)'));
    expect(_file(document, 'plans_'), contains('42.5,0,0,0,9,1'));
    expect(document.files.map((file) => file.name), [
      'details_2026-12-01_2026-12-03.txt',
      'workouts_2026-12-01_2026-12-03.csv',
      'plans_2026-12-01_2026-12-03.csv',
      'nutrition_2026-12-01_2026-12-03.csv',
    ]);
    for (final file in document.files) {
      expect(RegExp(r'^[a-z_0-9.\-]+$').hasMatch(file.name), isTrue);
    }
    final allOutput = [
      document.title,
      document.summary,
      document.details,
      ...document.files.map((file) => '${file.name}\n${file.content}')
    ].join('\n');
    for (final excluded in [
      currentUser,
      otherUser,
      'food-id-secret',
      'food-id-private',
      'external-id-private',
      'exercise-id-private',
      'auth-token-private',
      'nickname-private',
      '1967',
      '타계정',
      '이전 근력',
      '다음 근력',
      '이전 유산소',
      '다음 유산소',
      '다음 계획',
      '이전 음식',
      '다음 음식',
      '2900',
    ]) {
      expect(allOutput, isNot(contains(excluded)), reason: excluded);
    }
  });

  test('기본 옵션은 식단·목표·신체 테이블을 조회하지 않는다', () async {
    await db.execute('DROP TABLE food_entries');
    await db.execute('DROP TABLE nutrition_settings');
    await db.execute('DROP TABLE body_profile');
    final document = await service.generate(options());
    expect(document.files, hasLength(3));
    expect(document.foodRecordCount, 0);
    expect(document.details, isNot(contains('[식단]')));
    expect(document.details, isNot(contains('[현재 신체 프로필')));
    expect(document.summary, isNot(contains('식단(')));
    expect(document.summary, isNot(contains('열량 목표')));
    expect(document.summary, isNot(contains('현재 신체 프로필')));
    expect(document.summary, contains('현재 운동 목적: 미설정'));
    expect(document.hasRecords, isFalse);
  });

  test('RPE와 성공 여부 미상을 0이나 성공으로 만들지 않고 디로드를 표시한다', () async {
    for (final flag in <int?>[null, 0, 1]) {
      await db.insert('workout_history', {
        'name': '맨몸 풀업',
        'date': '2026-12-02',
        'sets': (flag ?? -1) + 2,
        'reps': 6,
        'weight': 75,
        'rpe': null,
        'is_failed': flag,
        'is_deload': flag == 1 ? 1 : 0,
      });
    }
    for (final rpe in [6, 8]) {
      await db.insert('workout_history', {
        'name': '알려진 RPE 운동',
        'date': '2026-12-02',
        'sets': 1,
        'reps': 6,
        'weight': 40,
        'rpe': rpe,
        'is_failed': 0,
      });
    }
    final document = await service.generate(options());
    expect(document.summary, contains('5세트 · 성공 3 · 미달 1 · 미상 1'));
    expect(document.summary, contains('근력 RPE 평균 7.0 (2세트 표본)'));
    expect(document.summary, contains('알려진 RPE 운동'));
    expect(document.details, contains('성공 여부 미상'));
    expect(document.details, contains('RPE 미기록'));
    expect(document.details, contains('성공 | 디로드 아니오'));
    expect(document.details, contains('미달 | 디로드 예'));
    expect(document.details, contains('맨몸 운동의 체중'));
    expect(_file(document, 'workouts_'), contains('unknown,unknown,0'));
    expect(_file(document, 'workouts_'), contains('unknown,0,0'));
    expect(_file(document, 'workouts_'), contains('unknown,1,1'));
  });

  test('식단은 기록일만 평균 내고 현재 목표와 스냅샷 기준을 명시한다', () async {
    await db.insert('food_entries', _food('first', '2026-12-01'));
    await db.insert(
        'food_entries', _food('second', '2026-12-01', quantity: 50));
    await db.insert(
        'food_entries', _food('third', '2026-12-03', quantity: 200));
    await db.insert('nutrition_settings',
        {'user_id': currentUser, 'daily_calorie_target': 1800});
    final document = await service.generate(options(nutrition: true));
    expect(document.foodRecordCount, 3);
    expect(document.details, contains('2026-12-01 기록 합계 225kcal'));
    expect(document.details, contains('2026-12-03 기록 합계 300kcal'));
    expect(document.details, contains('현재 목표 기준 남음 1575kcal'));
    expect(document.details, contains('현재 목표로 비교, 과거 당시 목표 아님'));
    expect(document.details, contains('기록된 2일의 일평균 263kcal'));
    expect(document.details, contains('미기록일은 평균에서 제외'));
    expect(document.details, isNot(contains('2026-12-02 기록 합계')));
    expect(document.details,
        contains('현재 설정된 하루 열량 목표: 1800kcal (과거 날짜의 목표가 아닙니다.)'));
    expect(document.summary,
        contains('식단(현재 계정): 3건 · 기록된 2일의 일평균 263kcal (미기록일 제외)'));
    expect(document.summary, contains('현재 하루 열량 목표: 1800kcal (현재값, 과거 목표 아님)'));
    expect(_file(document, 'nutrition_'),
        contains('100.0,150.0,식품성분표,제조사,2026-11-01'));
    await db.update('nutrition_settings', {'daily_calorie_target': 100},
        where: 'user_id = ?', whereArgs: [currentUser]);
    final withLowerCurrentTarget =
        await service.generate(options(nutrition: true));
    expect(withLowerCurrentTarget.details,
        contains('2026-12-01 기록 합계 225kcal · 현재 목표 기준 초과 125kcal'));
    expect(withLowerCurrentTarget.details, isNot(contains('2026-12-02 기록 합계')));
  });

  test('식단 미기록은 섭취량 0으로 간주하지 않으며 신체값은 선택할 때만 포함한다', () async {
    // 저장소와 동일하게 단일 로컬 프로필의 첫 행을 읽는다.
    await db
        .insert('body_profile', {'id': 7, 'weight': 73.2, 'muscle_mass': null});
    final document =
        await service.generate(options(nutrition: true, body: true));
    expect(document.details, contains('식단 미기록'));
    expect(document.details, contains('섭취량을 0kcal로 추정하지 않습니다'));
    expect(document.details, isNot(contains('일평균')));
    expect(document.details, contains('현재 설정된 하루 열량 목표: 미설정'));
    expect(document.details, contains('체중 73.2kg · 근육량 미기록'));
    expect(document.details, contains('과거 측정값이 아님'));
    expect(document.summary, contains('식단(현재 계정): 미기록 (0kcal로 추정하지 않음)'));
    expect(document.summary, contains('현재 하루 열량 목표: 미설정'));
    expect(document.summary, contains('현재 신체 프로필(이 기기): 체중 73.2kg · 근육량 미기록'));
    expect(document.hasRecords, isFalse);
    final withoutBody = await service.generate(options());
    expect(withoutBody.details, isNot(contains('73.2')));
    expect(withoutBody.summary, isNot(contains('73.2')));
    await db.update('body_profile', {'muscle_mass': 32.1},
        where: 'id = ?', whereArgs: [7]);
    final withBody = await service.generate(options(body: true));
    expect(withBody.summary, contains('체중 73.2kg · 근육량 32.1kg'));
    expect(withBody.summary, contains('현재값, 과거 측정값 아님'));
    expect(withBody.summary.length, lessThan(2000));
  });

  test('빈 계획과 손상된 계획이 있어도 실제 기록 없음을 유지하고 상세를 만든다', () async {
    await db.insert('workout_day_plans',
        {'user_id': currentUser, 'date': '2026-12-01', 'exercises_json': '[]'});
    await db.insert('workout_day_plans', {
      'user_id': currentUser,
      'date': '2026-12-02',
      'exercises_json': '{broken secret-plan-id'
    });
    await db.insert('workout_day_plans', {
      'user_id': currentUser,
      'date': '2026-12-03',
      'exercises_json': jsonEncode([
        {'name': '손상 운동', 'sets': null}
      ])
    });
    final document = await service.generate(options());
    expect(document.planDayCount, 3);
    expect(document.hasRecords, isFalse);
    expect(document.details, contains('빈 계획(휴식일)'));
    expect(document.details, contains('저장된 계획 형식을 읽을 수 없습니다'));
    expect(document.details, contains('계획 세트 수를 읽을 수 없습니다'));
    expect(document.details, isNot(contains('secret-plan-id')));
    expect(_file(document, 'plans_'), contains('2026-12-01,빈 계획(휴식일)'));
  });

  test('선택 기간 안의 실제 날짜 평가만 포함한다', () async {
    for (final date in ['2026-12-01', '2026-12-03']) {
      final document = await service
          .generate(options(review: _review(date, fatigueScore: 61.5)));
      expect(document.details, contains('[저장된 회차 평가 · $date · 한 회차 스냅샷]'));
      expect(document.summary, contains('저장된 회차 평가($date, 한 회차):'));
      expect(document.summary, contains('기존 피로도($date): 61.5 / 100'));
      expect(document.summary.length, lessThan(2000));
    }
    for (final date in [
      '2026-11-30',
      '2026-12-04',
      '2026-12-02-invalid',
      '2026-02-30'
    ]) {
      final document = await service
          .generate(options(review: _review(date, fatigueScore: 61.5)));
      expect(document.details, isNot(contains('[저장된 회차 평가')));
      expect(document.summary, isNot(contains('저장된 회차 평가(')));
      expect(document.summary, isNot(contains('기존 피로도(')));
    }
  });

  test('달력 기준 최대 366일을 허용하며 역순·초과·범위 밖 연도를 거부한다', () async {
    final allowed = await service.generate(ActivityExportOptions(
        start: DateTime(2024, 1, 1, 23), end: DateTime(2024, 12, 31)));
    expect(allowed.title, contains('2024-01-01 ~ 2024-12-31'));
    final dayOnly = await service.generate(ActivityExportOptions(
        start: DateTime(2026, 12, 1, 23, 59), end: DateTime(2026, 12, 1)));
    expect(dayOnly.title, contains('2026-12-01 ~ 2026-12-01'));
    for (final invalid in [
      ActivityExportOptions(
          start: DateTime(2026, 12, 3), end: DateTime(2026, 12, 1)),
      ActivityExportOptions(
          start: DateTime(2024, 1, 1), end: DateTime(2025, 1, 1)),
      ActivityExportOptions(start: DateTime(0, 1, 1), end: DateTime(0, 1, 1)),
      ActivityExportOptions(
          start: DateTime(10000, 1, 1), end: DateTime(10000, 1, 1)),
    ]) {
      await expectLater(service.generate(invalid), throwsArgumentError);
    }
  });

  test('사용자 식별값이 비어 있으면 계정 자료를 내보내지 않는다', () async {
    final unidentified =
        ActivityExportService(helper, userIdentity: const _Identity('  '));
    await expectLater(unidentified.generate(options()), throwsStateError);
  });

  test('세트 중량 제외는 모든 세트·계획 수치를 숨기며 신체 프로필 선택과 분리된다', () async {
    await db
        .insert('body_profile', {'id': 1, 'weight': 73.4, 'muscle_mass': 31.2});
    final planned = [
      {
        ..._plan(name: '풀업'),
        'isBodyweight': true,
        'weight': 73.4,
        'setWeights': [73.4, 73.4]
      },
      {
        ..._plan(name: '덤벨 로우'),
        'weight': 22,
        'setWeights': [22, 22]
      },
      {
        ..._plan(name: '옛 맨몸'),
        'isBodyweight': true,
        'weight': 73.4,
        'setWeights': [73.4, 73.4]
      },
      {
        ..._plan(name: '옛 외부중량'),
        'weight': 22,
        'setWeights': [22, 22]
      },
      {
        ..._plan(name: '계획중량 불일치'),
        'weight': 22,
        'setWeights': [22, 22]
      },
      {
        ..._plan(name: '모호한 운동'),
        'isBodyweight': true,
        'weight': 73.4,
        'setWeights': [73.4, 73.4]
      },
      {
        ..._plan(name: '모호한 운동'),
        'weight': 22,
        'setWeights': [22, 22]
      },
    ];
    await db.insert('workout_day_plans', {
      'user_id': currentUser,
      'date': '2026-12-02',
      'exercises_json': jsonEncode(planned)
    });
    await db.insert('workout_day_plans', {
      'user_id': currentUser,
      'date': '2026-12-03',
      'exercises_json': jsonEncode([
        {
          ..._plan(name: '다른 날짜 운동'),
          'isBodyweight': true,
          'weight': 73.4,
          'setWeights': [73.4, 73.4]
        }
      ])
    });
    await db.insert('workout_day_plans', {
      'user_id': otherUser,
      'date': '2026-12-02',
      'exercises_json': jsonEncode([
        {..._plan(name: '타계정 계획 운동'), 'weight': 73.4}
      ])
    });
    for (final (name, weight, bodyweight) in <(String, double, int?)>[
      ('풀업', 73.4, 1),
      ('덤벨 로우', 22, 0),
      ('옛 맨몸', 73.4, null),
      ('옛 외부중량', 22, null),
      ('계획중량 불일치', 73.4, null),
      ('모호한 운동', 73.4, null),
      ('출처 없는 운동', 73.4, null),
      ('다른 날짜 운동', 73.4, null),
      ('타계정 계획 운동', 73.4, null),
    ]) {
      await db.insert('workout_history', {
        'name': name,
        'date': '2026-12-02',
        'sets': 1,
        'reps': 8,
        'weight': weight,
        'is_bodyweight': bodyweight,
        'is_failed': 0
      });
    }
    String allOutput(ActivityExportDocument document) => [
          document.title,
          document.summary,
          document.details,
          ...document.files.map((file) => file.content)
        ].join('\n');
    String recordedWeight(ActivityExportDocument document, String name) =>
        _file(document, 'workouts_')
            .split('\r\n')
            .firstWhere((line) => line.contains(',$name,'))
            .split(',')[5];

    final excluded = await service.generate(options(weights: false));
    expect(allOutput(excluded), isNot(contains('73.4')));
    expect(allOutput(excluded), isNot(contains('31.2')));
    for (final name in [
      '풀업',
      '옛 맨몸',
      '옛 외부중량',
      '모호한 운동',
      '출처 없는 운동',
      '계획중량 불일치',
      '다른 날짜 운동',
      '타계정 계획 운동'
    ]) {
      expect(recordedWeight(excluded, name), isEmpty, reason: name);
    }
    expect(recordedWeight(excluded, '덤벨 로우'), isEmpty);
    expect(excluded.details, contains('숨김(세트 중량 공유 제외)'));
    expect(excluded.details, contains('현재 계정의 계획으로 추정하지 않습니다'));
    for (final file in excluded.files) {
      expect(file.content, isNot(contains('73.4')), reason: file.name);
    }

    final included = await service.generate(options(body: true));
    expect(included.summary, contains('체중 73.4kg · 근육량 31.2kg'));
    expect(included.details, contains('73.4kg (맨몸·체중 포함 가능)'));
    expect(included.details, contains('73.4kg (체중 포함 여부 미상)'));
    expect(recordedWeight(included, '풀업'), '73.4');
    expect(recordedWeight(included, '출처 없는 운동'), '73.4');
    expect(recordedWeight(included, '덤벨 로우'), '22.0');
    expect(_file(included, 'plans_'), contains(',73.4,'));
  });

  test('전역 legacy 근력은 현재 계정의 동일 이름·날짜·중량 계획으로 출처를 추정하지 않는다', () async {
    await db
        .insert('body_profile', {'id': 1, 'weight': 73.4, 'muscle_mass': 31.2});
    await db.insert('workout_history', {
      'name': '동일 이름',
      'date': '2026-12-02',
      'sets': 1,
      'reps': 8,
      'weight': 73.4,
      'is_bodyweight': null
    });
    await db.insert('workout_day_plans', {
      'user_id': currentUser,
      'date': '2026-12-02',
      'exercises_json': jsonEncode([
        {
          ..._plan(name: '동일 이름'),
          'weight': 73.4,
          'setWeights': [73.4, 73.4],
          'isBodyweight': false
        },
      ])
    });
    final document = await service.generate(options());
    final workout = _file(document, 'workouts_')
        .split('\r\n')
        .firstWhere((line) => line.contains(',동일 이름,'));
    expect(workout.split(',')[5], '73.4');
    expect(workout, contains('체중 포함 여부 미상'));
    final rawLine = document.details
        .split('\n')
        .firstWhere((line) => line.contains('동일 이름') && line.contains('세트 순번'));
    expect(rawLine, contains('73.4kg (체중 포함 여부 미상)'));
    final excluded = await service.generate(options(weights: false));
    expect(_file(excluded, 'workouts_'), isNot(contains('73.4')));
    expect(_file(document, 'plans_'), contains(',73.4,'));
  });

  test('계획 CSV는 계획 20분·10회와 실제 7분·8회를 별도 열에 보존한다', () async {
    final cardio = Exercise.initial(
            id: 'c', name: '걷기', sets: 1, reps: 20, weight: 0, isCardio: true)
        .copyWith(setStatus: [true], setActualReps: [7]);
    final lift =
        Exercise.initial(id: 's', name: '덤벨 로우', sets: 1, reps: 10, weight: 22)
            .copyWith(setStatus: [true], setFailed: [true], setActualReps: [8]);
    final legacy = Exercise.initial(
            id: 'old',
            name: '기존 걷기',
            sets: 1,
            reps: 20,
            weight: 0,
            isCardio: true)
        .copyWith(setStatus: [true], setFailed: [true], setReps: [7]);
    await db.insert('workout_day_plans', {
      'user_id': currentUser,
      'date': '2026-12-02',
      'exercises_json':
          jsonEncode([cardio.toJson(), lift.toJson(), legacy.toJson()])
    });
    await db.insert('workout_history', {
      'name': '덤벨 로우',
      'date': '2026-12-02',
      'sets': 1,
      'reps': 8,
      'weight': 22,
      'is_bodyweight': 0,
      'is_failed': 1
    });
    await db.insert('cardio_history', {
      'user_id': currentUser,
      'date': '2026-12-02',
      'cardio_name': '걷기',
      'duration_minutes': 7
    });
    final document = await service.generate(options());
    final csv = _file(document, 'plans_');
    List<String> row(String name) => csv
        .split('\r\n')
        .firstWhere((line) => line.contains(',$name,'))
        .split(',');
    expect(row('걷기')[3], '20');
    expect(row('걷기')[13], '7');
    expect(row('걷기')[14], '별도 실제 기록');
    expect(row('덤벨 로우')[3], '10');
    expect(row('덤벨 로우')[13], '8');
    expect(row('기존 걷기')[3], isEmpty);
    expect(row('기존 걷기')[13], '7');
    expect(row('기존 걷기')[14], contains('원래 계획 복원 불가'));
    expect(row('기존 걷기')[15], '7');
    expect(document.details, contains('계획 20분 · 실제 7분 (별도 실제 기록)'));
    expect(document.details, contains('계획 10회 · 실제 8회 (별도 실제 기록)'));
    expect(document.details, contains('계획 미상(기존 저장값과 분리 안 됨)'));
    expect(document.summary, contains('유산소(현재 계정): 1건 · 총 7분'));
    expect(_file(document, 'workouts_'), contains(',8,22.0,'));
  });
}
