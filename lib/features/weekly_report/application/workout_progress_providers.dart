import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/providers/repository_providers.dart';
import '../../workout_review/application/session_review_providers.dart';
import '../../workout_review/domain/session_review.dart';
import '../data/cardio_comparison_repository.dart';
import '../domain/cardio_progress.dart';
import '../domain/cardio_load_chart.dart';
import 'weekly_activity_view.dart';

final cardioRestLineProvider =
    AsyncNotifierProvider<CardioRestLine, double?>(CardioRestLine.new);

class CardioRestLine extends AsyncNotifier<double?> {
  String _key(String owner) => 'cardio_rest_line.v1.$owner';

  @override
  Future<double?> build() async {
    final owner = ref.watch(userIdentityProvider).userId;
    final saved =
        await ref.watch(activityPreferencesProvider).getString(_key(owner));
    final value = double.tryParse(saved ?? '');
    return value != null && value.isFinite && value > 0 ? value : null;
  }

  Future<void> save(double? value) async {
    final owner = ref.read(userIdentityProvider).userId;
    final prefs = ref.read(activityPreferencesProvider);
    if (value == null) {
      await prefs.remove(_key(owner));
    } else {
      await prefs.setString(_key(owner), value.toString());
    }
    if (ref.read(userIdentityProvider).userId == owner) {
      state = AsyncData(value);
    }
  }
}

final cardioComparisonRepositoryProvider = Provider<CardioComparisonRepository>(
  (ref) => CardioComparisonRepository(
      DatabaseHelper.instance, ref.watch(userIdentityProvider).userId),
);

// Home and the live routine share a bounded window of cardio history.
final recentCardioProvider = FutureProvider.autoDispose
    .family<List<CardioMeasurement>, String>((ref, end) async {
  ref.watch(sessionReviewRevisionProvider);
  final owner = ref.watch(userIdentityProvider).userId;
  final start = CardioLoadChart.windowStart(end);
  final days = DateTime.parse('${end}T00:00:00Z').difference(start).inDays + 1;
  final comparison = ref.watch(cardioComparisonRepositoryProvider);
  final (records, reviews) = await (
    ref
        .watch(cardioHistoryRepositoryProvider)
        .getHistoryForDateRange(progressDate(start), end)
        .then(comparison.attachDetails),
    ref
        .watch(sessionReviewRepositoryProvider)
        .loadThrough(owner, end, limit: days),
  ).wait;
  return cardioHistory(records, reviews);
});

final cardioRestProvider =
    FutureProvider.autoDispose.family<bool, String>((ref, end) async {
  final (line, measurements) = await (
    ref.watch(cardioRestLineProvider.future),
    ref.watch(recentCardioProvider(end).future),
  ).wait;
  return CardioLoadChart.through(end, measurements).reachedRestLine(line);
});

final progressReviewsProvider =
    FutureProvider.autoDispose.family<List<SessionReview>, String>((ref, end) {
  ref.watch(sessionReviewRevisionProvider);
  final owner = ref.watch(userIdentityProvider).userId;
  return ref
      .watch(sessionReviewRepositoryProvider)
      .loadThrough(owner, end, limit: null);
});

typedef WeeklyWorkoutDays = ({Set<int> weekdays, int previous});

final weeklyWorkoutDaysProvider = FutureProvider.autoDispose
    .family<WeeklyWorkoutDays, String>((ref, end) async {
  ref.watch(sessionReviewRevisionProvider);
  final account = ref.watch(userIdentityProvider).userId;
  final day = DateTime.parse(end);
  final monday = DateTime(day.year, day.month, day.day - day.weekday + 1);
  final start =
      progressDate(DateTime(monday.year, monday.month, monday.day - 7));
  final (strength, cardio) = await (
    ref
        .watch(workoutHistoryRepositoryProvider)
        .getHistoryForDateRange(start, end),
    ref.watch(recentCardioProvider(end).future),
  ).wait;
  final dates = {
    ...strength
        .where((row) => row['user_id'] == account)
        .map(_rowDate)
        .nonNulls,
    ...cardio.map((item) => item.date),
  };
  final weekdays = <int>{};
  var previous = 0;
  for (final date in dates) {
    if (date.compareTo(start) < 0 || date.compareTo(end) > 0) continue;
    final workoutDay = DateTime.parse(date);
    if (workoutDay.isBefore(monday)) {
      previous++;
    } else {
      weekdays.add(workoutDay.weekday);
    }
  }
  return (weekdays: Set.unmodifiable(weekdays), previous: previous);
});

class WorkoutActivityWeek {
  const WorkoutActivityWeek(this.start, this.minutes);

  final DateTime start;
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
  final cardioRows = cardio.getHistoryForDateRange('1900-01-01', end);
  final (records, reviews) = await (
    cardioRows.then(comparison.attachDetails),
    ref.watch(progressReviewsProvider(end).future),
  ).wait;
  final measurements = cardioHistory(records, reviews);
  final monday = DateTime(day.year, day.month, day.day - day.weekday + 1);
  final weeks = [
    for (var earlier = 3; earlier >= 0; earlier--)
      _activityWeek(
          DateTime(monday.year, monday.month, monday.day - earlier * 7),
          measurements),
  ];
  return CardioReportData(measurements, weeks);
});

WorkoutActivityWeek _activityWeek(
    DateTime monday, List<CardioMeasurement> cardio) {
  final start = progressDate(monday);
  final end = progressDate(DateTime(monday.year, monday.month, monday.day + 6));
  bool inWeek(String date) =>
      date.compareTo(start) >= 0 && date.compareTo(end) <= 0;
  final cardioWeek = cardio.where((item) => inWeek(item.date));
  final durations = cardioWeek.map((item) => item.minutes).nonNulls;
  return WorkoutActivityWeek(
      monday,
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
