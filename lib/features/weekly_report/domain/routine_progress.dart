import 'dart:convert';
import '../../../core/data/exercise_name_ko.dart';
import '../../routine/domain/routine_run.dart';
import '../../workout_review/domain/session_review.dart';
import '../../workout_review/domain/session_volume.dart';
import 'cardio_progress.dart';
import 'weekly_metrics_calculator.dart';

const phaseLabels = ['5+', '3+', '1+', '디로드'];
const phaseGoals = [
  [5, 5, 5],
  [3, 3, 3],
  [5, 3, 1],
  [5, 5, 5]
];

String dayKey(DateTime date) => date.toIso8601String().substring(0, 10);
DateTime dayOf(String key) => DateTime.parse('${key}T00:00:00Z');

/// A confirmed mapping, kept separately from the user's original history.
/// first is the one-based index of the first of three main sets.
class CycleLink {
  final String source, runId;
  final int cycle, phase, first;
  const CycleLink(this.source, this.runId, this.cycle, this.phase, this.first);
}

class TrainingEntry {
  final String date, id, name;
  final RoutineRun? run;
  final int planned;
  final List<RecordedExerciseSet> sets;
  final bool recovery, cardio, perHand;
  final StrengthVolumeKind kind;
  final double minutes;
  final CardioMeasurement? measurement;
  final CycleLink? link;
  const TrainingEntry(
      {required this.date,
      required this.id,
      required this.name,
      required this.sets,
      required this.planned,
      this.run,
      this.cardio = false,
      this.perHand = false,
      this.recovery = false,
      this.minutes = 0,
      this.kind = StrengthVolumeKind.external,
      this.measurement,
      this.link});
  String get exercise => ExerciseNameKo.canonicalProgressionName(name);
  String get key => jsonEncode([exercise, kind.name, perHand, cardio]);
  String get source => jsonEncode([date, id, key]);
  bool get complete =>
      planned > 0 &&
      sets.length == planned &&
      sets.map((s) => s.number).toSet().length == planned &&
      sets.every((s) => s.number > 0 && s.number <= planned);
  int get totalReps => sets.fold(0, (n, s) => n + s.actual);
  bool get weighted => !cardio && kind == StrengthVolumeKind.external;
  double? get volume =>
      !weighted || sets.isEmpty || sets.any((s) => (s.weight ?? 0) <= 0)
          ? null
          : sets.fold<double>(0, (n, s) => n + s.weight! * s.actual);
  double? get minimum {
    if (link == null || !complete) return null;
    double value = 0;
    for (final (i, s) in sets.indexed) {
      if ((s.plannedWeight ?? 0) <= 0) return null;
      value += s.plannedWeight! * goal(i);
    }
    return value;
  }

  int goal(int i) {
    final phase = link!.phase;
    if (phase == 3 && sets[i].target != null) return sets[i].target!;
    return phaseGoals[phase][i];
  }

  bool met(int i) =>
      !sets[i].failed &&
      sets[i].actual >= goal(i) &&
      (sets[i].plannedWeight == null ||
          (sets[i].weight ?? 0) >= sets[i].plannedWeight!);
  int get achieved => sets.indexed.where((pair) => met(pair.$1)).length;
  int get extra => link!.phase == 3
      ? 0
      : (sets.last.actual - goal(2)).clamp(0, sets.last.actual);
  List<int> get starts {
    if (!weighted) return const [];
    final numbers = sets.map((s) => s.number).toSet();
    if (numbers.length != sets.length) return const [];
    final usable = sets
        .where((s) => (s.weight ?? 0) > 0 && s.actual >= 0 && s.number > 0)
        .map((s) => s.number)
        .toSet();
    return [
      for (final n in usable)
        if (usable.contains(n + 1) && usable.contains(n + 2)) n
    ];
  }

  TrainingEntry? attach(CycleLink l) {
    if (l.source != source ||
        l.phase < 0 ||
        l.phase > 3 ||
        l.cycle < 1 ||
        l.cycle > 99 ||
        !starts.contains(l.first) ||
        recovery && l.phase != 3) {
      return null;
    }
    final main = [
      for (int i = 0; i < 3; i++)
        sets.firstWhere((s) => s.number == l.first + i)
    ];
    return TrainingEntry(
        date: date,
        id: id,
        name: name,
        perHand: perHand,
        planned: 3,
        sets: [
          for (final (i, s) in main.indexed)
            RecordedExerciseSet(i + 1, s.actual, s.weight, s.intensity,
                failed: s.failed,
                target: s.target,
                plus: s.plus,
                plannedWeight: s.plannedWeight)
        ],
        link: l,
        recovery: l.phase == 3);
  }

  static TrainingEntry fromReview(SessionReview session, ExerciseReview e,
          {CardioMeasurement? measurement}) =>
      TrainingEntry(
          date: session.date,
          id: e.id,
          name: e.name,
          run: session.run,
          planned: e.plannedSets,
          sets: e.setDetails ?? const [],
          recovery: session.isDeloadSession,
          cardio: e.isCardio,
          minutes: e.cardioMinutes,
          perHand: e.perHand,
          measurement: measurement,
          kind: strengthVolumeKind(e.name,
              isBodyweight: e.isBodyweight, unit: e.targetUnit));
}

class CycleComparison {
  final TrainingEntry current;
  final TrainingEntry? prior;
  const CycleComparison(this.current, this.prior);
  RecordedExerciseSet get now => current.sets.last;
  RecordedExerciseSet? get before => prior?.sets.last;
  double get kg => now.weight! - before!.weight!;
  int get reps => now.actual - before!.actual;
  bool get mixed => before != null && kg * reps < 0;
  bool get similar =>
      before?.intensity != null &&
      now.intensity != null &&
      (now.intensity! - before!.intensity!).abs() <= 1;
  bool get canAssess =>
      similar && !mixed && current.achieved == 3 && prior!.achieved == 3;
  // Only genuinely hard sets, never assumed RPE or a calculated single.
  static double? estimate(RecordedExerciseSet s) => s.actual >= 2 &&
          s.actual <= 10 &&
          (s.intensity ?? 0) >= 9 &&
          (s.intensity ?? 0) <= 10 &&
          !s.failed &&
          (s.weight ?? 0) > 0
      ? WeeklyMetricsCalculator.epley1RM(s.weight!, s.actual)
      : null;
}

class ProgressGroup {
  final String id, title, program;
  final List<TrainingEntry> entries;
  final RoutineRun? run;
  const ProgressGroup(this.id, this.title, this.program, this.entries,
      {this.run});
  bool get cycles => program == '531';
  String get latest => entries.last.date;
  List<String> get keys => entries.map((e) => e.key).toSet().toList();
  List<TrainingEntry> forKey(String key) =>
      entries.where((e) => e.key == key).toList();
  List<int> get cycleNumbers =>
      entries.map((e) => e.link!.cycle).toSet().toList()..sort();
  TrainingEntry? at(String key, int cycle, int phase) => entries
      .where((e) =>
          e.key == key && e.link?.cycle == cycle && e.link?.phase == phase)
      .firstOrNull;
  CycleComparison? compare(String key, int cycle, int phase) {
    final e = at(key, cycle, phase);
    if (e == null || phase == 3) return null;
    return CycleComparison(e, at(key, cycle - 1, phase));
  }

  bool get repetitionBased => const {
        'beginner_muscle',
        'upper_lower_dumbbell',
        'foundation_bodyweight'
      }.contains(program);
  bool get habit => program == 'beginner_habit';
  bool get mixed => program == 'beginner_mixed' || program == 'beginner_diet';

  /// Use comparable prescriptions only. Never turn a failed attempt into a
  /// completed weight, or connect two different dumbbell sizes by repetitions.
  ({String unit, String condition, List<(String, double?)> points}) series(
      String key) {
    final history = forKey(key).where((e) => !e.recovery).toList();
    if (history.isEmpty) {
      return (
        unit: '',
        condition: '일반 회차 기록이 필요해요.',
        points: <(String, double?)>[]
      );
    }
    final anchor = history.last;
    if (anchor.cardio) {
      final m = anchor.measurement;
      final result = m?.compare(history.map((e) => e.measurement).nonNulls);
      if (result == null || result.records.isEmpty) {
        return (
          unit: '분',
          condition: '거리·코스·강도가 필요해요. 운동 시간만 표시해요.',
          points: [(anchor.date, anchor.minutes)]
        );
      }
      final distance = result.metric == CardioProgressMetric.distance;
      return (
        unit: distance ? 'km' : '분',
        condition: '${m!.course} · ${distance ? "같은 시간" : "같은 거리"} · 비슷한 체감 강도',
        points: [
          for (final item in result.records) (item.date, result.value(item))
        ]
      );
    }
    final reps = (repetitionBased && anchor.weighted) ||
        anchor.kind == StrengthVolumeKind.bodyweight;
    final assisted = anchor.kind == StrengthVolumeKind.assisted;
    final timed = anchor.kind == StrengthVolumeKind.timed;
    final unit = timed
        ? '초'
        : reps
            ? '회'
            : 'kg';
    final targets = anchor.sets.map((s) => s.target).toSet();
    final weights = anchor.sets.map((s) => s.weight).toSet();
    final sameLoad = weights.length == 1 ? weights.first : null;
    final target = targets.length == 1 ? targets.first : null;
    final actuals = anchor.sets.map((s) => s.actual).toSet();
    final observed = target == null &&
        targets.length == 1 &&
        actuals.length == 1 &&
        actuals.first > 0;
    final label = timed
        ? '유지 시간'
        : assisted
            ? '보조 중량'
            : reps
                ? '총반복 수'
                : observed
                    ? '기록 중량'
                    : '완수 중량';
    final condition = [
      label,
      '${anchor.planned}세트',
      if (!reps && target != null) '세트당 $target회',
      if (!reps && observed) '세트당 ${actuals.first}회 · 목표 미확인',
      if (reps && anchor.weighted && sameLoad != null)
        '${anchor.perHand ? "한 손 " : ""}${sameLoad}kg'
    ].join(' · ');
    final points = <(String, double?)>[];
    for (final e in history.reversed) {
      if (e.planned != anchor.planned) break;
      if (!e.complete) {
        points.add((e.date, null));
        continue;
      }
      if (reps &&
          e.weighted &&
          (sameLoad == null ||
              sameLoad <= 0 ||
              e.sets.any((s) => s.weight != sameLoad))) {
        break;
      }
      if (timed || reps) {
        points.add((e.date, e.totalReps.toDouble()));
        continue;
      }
      if (e.sets.any(
          (s) => s.target != target || observed && s.actual != actuals.first)) {
        break;
      }
      final load = e.sets.first.weight;
      final valid = (observed || target != null && target > 0) &&
          load != null &&
          load > 0 &&
          e.sets.every((s) =>
              !s.failed && s.weight == load && s.actual >= (target ?? 0));
      points.add((e.date, valid ? load : null));
    }
    return (unit: unit, condition: condition, points: points.reversed.toList());
  }
}

/// Weeks are anchored to local calendar dates encoded as UTC midnights.
class TrainingWeek {
  final DateTime start;
  final List<TrainingEntry> entries;
  final int? scheduled;
  final bool open;
  TrainingWeek(this.start, this.entries, this.scheduled, this.open);
  int get days => entries.map((e) => e.date).toSet().length;
  double get minutes => entries.fold(0.0, (n, e) => n + e.minutes);
  int get sets =>
      entries.where((e) => !e.cardio).fold(0, (n, e) => n + e.sets.length);
  int get reps => entries
      .where((e) => !e.cardio && e.kind != StrengthVolumeKind.timed)
      .fold(0, (n, e) => n + e.totalReps);
  double? get volume {
    final items = entries.map((e) => e.volume).nonNulls;
    return items.isEmpty ? null : items.reduce((a, b) => a + b);
  }

  static List<TrainingWeek> recent(ProgressGroup group, String end, int count) {
    final last = dayOf(end),
        monday = last.subtract(Duration(days: last.weekday - 1));
    final run = group.run;
    final first = dayOf(run?.start ?? group.entries.first.date);
    final weeks = <TrainingWeek>[];
    for (int i = count - 1; i >= 0; i--) {
      final start = monday.subtract(Duration(days: 7 * i));
      final until = start.add(const Duration(days: 6));
      if (until.isBefore(first)) continue;
      final dates = [for (int d = 0; d < 7; d++) start.add(Duration(days: d))]
          .where((date) => !date.isBefore(first) && !date.isAfter(last));
      final data = group.entries
          .where((e) =>
              e.date.compareTo(dayKey(start)) >= 0 &&
              e.date.compareTo(dayKey(until)) <= 0 &&
              e.date.compareTo(end) <= 0)
          .toList();
      weeks.add(TrainingWeek(
          start,
          data,
          run == null || run.weekdays.isEmpty
              ? null
              : dates.where((d) => run.weekdays.contains(d.weekday)).length,
          until.isAfter(last)));
    }
    return weeks;
  }
}
