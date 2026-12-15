import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/bootstrap/health_foreground_sync.dart';
import 'package:gains_and_guide/core/domain/health/health_cardio_sync_repository.dart';
import 'package:gains_and_guide/core/domain/health/health_cardio_sync_result.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';

class _HealthSync implements HealthCardioSyncRepository {
  final result = Completer<HealthCardioSyncResult>();
  String? syncedUserId;

  @override
  Future<HealthCardioSyncResult> syncCardioFromHealth({
    required String userId,
    int lookbackDays = 7,
    bool requestPermissions = false,
  }) {
    expect(requestPermissions, isFalse);
    syncedUserId = userId;
    return result.future;
  }
}

void main() {
  final results = {
    'succeeds with no cardio sessions': HealthCardioSyncResult.ok(0),
    'fails': HealthCardioSyncResult.failure('Permission denied'),
    'is skipped': HealthCardioSyncResult.skipped('Unsupported'),
  };

  for (final entry in results.entries) {
    testWidgets('refreshes only after a successful Health sync (${entry.key})',
        (tester) async {
      final sync = _HealthSync();
      final container = ProviderContainer(overrides: [
        userIdentityProvider.overrideWithValue(const TokenUserIdentity('user')),
        healthCardioSyncRepositoryProvider.overrideWithValue(sync),
      ]);
      addTearDown(container.dispose);
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const HealthForegroundSync(child: SizedBox.shrink()),
      ));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(sync.syncedUserId, 'user');
      expect(container.read(nutritionRevisionProvider), 0);

      sync.result.complete(entry.value);
      await tester.pump();
      expect(container.read(nutritionRevisionProvider),
          entry.value.success ? 1 : 0);
    });
  }
}
