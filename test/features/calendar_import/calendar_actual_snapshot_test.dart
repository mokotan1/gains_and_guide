import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/data/common_exercise_catalog.dart';
import 'package:gains_and_guide/core/data/exercise_name_ko.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/calendar_import/domain/calendar_catalog_matcher.dart';
import 'package:gains_and_guide/features/calendar_import/domain/calendar_event_parser.dart';
import 'package:gains_and_guide/features/calendar_import/domain/device_calendar.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

// Opt-in only. Keep the user's snapshot outside source control:
// flutter test test/features/calendar_import/calendar_actual_snapshot_test.dart
//   --dart-define=CALENDAR_SNAPSHOT_PATH=<private-local-file>
const _snapshotPath = String.fromEnvironment('CALENDAR_SNAPSHOT_PATH');
const _owner = 'private-snapshot-test-user';

void main() {
  test('actual calendar snapshot parses and persists through real SQLite',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final repository = RoutineRepository(helper);
    await _seedCatalog(db);
    final catalog = <CalendarCatalogExercise>[
      for (final table in ['exercise_catalog', 'cardio_catalog'])
        for (final row in await db.query(table))
          CalendarCatalogExercise(
            catalogId: row['id'] as int,
            isCardio: table == 'cardio_catalog',
            name: row['name'] as String,
            displayName: ExerciseNameKo.get(row['name'] as String),
            equipment: row['equipment'] as String? ?? '',
            category: row['category'] as String? ?? 'cardio',
          ),
    ];
    final parser = CalendarEventParser(CalendarCatalogMatcher(catalog));
    final raw = jsonDecode(await File(_snapshotPath).readAsString()) as List;
    expect(raw, hasLength(13),
        reason: 'Run the complete 13-event private sample.');
    final events = raw.map((value) {
      final row = Map<String, dynamic>.from(value as Map);
      return DeviceCalendarEvent(
        id: row['id'] as String,
        calendarId: 'private-calendar-validation',
        title: row['title'] as String,
        description: row['description'] as String,
        start: DateTime.parse(row['start'] as String),
        end: DateTime.parse(row['end'] as String),
        allDay: false,
      );
    }).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    expect(events.map((event) => event.sourceKey).toSet(), hasLength(13));

    final planned = <String, List<Exercise>>{};
    final completed = <String, List<Exercise>>{};
    final sourcePlans = <String, List<Exercise>>{};
    var confirmations = 0, alternatives = 0, customNames = 0;
    final customNameKinds = <String, int>{};
    var totalPlanDrafts = 0, totalPerformedDrafts = 0;
    var weightRanges = 0, repRanges = 0, plusSets = 0;
    final parsingFailures = <String>[];
    final sourceNumberFailures = <String>[];

    List<Exercise> resolve(List<CalendarExerciseDraft> drafts, int eventIndex) {
      final result = <Exercise>[];
      for (var index = 0; index < drafts.length; index++) {
        final draft = drafts[index];
        Exercise? exercise;
        if (!draft.requiresCatalogChoice && draft.problems.isEmpty) {
          exercise = draft.exercise;
        } else {
          // This is an explicit simulated preview selection, never a claim
          // that the product should automatically choose a generic variant.
          confirmations++;
          if (draft.alternative) alternatives++;
          final choices = [...draft.candidates]
            ..sort((a, b) => a.entry.key.compareTo(b.entry.key));
          final lyingCurl = choices
              .where((candidate) => candidate.entry.name == 'Lying Leg Curls');
          final latPulldown = choices.where(
              (candidate) => candidate.entry.name == 'Wide-Grip Lat Pulldown');
          final chosen = lyingCurl.firstOrNull ??
              (draft.alternative ? latPulldown.firstOrNull : null) ??
              choices.firstOrNull;
          if (chosen != null) {
            exercise = draft.resolve(catalog: chosen.entry);
          } else {
            customNames++;
            customNameKinds.update(draft.rawName, (count) => count + 1,
                ifAbsent: () => 1);
            exercise = draft.resolve(useOriginalName: true);
          }
        }
        if (exercise == null) {
          parsingFailures.add('event ${eventIndex + 1}, row ${index + 1}: '
              '${draft.problems.join('; ')}');
          continue;
        }
        final details = exercise.calendarDetails!;
        expect(details.rawText.trim(), isNotEmpty);
        expect(details.sourceKey, events[eventIndex].sourceKey);
        expect(
            RegExp(r'\bTM\b|마지막\s*세트|^보조:|^참고:|^C\d+\s+\d+주차')
                .hasMatch(details.rawText.trim()),
            isFalse,
            reason: 'Training-max headers and notes cannot become exercises.');
        expect(exercise.sets, draft.parsedSets,
            reason: 'No missing set count may be invented by confirmation.');
        expect(exercise.setReps.first, draft.parsedReps,
            reason: 'No missing repetitions/minutes may be invented.');
        if (details.minWeights.any((weight) => weight != null)) weightRanges++;
        if (details.repMax.any((reps) => reps != null)) repRanges++;
        plusSets += details.amrap.where((value) => value).length;
        try {
          _assertSourceNumbers(exercise);
        } catch (error) {
          sourceNumberFailures
              .add('event ${eventIndex + 1}, row ${index + 1}: $error');
        }
        result.add(exercise);
      }
      return result;
    }

    for (var index = 0; index < events.length; index++) {
      final event = events[index];
      final parsed = parser.parse(
          title: event.title,
          description: event.description,
          sourceId: event.sourceKey);
      expect(parsed.fatalError, isNull);
      totalPlanDrafts += parsed.planDrafts.length;
      totalPerformedDrafts += parsed.performedDrafts.length;
      final plan = resolve(parsed.planDrafts, index);
      final actual = resolve(parsed.performedDrafts, index);
      sourcePlans[event.sourceKey] = plan;
      expect(plan, isNotEmpty, reason: 'Every sample event includes a plan.');
      final mainPairs = RegExp(r'(\d+(?:\.\d+)?)\s*[×x]\s*(\d+)\s*(\+)?')
          .allMatches(event.title)
          .toList();
      expect(mainPairs, hasLength(3));
      expect(plan.first.setWeights,
          mainPairs.map((match) => double.parse(match.group(1)!)).toList());
      expect(plan.first.setReps,
          mainPairs.map((match) => int.parse(match.group(2)!)).toList());
      expect(plan.first.calendarDetails!.amrap,
          mainPairs.map((match) => match.group(3) != null).toList());
      if (actual.isEmpty) {
        expect(parsed.reportedComplete, isFalse);
        planned[event.dateKey] = plan;
      } else {
        expect(parsed.reportedComplete, isTrue);
        completed[event.dateKey] = [
          for (final exercise in actual) _linkSourcePlan(exercise, plan),
        ];
      }
    }
    expect(parsingFailures, isEmpty,
        reason: 'Source prescriptions must parse without numeric corrections.');
    expect(totalPlanDrafts, 62);
    expect(totalPerformedDrafts, 18);
    expect(planned, hasLength(9));
    expect(completed, hasLength(4));
    expect(alternatives, 3);
    expect(customNames, 1, reason: customNameKinds.toString());
    expect(weightRanges, greaterThan(0));
    expect(repRanges, greaterThan(0));
    expect(plusSets, 9);
    expect(sourceNumberFailures, isEmpty,
        reason: 'Every actual source range must be preserved.');

    // User data already present before importing must survive verbatim,
    // including a manual exercise on a date receiving a calendar plan.
    final firstFutureDate = planned.keys.first;
    final manual = Exercise.initial(
        id: 'manual-preserved', name: '기존 직접 입력', sets: 1, reps: 7, weight: 13);
    await repository.saveDayPlan(_owner, firstFutureDate, [manual]);
    await repository.saveDayPlan('another-account', firstFutureDate, [manual]);
    await repository.saveDayPlan(_owner, '2030-01-01', [manual]);
    planned[firstFutureDate] = [manual, ...planned[firstFutureDate]!];
    await db.insert('workout_history', {
      'user_id': 'another-account',
      'date': completed.keys.first,
      'name': 'Existing private workout',
      'sets': 1,
      'reps': 7,
      'weight': 13,
    });
    await db
        .insert('body_profile', {'id': 1, 'weight': 72.3, 'muscle_mass': 34});
    await db.insert('progression_history',
        {'name': 'Existing progression', 'weight': 12.5, 'date': '2026-01-01'});
    await db.insert('deload_history', {
      'user_id': _owner,
      'start_date': '2026-01-01',
      'end_date': '2026-01-08',
      'fatigue_score': 25,
      'remaining_sessions': 2,
    });
    final sentinels = {
      for (final table in [
        'body_profile',
        'progression_history',
        'deload_history'
      ])
        table: await db.query(table),
    };
    final otherAccount = await db.query('workout_history',
        where: 'user_id = ?', whereArgs: ['another-account']);
    final expected = <String, String?>{
      for (final date in {...planned.keys, ...completed.keys})
        date: await repository.getDayPlanJson(_owner, date),
    };
    expect(
        await repository.importCalendarWorkouts(_owner, planned, completed,
            expectedPlans: expected),
        13);

    final stored = <String, List<Exercise>>{};
    for (final entry in {...planned, ...completed}.entries) {
      final rawJson = await repository.getDayPlanJson(_owner, entry.key);
      expect(jsonDecode(rawJson!), entry.value.map((e) => e.toJson()).toList());
      final loaded = (await repository.loadDayPlan(_owner, entry.key))!;
      expect(loaded.map((e) => e.toJson()).toList(),
          entry.value.map((e) => e.toJson()).toList());
      stored[entry.key] = loaded;
      expected[entry.key] = rawJson;
      for (final exercise in loaded.where((e) => e.calendarDetails != null)) {
        final details = exercise.calendarDetails!;
        expect(events.any((event) => event.sourceKey == details.sourceKey),
            isTrue);
        expect(details.catalogId == null, exercise.name == '유산소');
        _assertSourceNumbers(exercise);
      }
    }
    expect(stored[firstFutureDate]!.first.toJson(), manual.toJson());
    expect(
        (await repository.loadDayPlan('another-account', firstFutureDate))!
            .single
            .toJson(),
        manual.toJson());
    expect(
        (await repository.loadDayPlan(_owner, '2030-01-01'))!.single.toJson(),
        manual.toJson());
    for (final sentinel in sentinels.entries) {
      expect(await db.query(sentinel.key), sentinel.value);
    }
    expect(
        await db.query('workout_history',
            where: 'user_id = ?', whereArgs: ['another-account']),
        otherAccount);

    final strength = await db.query('workout_history',
        where: 'user_id = ?', whereArgs: [_owner], orderBy: 'id');
    final cardio = await db.query('cardio_history',
        where: 'user_id = ?', whereArgs: [_owner], orderBy: 'id');
    final commits = await db.query('workout_session_commits',
        where: 'user_id = ?', whereArgs: [_owner]);
    expect(strength, hasLength(46));
    expect(cardio, hasLength(3));
    expect(commits, hasLength(4));
    expect(cardio.map((row) => row['duration_minutes']), everyElement(15));
    expect(cardio.map((row) => row['external_id']).toSet(), hasLength(3));
    expect(cardio.every((row) => row['source'] == 'calendar'), isTrue);
    for (final entry in completed.entries) {
      for (final exercise in entry.value.where((e) => !e.isCardio)) {
        final history = strength
            .where((row) =>
                row['date'] == entry.key && row['name'] == exercise.name)
            .toList();
        expect(history.map((row) => row['weight']), exercise.setWeights);
        expect(history.map((row) => row['reps']), exercise.setActualReps);
        expect(history.map((row) => row['is_deload']), everyElement(1));
      }
    }
    final lastActual = stored[completed.keys.last]!;
    final ohp = lastActual.first;
    expect(ohp.setWeights, [22.5, 30, 40]);
    expect(ohp.calendarDetails!.plannedWeights, [22.5, 30, 35]);
    expect(ohp.setActualReps, [5, 5, 5]);
    final hanging = lastActual.firstWhere(
        (exercise) => exercise.calendarDetails!.rawName.contains('행잉'));
    expect(hanging.sets, 4);
    expect(hanging.setActualReps, [12, 12, 12, 12]);
    expect(
        sourcePlans[hanging.calendarDetails!.sourceKey]!
            .firstWhere((e) => e.calendarDetails!.rawName.contains('행잉'))
            .sets,
        3);
    expect(lastActual.every((e) => e.calendarDetails!.reportedFatigue == 10),
        isTrue);

    expect(
        await repository.importCalendarWorkouts(_owner, planned, completed,
            expectedPlans: expected),
        0);
    expect(
        await db.query('workout_history',
            where: 'user_id = ?', whereArgs: [_owner], orderBy: 'id'),
        strength);
    expect(
        await db.query('cardio_history',
            where: 'user_id = ?', whereArgs: [_owner], orderBy: 'id'),
        cardio);
    expect(
        await db.query('workout_session_commits',
            where: 'user_id = ?', whereArgs: [_owner]),
        commits);

    // A real occurrence key includes its instant: the same provider ID on a
    // later date imports once independently, then deduplicates on replay.
    final original =
        events.firstWhere((event) => planned.containsKey(event.dateKey));
    final recurrence = DeviceCalendarEvent(
      id: original.id,
      calendarId: original.calendarId,
      title: original.title,
      description: original.description,
      start: original.start.add(const Duration(days: 28)),
      end: original.end.add(const Duration(days: 28)),
      allDay: false,
    );
    expect(recurrence.sourceKey, isNot(original.sourceKey));
    final repeated = parser.parse(
        title: recurrence.title,
        description: recurrence.description,
        sourceId: recurrence.sourceKey);
    final recurrenceRows = <Exercise>[];
    for (final draft in repeated.planDrafts) {
      final selected = draft.candidates
          .where((candidate) => candidate.entry.name == 'Lying Leg Curls')
          .firstOrNull;
      final exercise = draft.requiresCatalogChoice
          ? draft.resolve(catalog: selected?.entry)
          : draft.exercise;
      expect(exercise, isNotNull);
      recurrenceRows.add(exercise!);
    }
    expect(
        recurrenceRows.map((e) => e.id).toSet().intersection(
            sourcePlans[original.sourceKey]!.map((e) => e.id).toSet()),
        isEmpty);
    expect(
        await repository.importCalendarWorkouts(
            _owner, {recurrence.dateKey: recurrenceRows}, {},
            expectedPlans: {recurrence.dateKey: null}),
        1);
    expect(
        await repository.importCalendarWorkouts(_owner, {
          recurrence.dateKey: recurrenceRows
        }, {}, expectedPlans: {
          recurrence.dateKey:
              await repository.getDayPlanJson(_owner, recurrence.dateKey),
        }),
        0);
    expect(
        await db.query('workout_session_commits',
            where: 'user_id = ?', whereArgs: [_owner]),
        commits);

    // Counts only: never print or copy private source text/IDs to public output.
    // ignore: avoid_print
    print(jsonEncode({
      'actualEvents': events.length,
      'planDrafts': totalPlanDrafts,
      'performedDrafts': totalPerformedDrafts,
      'importedPlanDates': planned.length,
      'importedCompletedDates': completed.length,
      'explicitConfirmations': confirmations,
      'alternativeSelections': alternatives,
      'customNameConfirmations': customNames,
      'historyStrengthSets': strength.length,
      'historyCardioRows': cardio.length,
      'sourceMetadataRoundTrip': true,
      'duplicateReplayChanges': 0,
      'recurrenceNewDateChanges': 1,
      'recurrenceReplayChanges': 0,
      'sentinelUserDataPreserved': true,
    }));
  },
      skip: _snapshotPath.isEmpty
          ? 'Pass CALENDAR_SNAPSHOT_PATH to opt in.'
          : false);
}

Future<void> _seedCatalog(Database db) async {
  final content =
      jsonDecode(await File('assets/data/exercises.json').readAsString())
          as Map<String, dynamic>;
  final batch = db.batch();
  String text(Object? raw) =>
      raw is List ? raw.join(', ') : raw as String? ?? '';
  for (final value in content['exercises'] as List) {
    final row = Map<String, dynamic>.from(value as Map);
    final cardio = row['category'] == 'cardio';
    batch.insert(cardio ? 'cardio_catalog' : 'exercise_catalog', {
      'name': row['name'],
      'equipment': text(row['equipment']),
      'instructions': text(row['instructions']),
      'level': text(row['level']),
      if (!cardio) ...{
        'category': row['category'],
        'primary_muscles': text(row['primary_muscles']),
        'secondary_muscles': text(row['secondary_muscles']),
        'force_type': text(row['force']),
        'mechanic': text(row['mechanic']),
      },
    });
  }
  for (final addition in CommonExerciseCatalog.additions) {
    batch.insert(addition.isCardio ? 'cardio_catalog' : 'exercise_catalog',
        addition.toDbRow());
  }
  await batch.commit(noResult: true);
}

Exercise _linkSourcePlan(Exercise actual, List<Exercise> plans) {
  final details = actual.calendarDetails!;
  final matching = plans.where((plan) {
    final source = plan.calendarDetails!;
    return (details.catalogId != null &&
            details.catalogId == source.catalogId &&
            details.catalogIsCardio == source.catalogIsCardio) ||
        CalendarCatalogMatcher.normalize(details.rawName) ==
            CalendarCatalogMatcher.normalize(source.rawName);
  }).firstOrNull;
  if (matching == null) return actual;
  final sameCount = actual.sets == matching.sets;
  return actual.copyWith(
    reps: sameCount ? matching.reps : actual.reps,
    setReps: sameCount ? matching.setReps : actual.setReps,
    calendarDetails: details.copyWith(
      plannedWeights: matching.setWeights,
      repMax: matching.calendarDetails!.repMax,
      amrap: matching.calendarDetails!.amrap,
      perHand: details.perHand || matching.calendarDetails!.perHand,
    ),
  );
}

void _assertSourceNumbers(Exercise exercise) {
  final details = exercise.calendarDetails!;
  final raw = details.rawText;
  final bodyweightRange =
      RegExp(r'맨몸\s*~\s*(\d+(?:\.\d+)?)\s*kg').firstMatch(raw);
  if (bodyweightRange != null) {
    expect(exercise.isBodyweight, isTrue);
    expect(exercise.setWeights, everyElement(0),
        reason:
            'Bodyweight-to-weight range cannot become a fixed upper weight.');
    expect(details.minWeights, everyElement(0));
    expect(details.maxWeights,
        everyElement(double.parse(bodyweightRange.group(1)!)));
  }
  final perHandRange =
      RegExp(r'한\s*손\s*(\d+(?:\.\d+)?)\s*~\s*(\d+(?:\.\d+)?)\s*kg')
          .firstMatch(raw);
  if (perHandRange != null) {
    expect(details.perHand, isTrue);
    expect(exercise.setWeights, everyElement(0));
    expect(
        details.minWeights, everyElement(double.parse(perHandRange.group(1)!)));
    expect(
        details.maxWeights, everyElement(double.parse(perHandRange.group(2)!)));
  }
  final targetRange = RegExp(r'3\s*[×x]\s*(\d+)\s*~\s*(\d+)').firstMatch(raw);
  if (targetRange != null && details.section != 'performed') {
    expect(exercise.sets, 3);
    expect(exercise.setReps, everyElement(int.parse(targetRange.group(1)!)));
    expect(details.repMax, everyElement(int.parse(targetRange.group(2)!)));
  }
  if (exercise.isCardio) {
    final minutes = RegExp(r'(\d+)\s*분').firstMatch(raw);
    expect(minutes, isNotNull);
    expect(exercise.sets, 1);
    expect(exercise.setReps, [int.parse(minutes!.group(1)!)]);
    expect(details.targetUnit, 'minutes');
  }
}
