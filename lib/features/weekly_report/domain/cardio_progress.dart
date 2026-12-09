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
  });

  final String key, date, activity;
  final double? minutes, distance, rpe, heartRate;
  final double? reportedDistance, reportedRpe;
  final String? course;

  String? get missingCondition {
    if (minutes == null || distance == null) return '실제 시간과 거리 필요';
    if (rpe == null) return '체감 강도 필요';
    if (course?.trim().isNotEmpty != true) return '코스 또는 기구 정보 필요';
    return null;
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
