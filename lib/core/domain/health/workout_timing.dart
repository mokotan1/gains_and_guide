class WorkoutInterval {
  const WorkoutInterval(this.start, this.end);

  final DateTime start;
  final DateTime end;

  Duration get duration => end.difference(start);

  List<String> toJson() => [
        start.toUtc().toIso8601String(),
        end.toUtc().toIso8601String(),
      ];

  static WorkoutInterval? fromJson(Object? json) {
    if (json is! List || json.length != 2) return null;
    final start = _time(json[0]);
    final end = _time(json[1]);
    return start != null && end != null && end.isAfter(start)
        ? WorkoutInterval(start, end)
        : null;
  }

  static List<WorkoutInterval> merge(Iterable<WorkoutInterval> values) {
    final sorted = values.toList()..sort((a, b) => a.start.compareTo(b.start));
    final merged = <WorkoutInterval>[];
    for (final range in sorted) {
      if (merged.isEmpty || range.start.isAfter(merged.last.end)) {
        merged.add(range);
      } else if (range.end.isAfter(merged.last.end)) {
        merged[merged.length - 1] =
            WorkoutInterval(merged.last.start, range.end);
      }
    }
    return merged;
  }
}

/// Carries closed running intervals plus the current foreground/background run.
class WorkoutTimer {
  const WorkoutTimer._(
      this.startedAt, this.runningSince, this.checkpoint, this.closed);

  factory WorkoutTimer.start(DateTime now) =>
      WorkoutTimer._(now, now, now, const []);

  final DateTime startedAt;
  final DateTime? runningSince;
  final DateTime checkpoint;
  final List<WorkoutInterval> closed;

  bool get isRunning => runningSince != null;

  List<WorkoutInterval> intervalsAt(DateTime now) => [
        ...closed,
        if (runningSince case final running? when now.isAfter(running))
          WorkoutInterval(running, now),
      ];

  Duration elapsedAt(DateTime now) => intervalsAt(now)
      .fold(Duration.zero, (elapsed, range) => elapsed + range.duration);

  WorkoutTimer toggleAt(DateTime now) => isRunning
      ? WorkoutTimer._(startedAt, null, now, intervalsAt(now))
      : WorkoutTimer._(startedAt, now, now, closed);

  WorkoutTimer afterRestart() => isRunning ? toggleAt(checkpoint) : this;

  Map<String, Object?> toJsonAt(DateTime now) => {
        'startedAt': startedAt.toUtc().toIso8601String(),
        'runningSince': runningSince?.toUtc().toIso8601String(),
        'checkpoint': now.toUtc().toIso8601String(),
        'intervals': closed.map((range) => range.toJson()).toList(),
      };

  static WorkoutTimer? fromJson(Object? json) {
    if (json is! Map) return null;
    final start = _time(json['startedAt']);
    final running = _time(json['runningSince']);
    if (start == null) return null;
    final checkpoint = _time(json['checkpoint']) ?? running ?? start;
    final intervals = json['intervals'];
    final oldElapsed = json['elapsedMs'];
    final closed = intervals is List
        ? _decodeIntervals(intervals)
        : [
            if (oldElapsed is int && oldElapsed > 0)
              WorkoutInterval(
                  start, start.add(Duration(milliseconds: oldElapsed))),
          ];
    return WorkoutTimer._(start, running, checkpoint, closed);
  }
}

/// Frozen when the user starts ending the workout, before review or saving.
class WorkoutTiming {
  const WorkoutTiming({
    required this.start,
    required this.end,
    required this.elapsedSeconds,
    this.strengthSeconds = 0,
    this.intervals = const [],
    this.hasUntimedCardio = false,
  });

  final DateTime start;
  final DateTime end;
  final int elapsedSeconds;
  final int strengthSeconds;
  final List<WorkoutInterval> intervals;
  final bool hasUntimedCardio;

  static WorkoutTiming? fromActivities({
    required WorkoutTiming? timer,
    required List<WorkoutInterval> cardio,
    required int untimedCardioSeconds,
    required bool hasStrength,
  }) {
    final measuredCardio = WorkoutInterval.merge(cardio);
    final strength = hasStrength
        ? _subtractIntervals(timer?.intervals ?? const [], measuredCardio)
        : const <WorkoutInterval>[];
    final strengthSeconds =
        (_duration(strength).inSeconds - untimedCardioSeconds)
            .clamp(0, timer?.elapsedSeconds ?? 0);
    final intervals = WorkoutInterval.merge([
      ...measuredCardio,
      if (strengthSeconds > 0) ...strength,
    ]);
    if (timer == null && intervals.isEmpty) return null;
    return WorkoutTiming(
      start: timer?.start ?? intervals.first.start,
      end: timer?.end ?? intervals.last.end,
      elapsedSeconds: timer?.elapsedSeconds ?? _duration(intervals).inSeconds,
      strengthSeconds: strengthSeconds,
      intervals: intervals,
      hasUntimedCardio: untimedCardioSeconds > 0,
    );
  }

  Map<String, Object?> toJson() => {
        'start': start.toUtc().toIso8601String(),
        'end': end.toUtc().toIso8601String(),
        'elapsedSeconds': elapsedSeconds,
        'strengthSeconds': strengthSeconds,
        'intervals': intervals.map((range) => range.toJson()).toList(),
        'hasUntimedCardio': hasUntimedCardio,
      };

  static WorkoutTiming? fromJson(Object? json) {
    if (json is! Map) return null;
    final start = _time(json['start']);
    final end = _time(json['end']);
    final elapsed = json['elapsedSeconds'];
    final strength = json['strengthSeconds'];
    if (start == null ||
        end == null ||
        !end.isAfter(start) ||
        elapsed is! int ||
        elapsed <= 0 ||
        strength is! int ||
        strength < 0 ||
        strength > elapsed) {
      return null;
    }
    final intervals = json['intervals'];
    return WorkoutTiming(
      start: start,
      end: end,
      elapsedSeconds: elapsed,
      strengthSeconds: strength,
      intervals: intervals is List
          ? _decodeIntervals(intervals)
          : [WorkoutInterval(start, end)],
      hasUntimedCardio: json['hasUntimedCardio'] == true,
    );
  }
}

Duration _duration(List<WorkoutInterval> ranges) => ranges.fold(
    Duration.zero, (elapsed, interval) => elapsed + interval.duration);

List<WorkoutInterval> _subtractIntervals(
    List<WorkoutInterval> ranges, List<WorkoutInterval> removed) {
  final kept = <WorkoutInterval>[];
  for (final range in ranges) {
    var start = range.start;
    for (final cut in removed) {
      if (!cut.end.isAfter(start)) continue;
      if (!cut.start.isBefore(range.end)) break;
      if (cut.start.isAfter(start)) kept.add(WorkoutInterval(start, cut.start));
      start = cut.end;
      if (!start.isBefore(range.end)) break;
    }
    if (start.isBefore(range.end)) kept.add(WorkoutInterval(start, range.end));
  }
  return kept;
}

List<WorkoutInterval> _decodeIntervals(List<dynamic> values) => [
      for (final value in values)
        if (WorkoutInterval.fromJson(value) case final WorkoutInterval range)
          range,
    ];

DateTime? _time(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;
