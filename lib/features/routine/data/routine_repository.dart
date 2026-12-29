import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../domain/routine.dart';
import '../domain/exercise.dart';
import '../domain/routine_run.dart';
import 'package:sqflite/sqflite.dart' show Transaction;
import '../../../core/data/workout_remote_sync.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/domain/health/workout_timing.dart';
import '../../../core/providers/repository_providers.dart';
import '../../weekly_report/data/routine_progress_repository.dart';

final routineRepositoryProvider = Provider<RoutineRepository>((ref) {
  return RoutineRepository(DatabaseHelper.instance,
      remoteSync: ref.watch(workoutRemoteSyncProvider));
});

class RoutineRepository {
  // Both existing v31 installations and fresh stores can save a new program.
  static Future<void> _ensureRunColumn(Transaction txn) async {
    final columns = await txn.rawQuery('PRAGMA table_info(routine_exercises)');
    if (!columns.any((c) => c['name'] == 'routine_run')) {
      await txn
          .execute('ALTER TABLE routine_exercises ADD COLUMN routine_run TEXT');
    }
  }

  final DatabaseHelper _dbHelper;
  final WorkoutRemoteSync? _remoteSync;

  RoutineRepository(this._dbHelper, {WorkoutRemoteSync? remoteSync})
      : _remoteSync = remoteSync;

  void _validateDayPlanKey(String userId, String date) {
    if (userId.trim().isEmpty) throw ArgumentError.value(userId, 'userId');
    final parsed = DateTime.tryParse(date);
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
        parsed == null ||
        parsed.year.toString().padLeft(4, '0') != date.substring(0, 4) ||
        parsed.month.toString().padLeft(2, '0') != date.substring(5, 7) ||
        parsed.day.toString().padLeft(2, '0') != date.substring(8, 10)) {
      throw ArgumentError.value(date, 'date', 'YYYY-MM-DD 실제 날짜여야 합니다');
    }
  }

  /// 그날 실제 선택한 A/B 및 회복 처방을 사용자/날짜별 스냅샷으로 보존한다.
  Future<void> saveDayPlan(
      String userId, String date, List<Exercise> exercises) async {
    _validateDayPlanKey(userId, date);
    final snapshot =
        jsonEncode(exercises.map((exercise) => exercise.toJson()).toList());
    final db = await _dbHelper.database;
    await db.transaction((txn) async {
      final changed = await txn.update(
          'workout_day_plans', {'exercises_json': snapshot},
          where: 'user_id = ? AND date = ?', whereArgs: [userId, date]);
      if (changed == 0) {
        await txn.insert('workout_day_plans', {
          'user_id': userId,
          'date': date,
          'exercises_json': snapshot,
        });
      }
    });
  }

  Future<String?> getDayPlanJson(String userId, String date) async {
    _validateDayPlanKey(userId, date);
    final rows = await (await _dbHelper.database).query('workout_day_plans',
        columns: ['exercises_json'],
        where: 'user_id = ? AND date = ?',
        whereArgs: [userId, date],
        limit: 1);
    return rows.isEmpty ? null : rows.single['exercises_json'] as String;
  }

  /// Compare with the user's preview inside one transaction. A concurrent save
  /// or recorded session aborts the whole import instead of losing their work.
  Future<int> importDayPlans(String userId, Map<String, List<Exercise>> plans,
      {required Map<String, String?> expectedPlans}) async {
    if (plans.isEmpty || plans.length > 93) {
      throw ArgumentError('가져올 날짜는 1~93일이어야 합니다.');
    }
    final snapshots = <String, String>{};
    final expected = Map<String, String?>.of(expectedPlans);
    for (final entry in plans.entries) {
      _validateDayPlanKey(userId, entry.key);
      if (!expected.containsKey(entry.key) ||
          entry.value.isEmpty ||
          entry.value.length > 50 ||
          entry.value.map((e) => e.id).toSet().length != entry.value.length ||
          entry.value.any((e) => !_isImportablePrescription(e))) {
        throw ArgumentError('확인한 캘린더 계획만 가져올 수 있습니다.');
      }
      // Freeze the confirmed input before the first await. Callers cannot alter
      // another selected date while this transaction is waiting for SQLite.
      snapshots[entry.key] =
          jsonEncode(entry.value.map((e) => e.toJson()).toList());
    }
    final db = await _dbHelper.database;
    return db.transaction((txn) async {
      var changedDates = 0;
      for (final entry in snapshots.entries) {
        final date = entry.key;
        final completed = await txn.query('workout_session_commits',
            columns: ['session_id'],
            where: 'user_id = ? AND date = ?',
            whereArgs: [userId, date],
            limit: 1);
        final rows = await txn.query('workout_day_plans',
            columns: ['exercises_json'],
            where: 'user_id = ? AND date = ?',
            whereArgs: [userId, date],
            limit: 1);
        final previous =
            rows.isEmpty ? null : rows.single['exercises_json'] as String;
        if (completed.isNotEmpty) throw StateError('$date에는 완료한 운동이 있습니다.');
        if (previous != expected[date]) {
          throw StateError('$date 계획이 바뀌었습니다. 다시 확인해 주세요.');
        }
        final existing = previous == null
            ? <Exercise>[]
            : (jsonDecode(previous) as List)
                .map((row) =>
                    Exercise.fromJson(Map<String, dynamic>.from(row as Map)))
                .toList();
        if (existing.any(_hasRecordedValues)) {
          throw StateError('$date에는 기록 중인 운동이 있습니다.');
        }
        final snapshot = entry.value;
        final canonicalPrevious = previous == null
            ? null
            : jsonEncode(existing.map((e) => e.toJson()).toList());
        if (canonicalPrevious == snapshot) continue;
        if (rows.isEmpty) {
          await txn.insert('workout_day_plans',
              {'user_id': userId, 'date': date, 'exercises_json': snapshot});
        } else {
          await txn.update('workout_day_plans', {'exercises_json': snapshot},
              where: 'user_id = ? AND date = ?', whereArgs: [userId, date]);
        }
        changedDates++;
      }
      return changedDates;
    });
  }

  bool _hasRecordedValues(Exercise e) =>
      e.setStatus.contains(true) ||
      e.setFailed.contains(true) ||
      e.setRpe.any((value) => value != null) ||
      e.setActualReps.any((value) => value != null);

  /// Plans and explicitly confirmed performed sets share one transaction. This
  /// path imports history only; it never applies progression or consumes an
  /// active recovery session.
  Future<int> importCalendarWorkouts(
    String userId,
    Map<String, List<Exercise>> planned,
    Map<String, List<Exercise>> completed, {
    required Map<String, String?> expectedPlans,
  }) async {
    final dates = {...planned.keys, ...completed.keys};
    if (dates.isEmpty ||
        dates.length > 93 ||
        planned.keys.any(completed.containsKey)) {
      throw ArgumentError('날짜마다 계획 또는 실제 기록 하나만 선택해 주세요. (최대 93일)');
    }
    final expected = Map<String, String?>.of(expectedPlans);
    final snapshots = <String, String>{};
    final finishedDates = Set<String>.of(completed.keys);
    final sessions = <String, String>{};
    // Freeze every date before yielding, including mutable set-value lists.
    for (final date in dates) {
      _validateDayPlanKey(userId, date);
      final exercises = (planned[date] ?? completed[date])!;
      if (!expected.containsKey(date) ||
          exercises.isEmpty ||
          exercises.length > 50 ||
          exercises.map((e) => e.id).toSet().length != exercises.length ||
          !exercises.any((e) => e.id.startsWith('calendar_import_')) ||
          exercises.any((e) => !_validCalendarExercise(e))) {
        throw ArgumentError('확인한 캘린더 운동만 가져올 수 있습니다.');
      }
      if (!finishedDates.contains(date)) {
        if (exercises.any(_hasRecordedValues)) {
          throw ArgumentError('계획에는 실제 수행 기록을 넣을 수 없습니다.');
        }
      } else {
        var attempted = 0;
        final sources = <String>{};
        for (final exercise in exercises) {
          for (var i = 0; i < exercise.sets; i++) {
            final performed = exercise.setStatus[i] || exercise.setFailed[i];
            if (performed) {
              if (!exercise.id.startsWith('calendar_import_') ||
                  exercise.calendarDetails?.sourceKey.trim().isNotEmpty !=
                      true ||
                  exercise.setActualReps[i] == null) {
                throw ArgumentError('실제 수행한 세트와 반복수/시간을 확인해 주세요.');
              }
              if (exercise.isCardio &&
                  (exercise.setActualReps[i]! <= 0 ||
                      exercise.calendarDetails?.targetUnit == 'reps')) {
                throw ArgumentError('유산소 실제 시간의 단위를 확인해 주세요.');
              }
              attempted++;
              sources.add(exercise.calendarDetails!.sourceKey);
            } else if (exercise.setActualReps[i] != null ||
                exercise.setRpe[i] != null) {
              throw ArgumentError('수행 여부를 확인하지 않은 실제 값이 있습니다.');
            }
          }
        }
        if (attempted == 0) {
          throw ArgumentError('완료 표시는 실제 세트 기록을 대신할 수 없습니다.');
        }
        final ordered = sources.toList()..sort();
        sessions[date] = 'calendar_import_${const Uuid().v5(
          '6ba7b811-9dad-11d1-80b4-00c04fd430c8',
          jsonEncode([userId, date, ordered]),
        )}';
      }
      snapshots[date] = jsonEncode(exercises.map((e) => e.toJson()).toList());
    }

    final db = await _dbHelper.database;
    final count = await db.transaction((txn) async {
      var changedDates = 0;
      final ordered = snapshots.entries.toList()
        ..sort((a, b) => a.key.compareTo(b.key));
      for (final entry in ordered) {
        final date = entry.key;
        final rows = await txn.query('workout_day_plans',
            columns: ['exercises_json'],
            where: 'user_id = ? AND date = ?',
            whereArgs: [userId, date],
            limit: 1);
        final previous =
            rows.isEmpty ? null : rows.single['exercises_json'] as String;
        if (previous != expected[date]) {
          throw StateError('$date 계획이 바뀌었습니다. 다시 확인해 주세요.');
        }
        List<Exercise> decode(String value) => (jsonDecode(value) as List)
            .map((item) =>
                Exercise.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
        final existing = previous == null ? <Exercise>[] : decode(previous);
        final incoming = decode(entry.value);
        final canonicalPrevious = previous == null
            ? null
            : jsonEncode(existing.map((e) => e.toJson()).toList());
        final commits = await txn.query('workout_session_commits',
            columns: ['session_id'],
            where: 'user_id = ? AND date = ?',
            whereArgs: [userId, date]);
        final sessionId = sessions[date];
        // Recognize a fully identical replay before rejecting recorded values.
        if (sessionId != null &&
            commits.length == 1 &&
            commits.single['session_id'] == sessionId &&
            canonicalPrevious == entry.value) {
          continue;
        }
        if (commits.isNotEmpty) throw StateError('$date에는 완료한 운동이 있습니다.');
        if (existing.any(_hasRecordedValues)) {
          throw StateError('$date에는 기록 중인 운동이 있습니다.');
        }
        final recordedStrength = await txn.query('workout_history',
            columns: ['id'],
            where:
                'SUBSTR(date, 1, 10) = ? AND (user_id = ? OR user_id IS NULL)',
            whereArgs: [date, userId],
            limit: 1);
        final recordedCardio = await txn.query('cardio_history',
            columns: ['id'],
            where: 'SUBSTR(date, 1, 10) = ? AND user_id = ?',
            whereArgs: [date, userId],
            limit: 1);
        if (recordedStrength.isNotEmpty || recordedCardio.isNotEmpty) {
          throw StateError('$date에는 이미 저장한 운동 기록이 있습니다.');
        }
        // The caller may retain manual/unselected rows, but cannot create or
        // modify them through a calendar import.
        final previousById = {
          for (final e in existing) e.id: jsonEncode(e.toJson())
        };
        final incomingIds = incoming.map((e) => e.id).toSet();
        if (existing.any((e) =>
            !e.id.startsWith('calendar_import_') &&
            !incomingIds.contains(e.id))) {
          throw StateError('$date의 기존 운동을 유지한 채 다시 확인해 주세요.');
        }
        for (final e
            in incoming.where((e) => !e.id.startsWith('calendar_import_'))) {
          if (previousById[e.id] != jsonEncode(e.toJson())) {
            throw StateError('$date의 기존 운동이 바뀌었습니다. 다시 확인해 주세요.');
          }
        }
        if (canonicalPrevious == entry.value) continue;
        if (rows.isEmpty) {
          await txn.insert('workout_day_plans', {
            'user_id': userId,
            'date': date,
            'exercises_json': entry.value,
          });
        } else {
          await txn.update('workout_day_plans', {'exercises_json': entry.value},
              where: 'user_id = ? AND date = ?', whereArgs: [userId, date]);
        }
        if (sessionId != null) {
          for (final e in incoming) {
            final performedSets = [
              for (var i = 0; i < e.sets; i++)
                if (e.setStatus[i] || e.setFailed[i]) i
            ];
            for (final i in performedSets) {
              if (e.isCardio) {
                final minutes = e.setActualReps[i]!.toDouble() /
                    (e.calendarDetails?.targetUnit == 'seconds' ? 60 : 1);
                await txn.insert('cardio_history', {
                  'user_id': userId, 'cardio_name': e.name,
                  'duration_minutes': minutes,
                  // A source distance describes this exercise, not each lap.
                  'distance_km': i == performedSets.first
                      ? e.calendarDetails?.distanceKm
                      : null,
                  'rpe': e.setRpe[i]?.toDouble(), 'date': date,
                  'source': 'calendar',
                  'external_id': 'calendar:${jsonEncode([
                        e.calendarDetails!.sourceKey,
                        e.id,
                        i
                      ])}',
                });
              } else {
                await txn.insert('workout_history', {
                  'user_id': userId,
                  'name': e.name,
                  'sets': i + 1,
                  'reps': e.setActualReps[i],
                  'weight': e.setWeights[i],
                  'rpe': e.setRpe[i],
                  'date': date,
                  'is_deload':
                      e.calendarDetails?.isScheduledDeload == true ? 1 : 0,
                  'is_failed': e.setFailed[i] ? 1 : 0,
                  'is_bodyweight': e.isBodyweight ? 1 : 0,
                });
              }
            }
          }
          await txn.insert('workout_session_commits', {
            'user_id': userId,
            'session_id': sessionId,
            'date': date,
          });
          await CycleRepository.linkCompleted(txn, userId, date, incoming);
        }
        changedDates++;
      }
      return changedDates;
    });
    if (finishedDates.isNotEmpty) requestWorkoutSync(_remoteSync, userId);
    return count;
  }

  bool _validCalendarExercise(Exercise e) =>
      e.id.isNotEmpty &&
      e.name.trim().isNotEmpty &&
      e.sets > 0 &&
      e.sets <= 100 &&
      e.reps > 0 &&
      e.reps <= 1000000 &&
      e.weight.isFinite &&
      e.weight >= 0 &&
      e.setStatus.length == e.sets &&
      e.setFailed.length == e.sets &&
      e.setRpe.length == e.sets &&
      e.setWeights.length == e.sets &&
      e.setReps.length == e.sets &&
      e.setActualReps.length == e.sets &&
      e.setWeights.every((v) => v.isFinite && v >= 0) &&
      e.setReps.every((v) => v > 0 && v <= 1000000) &&
      e.setActualReps.every((v) => v == null || (v >= 0 && v <= 1000000));

  bool _isImportablePrescription(Exercise e) =>
      e.id.startsWith('calendar_import_') &&
      e.name.trim().isNotEmpty &&
      e.sets > 0 &&
      e.sets <= 100 &&
      e.reps > 0 &&
      e.weight.isFinite &&
      e.weight >= 0 &&
      e.setStatus.length == e.sets &&
      e.setFailed.length == e.sets &&
      e.setRpe.length == e.sets &&
      e.setWeights.length == e.sets &&
      e.setReps.length == e.sets &&
      e.setActualReps.length == e.sets &&
      e.setWeights.every((value) => value.isFinite && value >= 0) &&
      e.setReps.every((value) => value > 0) &&
      !_hasRecordedValues(e);

  Future<Set<String>> getImportedPlanDates(
      String userId, String start, String end) async {
    _validateDayPlanKey(userId, start);
    _validateDayPlanKey(userId, end);
    final rows = await (await _dbHelper.database).query('workout_day_plans',
        columns: ['date', 'exercises_json'],
        where: 'user_id = ? AND date >= ? AND date <= ?',
        whereArgs: [userId, start, end]);
    return {
      for (final row in rows)
        if ((jsonDecode(row['exercises_json'] as String) as List).any((item) =>
            item is Map &&
            item['id'] is String &&
            (item['id'] as String).startsWith('calendar_import_')))
          row['date'] as String
    };
  }

  Future<bool> hasCommittedWorkoutOnDate(String userId, String date) =>
      _dbHelper.hasCommittedWorkoutOnDate(userId, date);

  Future<bool> isWorkoutSessionCommitted(String userId, String sessionId) =>
      _dbHelper.isWorkoutSessionCommitted(userId, sessionId);

  Future<bool> commitWorkoutSession({
    required String userId,
    required String sessionId,
    required String date,
    required List<Exercise> exercises,
    required List<Map<String, dynamic>> weightHistory,
    required List<Map<String, dynamic>> cardioRows,
    required Map<String, double> progressions,
    required bool completeDeload,
    WorkoutTiming? timing,
  }) async {
    _validateDayPlanKey(userId, date);
    if (sessionId.trim().isEmpty) {
      throw ArgumentError.value(sessionId, 'sessionId');
    }
    final snapshot = jsonEncode(exercises.map((e) => e.toJson()).toList());
    final committed = await _dbHelper.commitWorkoutSession(
        userId: userId,
        sessionId: sessionId,
        date: date,
        dayPlanJson: snapshot,
        onRecorded: weightHistory.isEmpty ||
                !exercises.any((e) => e.calendarDetails != null)
            ? null
            : (txn) => CycleRepository.linkCompleted(txn, userId, date, [
                  for (final json in jsonDecode(snapshot) as List)
                    Exercise.fromJson(json as Map<String, dynamic>)
                ]),
        weightHistory: weightHistory,
        cardioRows: cardioRows,
        progressions: progressions,
        timing: timing,
        completeDeload: completeDeload);
    if (weightHistory.isNotEmpty) requestWorkoutSync(_remoteSync, userId);
    return committed;
  }

  /// 스냅샷이 없으면 null. 명시적인 휴식일 스냅샷은 빈 목록으로 구분한다.
  Future<List<Exercise>?> loadDayPlan(String userId, String date) async {
    _validateDayPlanKey(userId, date);
    final db = await _dbHelper.database;
    final rows = await db.query('workout_day_plans',
        columns: ['exercises_json'],
        where: 'user_id = ? AND date = ?',
        whereArgs: [userId, date],
        limit: 1);
    if (rows.isEmpty) return null;
    final decoded =
        jsonDecode(rows.single['exercises_json'] as String) as List<dynamic>;
    return decoded
        .map(
            (item) => Exercise.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList();
  }

  /// Keep the user's first working load in the plan even if their first
  /// recorded session uses reduced loads.
  Future<void> setMissingStartingWeights(Map<String, double> weights) async {
    final db = await _dbHelper.database;
    final batch = db.batch();
    for (final entry in weights.entries) {
      batch.update('routine_exercises', {'weight': entry.value},
          where: "name = ? AND weight = 0 AND exercise_id GLOB 'beginner_*'",
          whereArgs: [entry.key]);
    }
    await batch.commit(noResult: true);
  }

  /// 루틴 + 운동 + 요일 스케줄을 하나의 트랜잭션으로 저장
  Future<Routine> saveCustomRoutine(Routine routine) async {
    final db = await _dbHelper.database;
    late final int routineId;
    final weekdays = routine.assignedWeekdays.toSet().toList()..sort();

    await db.transaction((txn) async {
      await _ensureRunColumn(txn);
      final run = RoutineRun(const Uuid().v4(), 'custom', routine.name,
          DateTime.now().toIso8601String().split('T').first, weekdays);
      final values = {
        ...routine.toMap()..remove('_id'),
        'custom_weekdays': weekdays.join(','),
      };
      if (routine.id case final id?) {
        routineId = id;
        final updated = await txn
            .update('routine', values, where: '_id = ?', whereArgs: [id]);
        if (updated != 1) throw StateError('루틴을 찾을 수 없어요.');
        await txn.delete('routine_exercises',
            where: 'routine_id = ?', whereArgs: [id]);
        await txn.delete('weekly_schedule',
            where: 'routine_id = ?', whereArgs: [id]);
      } else {
        routineId = await txn.insert('routine', values);
      }

      for (int i = 0; i < routine.exercises.length; i++) {
        await txn.insert(
          'routine_exercises',
          routine.exercises[i].copyWith(run: run).toDbRow(routineId, i),
        );
      }

      for (final weekday in weekdays) {
        await txn.delete('weekly_schedule',
            where: 'weekday = ?', whereArgs: [weekday]);
        await txn.insert('weekly_schedule', {
          'routine_id': routineId,
          'weekday': weekday,
        });
      }
    });

    return routine.copyWith(
        id: routineId, assignedWeekdays: weekdays, customWeekdays: weekdays);
  }

  /// 기존 주간 스케줄을 모두 지우고 새 루틴들로 대체 (프로그램 적용 시)
  Future<void> replaceWeeklyProgram(List<Routine> routines) async {
    final db = await _dbHelper.database;

    await db.transaction((txn) async {
      await _ensureRunColumn(txn);
      final existing =
          await txn.query('routine', where: 'custom_weekdays IS NULL');
      await txn.delete('weekly_schedule');
      for (final row in existing) {
        final id = row['_id'] as int;
        await txn.delete('routine_exercises',
            where: 'routine_id = ?', whereArgs: [id]);
      }
      await txn.delete('routine', where: 'custom_weekdays IS NULL');

      for (final routine in routines) {
        final routineId = await txn.insert('routine', {
          'name': routine.name,
          'description': routine.description,
          'created_at': routine.createdAt,
        });

        for (int i = 0; i < routine.exercises.length; i++) {
          await txn.insert(
            'routine_exercises',
            routine.exercises[i].toDbRow(routineId, i),
          );
        }

        for (final weekday in routine.assignedWeekdays) {
          await txn.insert('weekly_schedule', {
            'routine_id': routineId,
            'weekday': weekday,
          });
        }
      }
    });
  }

  /// 요일별 전체 주간 프로그램 조회 -> Map<int, List<Exercise>>
  Future<Map<int, List<Exercise>>> getWeeklyProgram() async {
    final db = await _dbHelper.database;
    final Map<int, List<Exercise>> result = {};

    final schedules = await db.query('weekly_schedule', orderBy: '_id ASC');
    final routineIds = schedules.map((s) => s['routine_id'] as int).toSet();
    final byRoutine = <int, List<Exercise>>{};

    for (final routineId in routineIds) {
      final exerciseRows = await db.query(
        'routine_exercises',
        where: 'routine_id = ?',
        whereArgs: [routineId],
        orderBy: 'sort_order ASC',
      );
      byRoutine[routineId] = exerciseRows.map(Exercise.fromDbRow).toList();
    }
    for (final schedule in schedules) {
      result[schedule['weekday'] as int] =
          byRoutine[schedule['routine_id'] as int]!;
    }

    return result;
  }

  /// 특정 요일의 운동 목록 조회
  Future<List<Exercise>> getExercisesByWeekday(int weekday) async {
    final db = await _dbHelper.database;
    final schedules = await db.query(
      'weekly_schedule',
      where: 'weekday = ?',
      whereArgs: [weekday],
      orderBy: '_id DESC',
      limit: 1,
    );
    if (schedules.isEmpty) return [];

    final routineId = schedules.first['routine_id'] as int;
    final rows = await db.query(
      'routine_exercises',
      where: 'routine_id = ?',
      whereArgs: [routineId],
      orderBy: 'sort_order ASC',
    );
    return rows.map(Exercise.fromDbRow).toList();
  }

  /// 전체 루틴 목록 (운동 + 요일 포함)
  Future<List<Routine>> getAllRoutinesWithDetails() async {
    final db = await _dbHelper.database;
    final routineRows = await db.query('routine', orderBy: 'created_at DESC');

    final List<Routine> routines = [];
    for (final row in routineRows) {
      final routineId = row['_id'] as int;

      final exerciseRows = await db.query(
        'routine_exercises',
        where: 'routine_id = ?',
        whereArgs: [routineId],
        orderBy: 'sort_order ASC',
      );

      final scheduleRows = await db.query(
        'weekly_schedule',
        where: 'routine_id = ?',
        whereArgs: [routineId],
      );

      routines.add(Routine.fromMap(row).copyWith(
        exercises: exerciseRows.map(Exercise.fromDbRow).toList(),
        assignedWeekdays: scheduleRows.map((s) => s['weekday'] as int).toList()
          ..sort(),
      ));
    }

    return routines;
  }

  /// 루틴 삭제 (FK CASCADE로 routine_exercises, weekly_schedule 함께 삭제)
  Future<int> deleteRoutine(int id) async {
    final db = await _dbHelper.database;
    return await db.delete('routine', where: '_id = ?', whereArgs: [id]);
  }

  /// 주간 프로그램이 비어있는지 확인
  Future<bool> isWeeklyProgramEmpty() async {
    final db = await _dbHelper.database;
    final count =
        await db.rawQuery('SELECT COUNT(*) as cnt FROM weekly_schedule');
    return (count.first['cnt'] as int) == 0;
  }
}
