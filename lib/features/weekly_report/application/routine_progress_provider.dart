import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/providers/repository_providers.dart';
import '../../workout_review/application/session_review_providers.dart';
import '../data/routine_progress_repository.dart';
import 'workout_progress_providers.dart';

final cycleRepositoryProvider = Provider((ref) => CycleRepository(
    DatabaseHelper.instance, ref.watch(userIdentityProvider).userId));

final routineProgressProvider =
    FutureProvider.autoDispose.family<ProgressBook, String>((ref, end) async {
  ref.watch(sessionReviewRevisionProvider);
  final owner = ref.watch(userIdentityProvider).userId;
  final repo = ref.watch(cycleRepositoryProvider);
  final review = ref.watch(sessionReviewRepositoryProvider);
  final history = ref.watch(workoutHistoryRepositoryProvider);
  final cardio = ref.watch(cardioReportProvider(end).future);
  final (reviews, rows, links, plans, report) = await (
    review.loadThrough(owner, end, limit: null),
    history.getHistoryForDateRange('1900-01-01', end),
    repo.load(),
    repo.imported(end),
    cardio
  ).wait;
  return ProgressBook.build(
      trainingHistory(
          reviews: reviews,
          rows: rows,
          cardio: report.measurements,
          owner: owner,
          plans: plans),
      links);
});
