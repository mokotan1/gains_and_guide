import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/nutrition/application/nutrition_providers.dart';
import '../../features/workout_review/application/session_review_providers.dart';
import '../data/workout_remote_sync.dart';
import '../providers/repository_providers.dart';

/// 시작 시 근력 기록을 전송하고 포그라운드 복귀 시 유산소와 함께 재시도한다.
class HealthForegroundSync extends ConsumerStatefulWidget {
  const HealthForegroundSync({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<HealthForegroundSync> createState() =>
      _HealthForegroundSyncState();
}

class _HealthForegroundSyncState extends ConsumerState<HealthForegroundSync>
    with WidgetsBindingObserver {
  static const Duration _debounce = Duration(seconds: 90);
  DateTime? _lastSyncAttempt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    requestWorkoutSync(ref.read(workoutRemoteSyncProvider),
        ref.read(userIdentityProvider).userId);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_maybeSync());
    }
  }

  Future<void> _maybeSync() async {
    final now = DateTime.now();
    if (_lastSyncAttempt != null &&
        now.difference(_lastSyncAttempt!) < _debounce) {
      return;
    }
    _lastSyncAttempt = now;

    final uid = ref.read(userIdentityProvider).userId;
    requestWorkoutSync(ref.read(workoutRemoteSyncProvider), uid);
    final sync = ref.read(healthCardioSyncRepositoryProvider);
    final result = await sync.syncCardioFromHealth(userId: uid);
    if (mounted &&
        result.success &&
        ref.read(userIdentityProvider).userId == uid) {
      ref.read(nutritionRevisionProvider.notifier).state++;
      ref.read(sessionReviewRevisionProvider.notifier).state++;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
