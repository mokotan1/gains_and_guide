import 'dart:async';

import 'package:flutter/foundation.dart';

/// Push only the current owner's unsynced strength sets and deletions.
abstract class WorkoutRemoteSync {
  Future<void> syncPending({required String userId});
}

/// Never make a local commit or health import depend on network success.
void requestWorkoutSync(WorkoutRemoteSync? sync, String userId) {
  if (sync == null || userId.trim().isEmpty) return;
  unawaited(Future.sync(() => sync.syncPending(userId: userId)).catchError(
    (Object error) =>
        debugPrint('Workout sync deferred (${error.runtimeType})'),
  ));
}
