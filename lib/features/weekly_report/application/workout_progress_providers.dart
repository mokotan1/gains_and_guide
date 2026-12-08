import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/providers/repository_providers.dart';
import '../../workout_review/application/session_review_providers.dart';
import '../../workout_review/domain/session_volume.dart';
import '../data/cardio_comparison_repository.dart';
import '../domain/cardio_progress.dart';

final cardioComparisonRepositoryProvider = Provider<CardioComparisonRepository>(
  (ref) => CardioComparisonRepository(
      DatabaseHelper.instance, ref.watch(userIdentityProvider).userId),
);

final sessionVolumeHistoryProvider = FutureProvider.autoDispose
    .family<List<SessionVolume>, String>((ref, end) async {
  ref.watch(sessionReviewRevisionProvider);
  final account = ref.watch(userIdentityProvider).userId;
  final archive = ref.watch(sessionReviewRepositoryProvider);
  final raw = ref.watch(_weightRowsProvider(end).future);
  final (reviews, rows) = await (archive.loadThrough(account, end), raw).wait;
  final sessions = {
    for (final review in reviews)
      if (review.recordedStrengthSets > 0)
        review.date: SessionVolume.fromReview(review),
  };
  final rawByDay = <String, List<Map<String, dynamic>>>{};
  for (final row in rows) {
    final day = _rowDate(row);
    if (day == null || sessions.containsKey(day)) continue;
    (rawByDay[day] ??= []).add(row);
  }
  for (final entry in rawByDay.entries) {
    final session = SessionVolume.fromHistory(entry.key, entry.value);
    if (session.recorded > 0) sessions[entry.key] = session;
  }
  return sessions.values.toList()..sort((a, b) => b.date.compareTo(a.date));
});

final _weightRowsProvider = FutureProvider.autoDispose
    .family<List<Map<String, dynamic>>, String>((ref, end) async {
  ref.watch(sessionReviewRevisionProvider);
  final account = ref.watch(userIdentityProvider).userId;
  final day = DateTime.parse(end);
  final rows = await ref
      .watch(workoutHistoryRepositoryProvider)
      .getHistoryForDateRange(
          progressDate(DateTime(day.year, day.month, day.day - 83)), end);
  return rows.where((row) => row['user_id'] == account).toList(growable: false);
});

class WorkoutActivityWeek {
  const WorkoutActivityWeek(this.start, this.days, this.minutes);

  final DateTime start;
  final int days;
  final double? minutes;
}

class CardioReportData {
  const CardioReportData(this.measurements, this.weeks);

  final List<CardioMeasurement> measurements;
  final List<WorkoutActivityWeek> weeks;
}

final cardioReportProvider = FutureProvider.autoDispose
    .family<CardioReportData, String>((ref, end) async {
  ref.watch(sessionReviewRevisionProvider);
  final day = DateTime.parse(end);
  final comparison = ref.watch(cardioComparisonRepositoryProvider);
  final cardio = ref.watch(cardioHistoryRepositoryProvider);
  final weight = ref.watch(_weightRowsProvider(end).future);
  final cardioRows = cardio.getHistoryForDateRange(
      progressDate(DateTime(day.year, day.month, day.day - 83)), end);
  final (rows, records) =
      await (weight, cardioRows.then(comparison.attachDetails)).wait;
  final measurements = records.toList()
    ..sort((a, b) => b.date.compareTo(a.date));
  final monday = DateTime(day.year, day.month, day.day - day.weekday + 1);
  final weights = rows.map(_rowDate).nonNulls.toSet();
  final weeks = [
    for (var earlier = 3; earlier >= 0; earlier--)
      _activityWeek(
          DateTime(monday.year, monday.month, monday.day - earlier * 7),
          weights,
          measurements),
  ];
  return CardioReportData(measurements, weeks);
});

WorkoutActivityWeek _activityWeek(
    DateTime monday, Set<String> strength, List<CardioMeasurement> cardio) {
  final start = progressDate(monday);
  final end = progressDate(DateTime(monday.year, monday.month, monday.day + 6));
  bool inWeek(String date) =>
      date.compareTo(start) >= 0 && date.compareTo(end) <= 0;
  final cardioWeek = cardio.where((item) => inWeek(item.date));
  final days = {
    ...strength.where(inWeek),
    ...cardioWeek.map((item) => item.date),
  };
  final durations = cardioWeek.map((item) => item.minutes).nonNulls;
  return WorkoutActivityWeek(
      monday,
      days.length,
      durations.isEmpty
          ? null
          : durations.fold<double>(0.0, (sum, value) => sum + value));
}

String progressDate(DateTime date) => DateFormat('yyyy-MM-dd').format(date);

String? _rowDate(Map<String, dynamic> row) {
  final date = row['date'];
  return date is String && date.length >= 10 && DateTime.tryParse(date) != null
      ? date.substring(0, 10)
      : null;
}
