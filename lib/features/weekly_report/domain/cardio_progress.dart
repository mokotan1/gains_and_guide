import '../../running/domain/run_record.dart';
import '../../workout_review/domain/session_review.dart';

// A review totals all sets of an exercise. Prefer the individual history rows
// and only fill gaps from older reviews without matching raw records.
List<CardioMeasurement> cardioHistory(
    List<CardioMeasurement> records, List<SessionReview> reviews) {
  final recorded = {for (final m in records) (m.date, m.activity.trim())};
  final result = [...records];
  for (final review in reviews) {
    for (final (index, e) in review.exercises.indexed) {
      if (!e.isCardio ||
          e.recordedSets == 0 ||
          e.cardioMinutes <= 0 ||
          recorded.contains((review.date, e.name.trim()))) {
        continue;
      }
      result.add(CardioMeasurement(
        key: 'review:${review.date}:$index',
        date: review.date,
        activity: e.name,
        minutes: e.cardioMinutes,
        rpe: e.recordedSets == 1 ? e.averageRpe : null,
        reviewOnly: true,
      ));
    }
  }
  return result..sort((a, b) => b.date.compareTo(a.date));
}

enum CardioProgressMetric { distance, duration }

class CardioProgress {
  const CardioProgress(this.metric, this.records);

  final CardioProgressMetric metric;
  final List<CardioMeasurement> records;

  double value(CardioMeasurement measurement) =>
      metric == CardioProgressMetric.distance
          ? measurement.distance!
          : measurement.minutes!;
}

class CardioMeasurement {
  const CardioMeasurement({
    required this.key,
    required this.date,
    required this.activity,
    this.minutes,
    this.distance,
    this.rpe,
    this.course,
    this.heartRate,
    this.reportedDistance,
    this.reportedRpe,
    this.run,
    this.localId,
    this.calories,
    this.reviewOnly = false,
  });

  final String key, date, activity;
  final bool reviewOnly;
  final double? minutes, distance, rpe, heartRate;
  final double? reportedDistance, reportedRpe, calories;
  final RunRecord? run;
  final int? localId;
  final String? course;

  // Device sync, calendar imports and older workouts can have valid totals
  // without a segment log. A treadmill walk is still walking.
  bool get walking =>
      RegExp(r'걷기|워킹|산책|walk', caseSensitive: false).hasMatch(activity);

  RunKind? get runningKind {
    if (walking) return null;
    final kind = run?.kind ?? RunKind.forName(activity);
    return kind.running ? kind : null;
  }

  double? get averageSpeed =>
      minutes != null && minutes! > 0 && distance != null && distance! > 0
          ? distance! * 60 / minutes!
          : null;

  String? get missingCondition {
    final missing = [
      if (minutes == null) '실제 시간',
      if (distance == null) '거리',
      if (rpe == null) '체감 강도',
      if (course?.trim().isNotEmpty != true) '코스',
    ];
    if (missing.isEmpty) return null;
    if (missing.length == 1) return '${missing.single} 입력 필요';
    final fields = missing.length == 2
        ? '${missing.first}${minutes == null ? '과' : '와'} ${missing.last}'
        : missing.join('·');
    return '$fields를 입력하면 비교할 수 있어요.';
  }

  CardioProgress compare(Iterable<CardioMeasurement> history) {
    if (missingCondition != null) {
      return const CardioProgress(CardioProgressMetric.distance, []);
    }
    final comparable = history
        .where((other) =>
            other.date.compareTo(date) < 0 &&
            other.missingCondition == null &&
            _normalize(other.activity) == _normalize(activity) &&
            _normalize(other.course!) == _normalize(course!) &&
            (other.rpe! - rpe!).abs() <= 1)
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final sameTime = comparable.where(
        (other) => (other.minutes! * 60).round() == (minutes! * 60).round());
    if (sameTime.isNotEmpty) {
      return _series(CardioProgressMetric.distance, sameTime);
    }
    final sameDistance = comparable.where((other) =>
        (other.distance! * 100).round() == (distance! * 100).round());
    if (sameDistance.isNotEmpty) {
      return _series(CardioProgressMetric.duration, sameDistance);
    }
    return CardioProgress(CardioProgressMetric.distance, [this]);
  }

  CardioProgress _series(
      CardioProgressMetric metric, Iterable<CardioMeasurement> candidates) {
    final records = [this];
    var low = rpe!;
    var high = rpe!;
    for (final candidate in candidates) {
      final effort = candidate.rpe!;
      if (effort < high - 1 || effort > low + 1) continue;
      if (records.last.date == candidate.date) continue;
      if (effort < low) low = effort;
      if (effort > high) high = effort;
      records.add(candidate);
      if (records.length == 6) break;
    }
    return CardioProgress(metric, records.reversed.toList(growable: false));
  }

  static String _normalize(String text) =>
      text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
}
