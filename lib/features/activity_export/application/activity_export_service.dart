import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/user_identity.dart';
import '../../../core/constants/health_sync_constants.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/domain/models/user_profile.dart';
import '../../../core/providers/repository_providers.dart';
import '../../nutrition/domain/food_entry.dart';
import '../data/export_csv.dart';
import '../domain/activity_export.dart';
import '../domain/workout_export.dart';

final activityExportServiceProvider = Provider<ActivityExportService>((ref) =>
    ActivityExportService(DatabaseHelper.instance,
        userIdentity: ref.watch(userIdentityProvider)));

class ActivityExportService {
  final DatabaseHelper _helper;
  final UserIdentity _identity;
  ActivityExportService(DatabaseHelper helper,
      {required UserIdentity userIdentity})
      : _helper = helper,
        _identity = userIdentity;

  static (String, String) _period(DateTime from, DateTime through) {
    if (from.year < 1 ||
        from.year > 9999 ||
        through.year < 1 ||
        through.year > 9999) {
      throw ArgumentError('1년부터 9999년까지의 실제 날짜를 선택해 주세요');
    }
    final start = workoutExportDate(from), end = workoutExportDate(through);
    validateNutritionDate(start);
    validateNutritionDate(end);
    if (start.compareTo(end) > 0) throw ArgumentError('시작일이 종료일보다 늦습니다');
    final days = DateTime.utc(through.year, through.month, through.day)
            .difference(DateTime.utc(from.year, from.month, from.day))
            .inDays +
        1;
    if (days > 366) throw ArgumentError('한 번에 최대 366일까지 공유할 수 있습니다');
    return (start, end);
  }

  Future<WorkoutExport> loadWorkout(
    DateTime from,
    DateTime through, {
    bool includeDeviceHistory = false,
  }) async {
    final (start, end) = _period(from, through);
    final uid = _identity.userId;
    if (uid.trim().isEmpty) throw StateError('사용자 식별 정보가 없습니다');
    final db = await _helper.database;
    final data = await db.rawQuery('''
      SELECT SUBSTR(date,1,10) AS day, date, name, sets, reps, weight, rpe,
             is_bodyweight, is_failed, NULL AS minutes, NULL AS distance,
             NULL AS source, user_id, 0 AS cardio, id
        FROM workout_history
       WHERE SUBSTR(date,1,10) BETWEEN ? AND ?
         AND (user_id = ? OR (? = 1 AND COALESCE(TRIM(user_id), '') = ''))
      UNION ALL
      SELECT SUBSTR(date,1,10), date, cardio_name, NULL, NULL, NULL, rpe,
             NULL, NULL, duration_minutes, distance_km, source, user_id, 1, id
        FROM cardio_history
       WHERE merged_into IS NULL AND SUBSTR(date,1,10) BETWEEN ? AND ? AND user_id = ?
      ORDER BY day, cardio, date, id
    ''', [start, end, uid, includeDeviceHistory ? 1 : 0, start, end, uid]);
    final rows = <WorkoutExportRow>[];
    var deviceRecords = 0;
    num? number(Object? value) => value is num && value.isFinite ? value : null;
    for (final row in data) {
      final date = row['day'] as String;
      if (!_isRealDate(date)) continue;
      final isCardio = row['cardio'] == 1;
      final name = row['name']?.toString() ?? (isCardio ? '유산소' : '근력 운동');
      final deviceRecord = !isCardio && row['user_id'] != uid;
      if (deviceRecord) deviceRecords++;
      rows.add(WorkoutExportRow(
        date: date,
        name: isCardio && name.startsWith(kHealthSyncCardioPrefix)
            ? name.substring(kHealthSyncCardioPrefix.length)
            : name,
        isCardio: isCardio,
        set: number(row['sets']),
        reps: number(row['reps']),
        weight: number(row['weight']),
        rpe: number(row['rpe']),
        isBodyweight: _bodyweightKind(row['is_bodyweight']),
        failed: _bodyweightKind(row['is_failed']),
        minutes: number(row['minutes']),
        distance: number(row['distance']),
        source: deviceRecord ? '계정 미지정 기기 기록' : row['source'] as String?,
      ));
    }
    return WorkoutExport(
      start: start,
      end: end,
      rows: rows,
      deviceRecordCount: deviceRecords,
    );
  }

  Future<ActivityExportDocument> generate(ActivityExportOptions options) async {
    final (start, end) = _period(options.start, options.end);
    final uid = _identity.userId;
    if (uid.trim().isEmpty) throw StateError('사용자 식별 정보가 없습니다');
    final db = await _helper.database;
    // 한 로컬 DB 스냅샷에서 읽어 내보내는 동안의 수정과 섞이지 않게 한다.
    final data = await db.transaction((txn) async {
      final strength = await txn.rawQuery('''
        SELECT name,sets,reps,weight,rpe,date,is_deload,is_failed,is_bodyweight
        FROM workout_history WHERE SUBSTR(date,1,10) >= ? AND SUBSTR(date,1,10) <= ?
          AND (user_id = ? OR COALESCE(TRIM(user_id), '') = '')
        ORDER BY date,id
      ''', [start, end, uid]);
      final cardio = await txn.rawQuery('''
        SELECT cardio_name,duration_minutes,distance_km,calories,rpe,date,source,
          avg_heart_rate,max_heart_rate
        FROM cardio_history WHERE merged_into IS NULL AND user_id = ? AND SUBSTR(date,1,10) >= ? AND SUBSTR(date,1,10) <= ?
        ORDER BY date,id
      ''', [uid, start, end]);
      final plans = await txn.query('workout_day_plans',
          columns: ['date', 'exercises_json'],
          where: 'user_id = ? AND date >= ? AND date <= ?',
          whereArgs: [uid, start, end],
          orderBy: 'date');
      final food = options.includeNutrition
          ? await txn.query('food_entries',
              columns: [
                'date',
                'meal',
                'quantity',
                'food_name',
                'food_unit',
                'food_source',
                'basis_quantity',
                'basis_calories',
                'manufacturer',
                'source_date'
              ],
              where: 'user_id = ? AND date >= ? AND date <= ?',
              whereArgs: [uid, start, end],
              orderBy: 'date,rowid')
          : <Map<String, Object?>>[];
      final targets = options.includeNutrition
          ? await txn.query('nutrition_settings',
              columns: ['daily_calorie_target'],
              where: 'user_id = ?',
              whereArgs: [uid],
              limit: 1)
          : <Map<String, Object?>>[];
      final body = options.includeBodyProfile
          ? await txn.query('body_profile',
              columns: ['weight', 'muscle_mass'], limit: 1)
          : <Map<String, Object?>>[];
      // 온보딩은 단일 로컬 프로필이다. 계정·출생연도·닉네임은 조회하지 않는다.
      final profile = await txn.query('user_profile',
          columns: ['goal', 'level', 'frequency'], limit: 1);
      return (
        strength: strength,
        cardio: cardio,
        plans: plans,
        food: food,
        targets: targets,
        body: body,
        profile: profile
      );
    });
    final goal = data.profile.isEmpty
        ? '미설정'
        : _label(TrainingGoal.values, data.profile.single['goal'],
            (value) => value.label);
    final successfulSets =
        data.strength.where((row) => row['is_failed'] == 0).length;
    final failedSets =
        data.strength.where((row) => row['is_failed'] == 1).length;
    final unknownSets = data.strength.length - successfulSets - failedSets;
    final knownRpes = data.strength
        .map((row) => row['rpe'])
        .whereType<num>()
        .where((value) => value.isFinite)
        .toList(growable: false);
    final knownMinutes = data.cardio
        .map((row) => row['duration_minutes'])
        .whereType<num>()
        .where((value) => value.isFinite)
        .toList(growable: false);
    final totalMinutes =
        knownMinutes.fold<double>(0, (sum, value) => sum + value.toDouble());
    final summaryLines = <String>[
      '운동·활동 기록',
      '기간: $start ~ $end',
      '현재 운동 목적: $goal (현재 설정, 과거 목표 아님)',
      '근력(이 기기, 계정 구분 없음): ${data.strength.length}세트 · 성공 $successfulSets · 미달 $failedSets · 미상 $unknownSets',
      knownRpes.isEmpty
          ? '근력 RPE: 미기록 (0세트 표본)'
          : '근력 RPE 평균 ${(knownRpes.fold<double>(0, (sum, value) => sum + value.toDouble()) / knownRpes.length).toStringAsFixed(1)} (${knownRpes.length}세트 표본)',
      '유산소(현재 계정): ${data.cardio.length}건 · ${knownMinutes.length == data.cardio.length ? '총 ${workoutExportDuration(totalMinutes)}' : '기록 시간 합계 ${workoutExportDuration(totalMinutes)} · 시간 미상 ${data.cardio.length - knownMinutes.length}건'}',
      '저장 계획(현재 계정): ${data.plans.length}일 (실제 수행과 별개)',
      options.includeRecordedWeights
          ? '세트 중량: 저장된 값 포함 (이전·맨몸 기록에는 체중이 포함될 수 있음)'
          : '세트 중량: 공유에서 제외',
    ];
    final lines = <String>[
      '운동·활동 상세 기록',
      '$start ~ $end',
      '근력: 이 기기에 저장한 기록입니다. 계정별 기록이 아닙니다.',
      '유산소·식단·일별 계획: 현재 계정의 로컬 기록만 포함합니다.',
      '기록중량에는 맨몸 운동의 체중이 포함될 수 있습니다. 외부중량 총량으로 해석하지 않습니다.',
      if (!options.includeRecordedWeights) '세트 중량 제외: 운동·계획의 중량 수치는 공유하지 않습니다.',
      '과거 근력 기록의 맨몸 여부가 없으면 계정 소유와 중량 출처를 확인할 수 없어 미상으로 표시합니다. 현재 계정의 계획으로 추정하지 않습니다.',
      ''
    ];
    if (data.profile.isNotEmpty) {
      final p = data.profile.single;
      final level =
          _label(TrainingLevel.values, p['level'], (value) => value.label);
      final frequency = _label(
          WeeklyFrequency.values, p['frequency'], (value) => value.label);
      lines
          .add('현재 온보딩 설정: $goal · $level · $frequency (현재 설정이며 과거 목표가 아닙니다.)');
    }
    lines.addAll(['', '[근력 세트]']);
    summaryLines.addAll(['', '[세트별 운동 기록]']);
    final workoutRows = <List<Object?>>[];
    for (final row in data.strength) {
      final weightContext = _historyWeightContext(row);
      final recordedWeight = row['weight'];
      final weightText = _weightText(
          recordedWeight,
          workoutExportBodyweight(_text(row['name']), weightContext.isBodyweight,
                  recordedWeight is num ? recordedWeight : null)
              ? true
              : weightContext.isBodyweight,
          options.includeRecordedWeights);
      final weight = _sharedWeight(row['weight'], weightContext.isBodyweight,
          options.includeRecordedWeights);
      lines.add(
          '${row['date']} | ${_text(row['name'])} | 세트 순번 ${_text(row['sets'])} | ${_text(row['reps'])}회 | 기록중량 $weightText | 중량 출처 ${weightContext.source} | RPE ${_text(row['rpe'])} | ${_failure(row['is_failed'])} | 디로드 ${_flag(row['is_deload'])}');
      summaryLines.add(
          '${row['date']} · ${_text(row['name'])} · ${_text(row['sets'])}세트: $weightText × ${_text(row['reps'])}회 · ${_failure(row['is_failed'])} · RPE ${row['rpe'] ?? '-'}');
      workoutRows.add([
        '근력',
        row['date'],
        row['name'],
        row['sets'],
        row['reps'],
        weight,
        null,
        null,
        null,
        row['rpe'] ?? 'unknown',
        _rawFlag(row['is_failed']),
        _rawFlag(row['is_deload']),
        null,
        '이 기기의 기록 (계정 구분 없음)',
        null,
        null,
        _boolFlag(weightContext.isBodyweight),
        weightContext.source,
        _weightStatus(row['weight'], weightContext.isBodyweight,
            options.includeRecordedWeights)
      ]);
    }
    if (data.strength.isEmpty) {
      lines.add('선택 기간에 기록된 근력 세트가 없습니다.');
      summaryLines.add('기록된 근력 세트가 없습니다.');
    }
    lines.addAll(['', '[유산소]']);
    if (data.cardio.isNotEmpty) summaryLines.addAll(['', '[유산소 기록]']);
    for (final row in data.cardio) {
      final duration = row['duration_minutes'] is num
          ? workoutExportDuration(row['duration_minutes'] as num)
          : '시간 미기록';
      final distance = _withUnit(row['distance_km'], 'km');
      lines.add(
          '${row['date']} | ${_text(row['cardio_name'])} | $duration | 거리 $distance | 기록 열량 ${_withUnit(row['calories'], 'kcal')} | RPE ${_text(row['rpe'])} | 평균 심박 ${_withUnit(row['avg_heart_rate'], 'bpm')} | 최대 심박 ${_withUnit(row['max_heart_rate'], 'bpm')} | 출처 ${_text(row['source'])}');
      summaryLines.add(
          '${row['date']} · ${_text(row['cardio_name'])} · $duration · 거리 $distance · RPE ${row['rpe'] ?? '-'}');
      workoutRows.add([
        '유산소',
        row['date'],
        row['cardio_name'],
        null,
        null,
        null,
        row['duration_minutes'],
        row['distance_km'],
        row['calories'],
        row['rpe'] ?? 'unknown',
        'unknown',
        'unknown',
        row['source'],
        '현재 계정의 기록',
        row['avg_heart_rate'],
        row['max_heart_rate'],
        'unknown',
        '해당 없음',
        '해당 없음'
      ]);
    }
    if (data.cardio.isEmpty) lines.add('선택 기간에 기록된 유산소가 없습니다.');
    lines.addAll(['', '[선택 회차 계획 스냅샷]', '저장된 계획이며 실제 수행 기록과 구분합니다.']);
    final planRows = <List<Object?>>[];
    for (final plan in data.plans) {
      final exercises = _planExercises(plan['exercises_json']);
      if (exercises == null) {
        lines.add('${plan['date']} | 저장된 계획 형식을 읽을 수 없습니다.');
        planRows.add(
            [plan['date'], '계획 형식 확인 필요', ...List<Object?>.filled(14, null)]);
        continue;
      }
      if (exercises.isEmpty) {
        lines.add('${plan['date']} | 빈 계획(휴식일)');
        planRows.add(
            [plan['date'], '빈 계획(휴식일)', ...List<Object?>.filled(14, null)]);
      }
      for (final ex in exercises) {
        final sets = _planSetCount(ex['sets']);
        if (sets == null) {
          lines.add(
              '${plan['date']} | ${_text(ex['name'])} | 계획 세트 수를 읽을 수 없습니다.');
          planRows.add(
              [plan['date'], ex['name'], ...List<Object?>.filled(14, null)]);
          continue;
        }
        final isBodyweight = _bodyweightKind(ex['isBodyweight']);
        lines.add(
            '${plan['date']} | ${_text(ex['name'])} | $sets세트 | 기본 설정(저장값) ${_text(ex['reps'])}${ex['isCardio'] == true ? '분' : '회'} | 기록중량 ${_weightText(ex['weight'], isBodyweight, options.includeRecordedWeights)}');
        for (int i = 0; i < sets; i++) {
          final reps = _listAt(ex['setReps'], i, ex['reps']);
          final weight = _listAt(ex['setWeights'], i, ex['weight']);
          final recorded = _boolFlag(_listAt(ex['setStatus'], i, null));
          final failed = _boolFlag(_listAt(ex['setFailed'], i, null));
          final rpe = _listAt(ex['setRpe'], i, null);
          final explicitActual =
              _nonnegativeInt(_listAt(ex['setActualReps'], i, null));
          final legacyStored =
              explicitActual == null && (recorded == 1 || failed == 1);
          final plannedReps = legacyStored ? null : reps;
          final actualReps = explicitActual ?? (legacyStored ? reps : null);
          final actualSource = explicitActual != null
              ? '별도 실제 기록'
              : legacyStored
                  ? '기존 저장값 (원래 계획 복원 불가)'
                  : '미기록';
          planRows.add([
            plan['date'],
            ex['name'],
            i + 1,
            plannedReps,
            _sharedWeight(weight, isBodyweight, options.includeRecordedWeights),
            _boolFlag(isBodyweight),
            _boolFlag(ex['isCardio']),
            recorded,
            rpe ?? 'unknown',
            failed,
            '저장 계획 (실제 기록과 별개)',
            '계획의 맨몸 설정',
            _weightStatus(weight, isBodyweight, options.includeRecordedWeights),
            actualReps,
            actualSource,
            reps
          ]);
          lines.add(
              '  ${i + 1}세트: 계획 ${legacyStored ? '미상(기존 저장값과 분리 안 됨)' : '${_text(plannedReps)}${ex['isCardio'] == true ? '분' : '회'}'} · 실제 ${actualReps == null ? '미기록' : '$actualReps${ex['isCardio'] == true ? '분' : '회'}'} ($actualSource) · 기록중량 ${_weightText(weight, isBodyweight, options.includeRecordedWeights)} · 완료 표시 ${_flag(recorded)} · RPE ${_text(rpe)} · 미달 표시 ${_flag(failed)}');
        }
      }
    }
    if (data.plans.isEmpty) lines.add('선택 기간의 저장된 회차 계획이 없습니다.');
    final foodRows = <List<Object?>>[];
    if (options.includeNutrition) {
      lines.addAll(['', '[식단]']);
      summaryLines.addAll(['', '[식단 기록]']);
      final target = data.targets.isEmpty
          ? null
          : data.targets.single['daily_calorie_target'];
      final daily = <String, int>{};
      for (final row in data.food) {
        final food = FoodReference(
            id: 'snapshot',
            name: row['food_name'] as String,
            unit: row['food_unit'] as String,
            source: row['food_source'] as String,
            basisQuantity: (row['basis_quantity'] as num).toDouble(),
            basisCalories: (row['basis_calories'] as num).toDouble());
        final quantity = (row['quantity'] as num).toDouble();
        final kcal = food.caloriesFor(quantity);
        daily.update(row['date'] as String, (value) => value + kcal,
            ifAbsent: () => kcal);
        lines.add(
            '${row['date']} | ${_meal(row['meal'])} | ${food.name} | $quantity${food.unit} | ${kcal}kcal | 기준 ${food.basisQuantity}${food.unit}당 ${food.basisCalories}kcal | 출처 ${food.source} | 제조사 ${_text(row['manufacturer'])} | 출처일 ${_text(row['source_date'])}');
        summaryLines.add(
            '${row['date']} · ${_meal(row['meal'])} · ${food.name} · $quantity${food.unit} · ${kcal}kcal');
        foodRows.add([
          row['date'],
          row['meal'],
          food.name,
          quantity,
          food.unit,
          kcal,
          food.basisQuantity,
          food.basisCalories,
          food.source,
          row['manufacturer'],
          row['source_date']
        ]);
      }
      if (daily.isEmpty) {
        lines.add('선택 기간 식단 미기록. 섭취량을 0kcal로 추정하지 않습니다.');
        summaryLines.add('식단(현재 계정): 미기록 (0kcal로 추정하지 않음)');
      } else {
        for (final day in daily.entries) {
          final comparison = target is num && target.isFinite
              ? ' · 현재 목표 기준 ${_calorieDifference(target - day.value)} (현재 목표로 비교, 과거 당시 목표 아님)'
              : '';
          lines.add('${day.key} 기록 합계 ${day.value}kcal$comparison');
          summaryLines.add('${day.key} 기록 합계 ${day.value}kcal$comparison');
        }
        final avg = daily.values.reduce((a, b) => a + b) / daily.length;
        lines.add(
            '식단이 기록된 ${daily.length}일의 일평균 ${avg.toStringAsFixed(0)}kcal. 미기록일은 평균에서 제외합니다.');
        summaryLines.add(
            '식단(현재 계정): ${data.food.length}건 · 기록된 ${daily.length}일의 일평균 ${avg.toStringAsFixed(0)}kcal (미기록일 제외)');
      }
      lines.add(
          '현재 설정된 하루 열량 목표: ${target == null ? '미설정' : '${target}kcal'} (과거 날짜의 목표가 아닙니다.)');
      summaryLines.add(
          '현재 하루 열량 목표: ${target == null ? '미설정' : '${target}kcal'} (현재값, 과거 목표 아님)');
    }
    if (options.includeBodyProfile) {
      lines.addAll(['', '[현재 신체 프로필 · 이 기기의 단일 로컬 프로필]']);
      if (data.body.isEmpty) {
        lines.add('신체 프로필 미기록');
        summaryLines.add('현재 신체 프로필(이 기기): 미기록');
      } else {
        lines.add(
            '체중 ${_withUnit(data.body.single['weight'], 'kg')} · 근육량 ${_withUnit(data.body.single['muscle_mass'], 'kg')} (현재값, 과거 측정값이 아님)');
        summaryLines.add(
            '현재 신체 프로필(이 기기): 체중 ${_withUnit(data.body.single['weight'], 'kg')} · 근육량 ${_withUnit(data.body.single['muscle_mass'], 'kg')} (현재값, 과거 측정값 아님)');
      }
    }
    final review = options.review;
    if (review != null &&
        _isRealDate(review.date) &&
        review.date.compareTo(start) >= 0 &&
        review.date.compareTo(end) <= 0) {
      summaryLines.addAll([
        '저장된 회차 평가(${review.date}, 한 회차): ${review.performanceSummary}',
        review.hasTrainingData && review.fatigueScore != null
            ? '기존 피로도(${review.date}): ${_number(review.fatigueScore!)} / 100'
            : '기존 피로도(${review.date}): 판정 보류',
      ]);
      lines.addAll([
        '',
        '[저장된 회차 평가 · ${review.date} · 한 회차 스냅샷]',
        review.performanceSummary,
        '근력 ${review.successfulStrengthSets}세트 성공 · ${review.failedStrengthSets}세트 미달 · ${review.recordedStrengthSets}/${review.plannedStrengthSets}세트 기록',
        '유산소 ${review.cardioMinutes}분 · 평균 RPE ${review.averageRpe?.toStringAsFixed(1) ?? '미기록'} (${review.rpeSampleCount}세트 표본)',
        review.hasTrainingData && review.fatigueScore != null
            ? '기존 피로도 ${review.fatigueScore} / 100'
            : '피로도 판정 보류'
      ]);
      for (final ex in review.exercises) {
        lines.add(
            '${ex.name}: ${!options.includeRecordedWeights && !ex.isCardio ? '세트 중량 정보는 포함하지 않습니다.' : ex.comparisonNote}');
      }
    }
    final details = lines.join('\n');
    final summary = summaryLines.join('\n');
    final files = [
      ActivityExportFile(
          name: 'details_${start}_$end.txt',
          mimeType: 'text/plain',
          content: details),
      ActivityExportFile(
          name: 'workouts_${start}_$end.csv',
          mimeType: 'text/csv',
          content: exportCsv([
            '종류',
            '날짜',
            '운동명',
            '세트순번',
            '반복수',
            '기록중량_kg',
            '시간_분',
            '거리_km',
            '기록열량_kcal',
            'RPE',
            '실패_0_1_unknown',
            '디로드_0_1_unknown',
            '출처',
            '기록범위',
            '평균심박_bpm',
            '최대심박_bpm',
            '맨몸_0_1_unknown',
            '중량출처',
            '중량표시'
          ], workoutRows)),
      ActivityExportFile(
          name: 'plans_${start}_$end.csv',
          mimeType: 'text/csv',
          content: exportCsv([
            '날짜',
            '운동명',
            '세트순번',
            '계획반복수_또는_분',
            '기록중량_kg',
            '맨몸_0_1_unknown',
            '유산소_0_1_unknown',
            '완료표시_0_1_unknown',
            'RPE',
            '미달표시_0_1_unknown',
            '구분',
            '중량출처',
            '중량표시',
            '실제반복수_또는_분',
            '실제값근거',
            '원본저장반복수_또는_분'
          ], planRows)),
      if (options.includeNutrition)
        ActivityExportFile(
            name: 'nutrition_${start}_$end.csv',
            mimeType: 'text/csv',
            content: exportCsv([
              '날짜',
              '끼니',
              '음식명',
              '섭취량',
              '단위',
              '열량_kcal',
              '기준량',
              '기준열량_kcal',
              '출처',
              '제조사',
              '출처일'
            ], foodRows))
    ];
    return ActivityExportDocument(
        title: '운동·활동 기록 $start ~ $end',
        summary: summary,
        details: details,
        strengthSetCount: data.strength.length,
        cardioRecordCount: data.cardio.length,
        foodRecordCount: data.food.length,
        planDayCount: data.plans.length,
        files: files);
  }

  static bool? _bodyweightKind(Object? value) => value == true || value == 1
      ? true
      : value == false || value == 0
          ? false
          : null;
  static ({bool? isBodyweight, String source}) _historyWeightContext(
      Map<String, Object?> row) {
    final recorded = _bodyweightKind(row['is_bodyweight']);
    if (recorded != null) {
      return (isBodyweight: recorded, source: '기록의 맨몸 메타데이터');
    }
    return (isBodyweight: null, source: '확인 불가 (체중 포함 여부 미상)');
  }

  static int? _nonnegativeInt(Object? value) => value is num &&
          value.isFinite &&
          value >= 0 &&
          value == value.roundToDouble()
      ? value.toInt()
      : null;

  static Object? _sharedWeight(
          Object? value, bool? isBodyweight, bool includeWeights) =>
      includeWeights ? value : null;
  static String _weightStatus(
      Object? value, bool? isBodyweight, bool includeWeights) {
    if (value == null) return '미기록';
    if (includeWeights) return '포함';
    return '숨김(세트 중량 공유 제외)';
  }

  static String _weightText(
      Object? value, bool? isBodyweight, bool includeWeights) {
    if (value == null) return '미기록';
    if (!includeWeights) {
      return _weightStatus(value, isBodyweight, includeWeights);
    }
    if (value == 0) return isBodyweight == true ? '맨몸' : '추가 중량 없음';
    final kind = isBodyweight == true
        ? '맨몸·체중 포함 가능'
        : isBodyweight == false
            ? '외부중량'
            : '체중 포함 여부 미상';
    return '${value}kg ($kind)';
  }

  static String _text(Object? v) => v?.toString() ?? '미기록';
  static String _withUnit(Object? value, String unit) =>
      value == null ? '미기록' : '$value$unit';
  static String _number(num value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toStringAsFixed(1);
  static String _calorieDifference(num difference) => difference > 0
      ? '남음 ${_number(difference)}kcal'
      : difference < 0
          ? '초과 ${_number(-difference)}kcal'
          : '도달 (차이 0kcal)';
  static Object _rawFlag(Object? v) => v == 0
      ? 0
      : v == 1
          ? 1
          : 'unknown';
  static Object _boolFlag(Object? v) => v == false
      ? 0
      : v == true
          ? 1
          : 'unknown';
  static String _flag(Object? v) => v == 0
      ? '아니오'
      : v == 1
          ? '예'
          : '미상';
  static String _failure(Object? v) => v == 0
      ? '성공'
      : v == 1
          ? '미달'
          : '성공 여부 미상';
  static Object? _listAt(Object? list, int i, Object? fallback) =>
      list is List && i < list.length ? list[i] : fallback;
  static List<Map<String, dynamic>>? _planExercises(Object? value) {
    if (value is! String) return null;
    try {
      final decoded = jsonDecode(value);
      if (decoded is! List || decoded.any((item) => item is! Map)) return null;
      return decoded
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
    } on FormatException {
      return null;
    }
  }

  static int? _planSetCount(Object? value) {
    if (value is! num ||
        !value.isFinite ||
        value < 0 ||
        value > 999 ||
        value != value.roundToDouble()) {
      return null;
    }
    return value.toInt();
  }

  static bool _isRealDate(String date) {
    try {
      validateNutritionDate(date);
      return true;
    } on ArgumentError {
      return false;
    }
  }

  static String _meal(Object? v) =>
      const {
        'breakfast': '아침',
        'lunch': '점심',
        'dinner': '저녁',
        'snack': '간식'
      }[v] ??
      _text(v);
  static String _label<T extends Enum>(
      List<T> values, Object? key, String Function(T) label) {
    for (final value in values) {
      if (value.name == key) return label(value);
    }
    return '미설정';
  }
}
