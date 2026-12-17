import '../../../core/constants/report_constants.dart';
import 'cardio_progress.dart';

class CardioLoadWeek {
  const CardioLoadWeek(this.monday, this.sessions, this.scored, this.load);

  final DateTime monday;
  final int sessions, scored;
  final double? load;
  bool get partial => scored < sessions;
}

class CardioLoadChart {
  const CardioLoadChart._(this.weeks);
  final List<CardioLoadWeek> weeks;

  bool reachedRestLine(double? manual) {
    final line = manual ?? automaticLine;
    final load = weeks.last.load;
    // A partial sum already at the line cannot decrease as missing sets are rated.
    return line != null &&
        line.isFinite &&
        line > 0 &&
        load != null &&
        load >= line;
  }

  static DateTime windowStart(String end) {
    final date = DateTime.parse('${end}T00:00:00Z');
    return date.subtract(Duration(
        days: date.weekday - 1 + 7 * ReportConstants.chronicWindowWeeks));
  }

  // Compare the selected calendar week with the preceding full weeks only.
  double? get automaticLine {
    final previous = weeks.take(ReportConstants.chronicWindowWeeks);
    if (previous.any((w) => w.partial || w.load == null)) return null;
    final sum = previous.fold(0.0, (total, w) => total + w.load!);
    return sum / previous.length * ReportConstants.cardioAcwrSweetSpotMax;
  }

  factory CardioLoadChart.through(String end, List<CardioMeasurement> history) {
    const count = ReportConstants.chronicWindowWeeks + 1;
    final first = windowStart(end);
    final start = first.toIso8601String().substring(0, 10);
    final groups = List.generate(count, (_) => <CardioMeasurement>[]);
    for (final m in history) {
      if (m.date.compareTo(start) < 0 || m.date.compareTo(end) > 0) continue;
      final day = DateTime.parse('${m.date}T00:00:00Z');
      groups[day.difference(first).inDays ~/ 7].add(m);
    }
    return CardioLoadChart._(List.generate(count, (i) {
      final records = groups[i];
      var scored = 0;
      var load = 0.0;
      for (final m in records) {
        final minutes = m.minutes, rpe = m.rpe;
        if (minutes == null ||
            !minutes.isFinite ||
            minutes <= 0 ||
            rpe == null ||
            !rpe.isFinite ||
            rpe < 1 ||
            rpe > 10) {
          continue;
        }
        load += minutes * rpe;
        scored++;
      }
      return CardioLoadWeek(first.add(Duration(days: 7 * i)), records.length,
          scored, scored == 0 ? null : load);
    }));
  }
}
