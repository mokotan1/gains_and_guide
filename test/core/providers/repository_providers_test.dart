import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/config/app_config.dart';
import 'package:gains_and_guide/core/data/health_cardio_sync_repository_impl.dart';
import 'package:gains_and_guide/core/data/workout_history_repository_impl.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';

void main() {
  test('local repositories remain available when Supabase did not initialize',
      () {
    const config = AppConfig(
      apiBaseUrl: 'https://api.example.test',
      defaultTimeout: Duration(seconds: 5),
      supabaseUrl: 'https://supabase.example.test',
      supabaseAnonKey: 'test-key',
    );
    final container = ProviderContainer(
      overrides: [appConfigProvider.overrideWithValue(config)],
    );
    addTearDown(container.dispose);

    expect(container.read(workoutRemoteSyncProvider), isNull);
    expect(container.read(cardioRemoteSyncProvider), isNull);
    expect(container.read(workoutHistoryRepositoryProvider),
        isA<WorkoutHistoryRepositoryImpl>());
    expect(container.read(healthCardioSyncRepositoryProvider),
        isA<HealthCardioSyncRepositoryImpl>());
  });
}
