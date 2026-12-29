import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../../core/data/exercise_name_ko.dart';
import '../../../core/database/database_helper.dart';
import '../../routine/domain/calendar_exercise_details.dart';
import '../../routine/domain/exercise.dart';
import '../../routine/domain/routine_run.dart';
import '../../routine/domain/beginner_program_catalog.dart';
import '../../routine/domain/program_recommendations.dart';
import '../../workout_review/domain/session_review.dart';
import '../../workout_review/domain/session_volume.dart';
import '../domain/routine_progress.dart';

class CycleRepository {
  final DatabaseHelper database;
  final String user;
  const CycleRepository(this.database, this.user);

  Future<Database> _open() async {
    if (user.trim().isEmpty) throw StateError('계정을 확인해 주세요.');
    final db = await database.database;
    await _ensureLinks(db);
    return db;
  }

  static Future<void> _ensureLinks(DatabaseExecutor db) =>
      db.execute('''CREATE TABLE IF NOT EXISTS report_cycle_links(
    user_id TEXT NOT NULL, source TEXT NOT NULL, run_id TEXT NOT NULL,
    exercise TEXT NOT NULL, cycle INTEGER NOT NULL, phase INTEGER NOT NULL,
    first_set INTEGER NOT NULL, PRIMARY KEY(user_id,source),
    UNIQUE(user_id,run_id,exercise,cycle,phase))''');

  // Called only for a new commit. Reopening a report or replaying an import
  // must never recreate a link the user deliberately removed.
  static Future<void> linkCompleted(Transaction txn, String user, String date,
      List<Exercise> exercises) async {
    final candidates = <String, int>{};
    for (final exercise in exercises) {
      final meta = exercise.calendarDetails;
      if (meta == null ||
          exercise.isCardio ||
          exercise.isBodyweight ||
          meta.perHand ||
          meta.targetUnit != 'reps') {
        continue;
      }
      final week =
          meta.cycleWeek ?? CalendarExerciseDetails.trainingWeek(meta.rawText);
      if (week == null || week < 1 || week > 396) continue;
      candidates[exercise.id] = week;
    }
    if (candidates.isEmpty) return;
    final rows = await txn.query('workout_history',
        where: 'user_id = ? AND date = ?', whereArgs: [user, date]);
    final entries = trainingHistory(
        reviews: const [], rows: rows, owner: user, plans: {date: exercises});
    for (final entry in entries) {
      final week = candidates[entry.id];
      if (week == null) continue;
      final cycle = (week - 1) ~/ 4 + 1;
      final phase = (week - 1) % 4;
      final first = entry.mainStart(phase);
      if (first == null) continue;
      await _ensureLinks(txn);
      final run = await _enrollment(txn, user, date, entry.key, week);
      await txn.insert(
          'report_cycle_links',
          {
            'user_id': user,
            'source': entry.source,
            'run_id': run,
            'exercise': entry.key,
            'cycle': cycle,
            'phase': phase,
            'first_set': first,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  static Future<String> _enrollment(
      Transaction txn, String user, String date, String key, int week) async {
    final links = await txn
        .query('report_cycle_links', where: 'user_id = ?', whereArgs: [user]);
    String? run;
    String latest = '';
    for (final row in links) {
      try {
        if (jsonDecode(row['source'] as String) case [String day, _, _]) {
          if (day.compareTo(date) <= 0 && day.compareTo(latest) > 0) {
            latest = day;
            run = row['run_id'] as String;
          }
        }
      } on FormatException {
        continue;
      }
    }
    // W1 across different lifts belongs together. Repeating W1 for a lift
    // after progression starts a fresh enrollment, never overwriting history.
    if (run == null ||
        week == 1 &&
            links.any((r) =>
                r['run_id'] == run &&
                (r['cycle'] != 1 || r['exercise'] == key && r['phase'] == 0))) {
      return const Uuid().v4();
    }
    return run;
  }

  Future<List<CycleLink>> load() async {
    final db = await _open();
    final rows = await db
        .query('report_cycle_links', where: 'user_id = ?', whereArgs: [user]);
    return [
      for (final r in rows)
        CycleLink(r['source'] as String, r['run_id'] as String,
            r['cycle'] as int, r['phase'] as int, r['first_set'] as int)
    ];
  }

  Future<void> save(TrainingEntry entry, CycleLink? link) async {
    if (link != null && (entry.attach(link) == null || link.runId.isEmpty)) {
      throw ArgumentError('메인 세트를 확인해 주세요.');
    }
    final db = await _open();
    await db.transaction((txn) async {
      await txn.delete('report_cycle_links',
          where: 'user_id = ? AND source = ?', whereArgs: [user, entry.source]);
      if (link != null) {
        await txn.insert('report_cycle_links', {
          'user_id': user,
          'source': entry.source,
          'run_id': link.runId,
          'exercise': entry.key,
          'cycle': link.cycle,
          'phase': link.phase,
          'first_set': link.first
        });
      }
    });
  }

  /// Retrieve prescription metadata for imported *actual* rows only. Planned
  /// exercises by themselves must never become historical performance.
  Future<Map<String, List<Exercise>>> imported(String end) async {
    final db = await database.database;
    final rows = await db.query('workout_day_plans',
        columns: ['date', 'exercises_json'],
        where:
            "user_id = ? AND date <= ? AND instr(exercises_json,'calendar_import_') > 0",
        whereArgs: [user, end]);
    final result = <String, List<Exercise>>{};
    for (final row in rows) {
      try {
        final list = jsonDecode(row['exercises_json'] as String) as List;
        result[row['date'] as String] = [
          for (final e in list)
            if (e is Map<String, dynamic> && e['calendarDetails'] != null)
              Exercise.fromJson(e)
        ];
      } on Object {
        // Corrupt optional plans do not invalidate measurements.
        continue;
      }
    }
    return result;
  }
}

final _programs = [...beginnerPrograms(), ...additionalWeeklyPrograms()];

// Keep the original enrollment intact. Only strength days count in this report.
RoutineRun? _strengthSchedule(RoutineRun? run) {
  if (run == null || run.weekdays.isEmpty) return run;
  final preset = _programs.where((p) => p.id == run.program).firstOrNull;
  if (preset == null) return run;
  final days = run.weekdays
      .where((day) =>
          preset.weeklyExercises[day]?.every((e) => e.isCardio) != true)
      .toList();
  return RoutineRun(run.id, run.program, run.title, run.start, days);
}

// Only recognise exact built-in slot IDs from older review archives. Never
// classify free workouts or infer a 5/3/1 cycle from repetitions or weights.
final _legacySlots = <String, (String, String)>{
  for (final program in _programs)
    for (final exercise in program.weeklyExercises.values.expand((e) => e))
      if (!exercise.isCardio) exercise.id: (program.id, program.title),
  for (final slot in [
    's1_a',
    's2_a',
    's3_a',
    's1_b',
    's4_b',
    's5_b',
    's1_c',
    's2_c',
    's3_c'
  ])
    slot: ('stronglifts', 'Stronglifts 5×5'),
  for (final slot in [
    'p1_d1',
    'p2_d1',
    'p1_d4',
    'p2_d4',
    'l1_d2',
    'l2_d2',
    'l1_d5',
    'l2_d5',
    'h1_d3',
    'h2_d3',
    'h1_d6',
    'h2_d6'
  ])
    slot: ('push_pull_legs', 'PPL 3분할'),
};

class ProgressBook {
  final List<TrainingEntry> entries;
  final List<ProgressGroup> groups;
  final List<CycleLink> links;
  const ProgressBook(this.entries, this.groups, this.links);
  List<TrainingEntry> get candidates =>
      entries.reversed.where((e) => e.starts.isNotEmpty).toList();
  factory ProgressBook.build(
      List<TrainingEntry> entries, List<CycleLink> links) {
    final bySource = {for (final l in links) l.source: l};
    final buckets = <String, List<TrainingEntry>>{};
    final sorted = [...entries]..sort((a, b) => a.date.compareTo(b.date));
    final previousRuns = <String, RoutineRun>{};
    RoutineRun? previous;
    for (final e in sorted) {
      final link = bySource[e.source];
      final linked = link == null ? null : e.attach(link);
      if (linked != null) {
        (buckets['531:${link!.runId}'] ??= []).add(linked);
      } else {
        final preset = e.run == null ? _legacySlots[e.id] : null;
        if (preset != null) {
          if (previous?.program != preset.$1) {
            final id = 'legacy:${preset.$1}:${e.date}';
            previous = RoutineRun(id, preset.$1, preset.$2, e.date, const []);
            previousRuns[id] = previous;
          }
          (buckets[previous!.id] ??= []).add(e);
        } else {
          if (e.run != null) previous = null;
          (buckets[e.run?.id ?? 'legacy'] ??= []).add(e);
        }
      }
    }
    final groups = <ProgressGroup>[];
    for (final b in buckets.entries) {
      final run = _strengthSchedule(b.value.first.run ?? previousRuns[b.key]);
      final cycle = b.key.startsWith('531:');
      groups.add(ProgressGroup(
          b.key,
          cycle ? '5/3/1' : run?.title ?? '기타 운동 기록',
          cycle ? '531' : run?.program ?? 'legacy',
          b.value,
          run: run));
    }
    groups.sort((a, b) {
      final order = b.latest.compareTo(a.latest);
      if (order != 0) return order;
      return a.cycles == b.cycles
          ? 0
          : a.cycles
              ? -1
              : 1;
    });
    return ProgressBook(sorted, groups, links);
  }
}

List<TrainingEntry> trainingHistory({
  required List<SessionReview> reviews,
  required List<Map<String, dynamic>> rows,
  required String owner,
  Map<String, List<Exercise>> plans = const {},
}) {
  final result = <TrainingEntry>[];
  final reviewed = <(String, String), List<int>>{};
  for (final r in reviews) {
    for (final e in r.exercises) {
      if (e.recordedSets == 0 || e.isCardio) continue;
      final entry = TrainingEntry.fromReview(r, e);
      (reviewed[(r.date, entry.exercise)] ??= []).add(result.length);
      result.add(entry);
    }
  }
  final byDay = <String, Map<String, List<Map<String, dynamic>>>>{};
  for (final row in rows) {
    final date = row['date'], name = row['name'];
    if (row['user_id'] != owner ||
        row['is_cardio'] == 1 ||
        row['is_cardio'] == true ||
        row['duration_minutes'] != null ||
        date is! String ||
        date.length < 10 ||
        DateTime.tryParse(date) == null ||
        name is! String ||
        name.isEmpty) {
      continue;
    }
    final day = date.substring(0, 10);
    ((byDay[day] ??= {})[name] ??= []).add(row);
  }
  for (final day in byDay.entries) {
    for (final item in day.value.entries) {
      // A review can cover only part of a day. Older reviews also kept
      // totals without the individual sets needed for cycle comparisons.
      final indices = reviewed[(
        day.key,
        ExerciseNameKo.canonicalProgressionName(item.key)
      )];
      if (indices != null &&
          (indices.length != 1 || result[indices.single].sets.isNotEmpty)) {
        continue;
      }
      final prior = indices == null ? null : result[indices.single];
      final rows = item.value;
      final matches = plans[day.key]
          ?.where((e) => !e.isCardio && e.name == item.key)
          .toList();
      final plan = matches?.length == 1 ? matches!.first : null;
      final sets = <RecordedExerciseSet>[];
      for (final row in rows) {
        final n = (row['sets'] as num?)?.toInt(),
            r = (row['reps'] as num?)?.toInt();
        if (n == null || n < 1 || r == null || r < 0) continue;
        final meta = plan?.calendarDetails;
        sets.add(RecordedExerciseSet(n, r, (row['weight'] as num?)?.toDouble(),
            (row['rpe'] as num?)?.toInt(),
            failed: row['is_failed'] == 1,
            plus: meta?.amrap.elementAtOrNull(n - 1) ?? false,
            target: plan?.setReps.elementAtOrNull(n - 1),
            plannedWeight: meta?.plannedWeights.elementAtOrNull(n - 1)));
      }
      if (sets.isEmpty) continue;
      sets.sort((a, b) => a.number.compareTo(b.number));
      final entry = TrainingEntry(
          date: day.key,
          name: prior?.name ?? item.key,
          id: prior?.id ?? plan?.id ?? item.key,
          run: prior?.run,
          sets: sets,
          planned: prior?.planned ?? plan?.sets ?? sets.length,
          perHand: prior?.perHand ?? plan?.calendarDetails?.perHand ?? false,
          recovery: prior?.recovery ?? rows.any((r) => r['is_deload'] == 1),
          kind: prior?.kind ??
              strengthVolumeKind(item.key,
                  isBodyweight: rows.any((r) => r['is_bodyweight'] == 1),
                  unit: plan?.calendarDetails?.targetUnit));
      if (indices == null) {
        result.add(entry);
      } else {
        result[indices.single] = entry;
      }
    }
  }
  return result;
}
