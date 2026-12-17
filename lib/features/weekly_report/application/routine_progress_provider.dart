import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/providers/repository_providers.dart';
import '../data/routine_progress_repository.dart';
import 'workout_progress_providers.dart';

final cycleRepositoryProvider = Provider((ref) => CycleRepository(
    DatabaseHelper.instance, ref.watch(userIdentityProvider).userId));

final routineProgressProvider =
    FutureProvider.autoDispose.family<ProgressBook, String>((ref, end) async {
  final owner = ref.watch(userIdentityProvider).userId;
  final repo = ref.watch(cycleRepositoryProvider);
  final history = ref.watch(workoutHistoryRepositoryProvider);
  final (reviews, rows, links, plans) = await (
    ref.watch(progressReviewsProvider(end).future),
    history.getHistoryForDateRange('1900-01-01', end),
    repo.load(),
    repo.imported(end),
  ).wait;
  return ProgressBook.build(
      trainingHistory(reviews: reviews, rows: rows, owner: owner, plans: plans),
      links);
});
