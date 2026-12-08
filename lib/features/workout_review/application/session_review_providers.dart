import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/repository_providers.dart';
import '../data/session_review_repository.dart';
import '../domain/session_review.dart';

final sessionReviewRepositoryProvider = Provider<SessionReviewRepository>(
  (_) => const SessionReviewRepository(),
);

final sessionReviewRevisionProvider = StateProvider<int>((_) => 0);

final latestSessionReviewProvider = FutureProvider<SessionReview?>((ref) {
  ref.watch(sessionReviewRevisionProvider);
  final userId = ref.watch(userIdentityProvider).userId;
  return ref.watch(sessionReviewRepositoryProvider).loadLatest(userId);
});

final sessionReviewForDateProvider =
    FutureProvider.autoDispose.family<SessionReview?, String>((ref, date) {
  ref.watch(sessionReviewRevisionProvider);
  final userId = ref.watch(userIdentityProvider).userId;
  return ref.watch(sessionReviewRepositoryProvider).loadForDate(userId, date);
});
