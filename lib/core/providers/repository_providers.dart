import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:health/health.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import '../auth/auth_session.dart';
import '../auth/token_user_identity.dart';
import '../auth/user_identity.dart';
import '../bootstrap/app_startup.dart';
import '../config/app_config.dart';
import '../database/database_helper.dart';
import '../network/api_client.dart';
import '../data/body_profile_repository_impl.dart';
import '../data/cardio_catalog_repository_impl.dart';
import '../data/deload_repository_impl.dart';
import '../data/exercise_catalog_repository_impl.dart';
import '../data/favorite_exercise_repository_impl.dart';
import '../data/progression_repository_impl.dart';
import '../data/user_profile_repository_impl.dart';
import '../data/cardio_history_repository_impl.dart';
import '../data/health_cardio_sync_repository_impl.dart';
import '../data/supabase_cardio_remote_sync.dart';
import '../data/supabase_workout_remote_sync.dart';
import '../data/workout_history_repository_impl.dart';
import '../data/workout_remote_sync.dart';
import '../domain/health/cardio_remote_sync.dart';
import '../domain/health/health_cardio_sync_repository.dart';
import '../domain/repositories/body_profile_repository.dart';
import '../domain/repositories/cardio_catalog_repository.dart';
import '../domain/repositories/deload_repository.dart';
import '../domain/repositories/exercise_catalog_repository.dart';
import '../domain/repositories/favorite_exercise_repository.dart';
import '../domain/repositories/progression_repository.dart';
import '../domain/repositories/user_profile_repository.dart';
import '../domain/models/user_profile.dart';
import '../domain/repositories/cardio_history_repository.dart';
import '../domain/repositories/workout_history_repository.dart';
import '../../features/home/data/workout_log_repository.dart';
import '../../features/weekly_report/data/weekly_report_repository_impl.dart';
import '../../features/weekly_report/domain/repositories/weekly_report_repository.dart';

final appConfigProvider = Provider<AppConfig>(
  (_) => AppConfig.fromEnvironment(),
);

final userIdentityProvider = Provider<UserIdentity>(
  (_) => TokenUserIdentity(AuthSession.instance.subject),
);

final apiClientProvider = Provider<ApiClient>((ref) {
  final client = ApiClient(
    ref.watch(appConfigProvider),
    extraHeaders: () => AuthSession.instance.authorizationHeader ?? {},
  );
  ref.onDispose(client.dispose);
  return client;
});

final _dbProvider = Provider<DatabaseHelper>((_) => DatabaseHelper.instance);

final _supabaseSyncClientProvider = Provider<SupabaseClient?>((ref) {
  if (!ref.watch(appConfigProvider).supabaseConfigured) return null;
  return AppStartup.supabaseSyncClient;
});

final workoutLogRepositoryProvider = Provider<WorkoutLogRepository>((ref) {
  return WorkoutLogRepository(ref.watch(_dbProvider));
});

final workoutHistoryRepositoryProvider =
    Provider<WorkoutHistoryRepository>((ref) {
  return WorkoutHistoryRepositoryImpl(ref.watch(_dbProvider),
      userIdentity: ref.watch(userIdentityProvider),
      remoteSync: ref.watch(workoutRemoteSyncProvider));
});

final workoutRemoteSyncProvider = Provider<WorkoutRemoteSync?>((ref) {
  final client = ref.watch(_supabaseSyncClientProvider);
  if (client == null) return null;
  return SupabaseWorkoutRemoteSync(
    client: client,
    databaseHelper: ref.watch(_dbProvider),
  );
});

final cardioHistoryRepositoryProvider =
    Provider<CardioHistoryRepository>((ref) {
  return CardioHistoryRepositoryImpl(ref.watch(_dbProvider),
      userIdentity: ref.watch(userIdentityProvider));
});

final cardioRemoteSyncProvider = Provider<CardioRemoteSync?>((ref) {
  final client = ref.watch(_supabaseSyncClientProvider);
  if (client == null) return null;
  return SupabaseCardioRemoteSync(
    client: client,
    cardioHistoryRepository: ref.watch(cardioHistoryRepositoryProvider),
  );
});

final healthCardioSyncRepositoryProvider =
    Provider<HealthCardioSyncRepository>((ref) {
  return HealthCardioSyncRepositoryImpl(
    health: Health(),
    cardioHistoryRepository: ref.watch(cardioHistoryRepositoryProvider),
    remoteSync: ref.watch(cardioRemoteSyncProvider),
  );
});

final progressionRepositoryProvider = Provider<ProgressionRepository>((ref) {
  return ProgressionRepositoryImpl(ref.watch(_dbProvider));
});

final bodyProfileRepositoryProvider = Provider<BodyProfileRepository>((ref) {
  return BodyProfileRepositoryImpl(ref.watch(_dbProvider));
});

final exerciseCatalogRepositoryProvider =
    Provider<ExerciseCatalogRepository>((ref) {
  return ExerciseCatalogRepositoryImpl(ref.watch(_dbProvider));
});

final deloadRepositoryProvider = Provider<DeloadRepository>((ref) {
  return DeloadRepositoryImpl(ref.watch(_dbProvider),
      userIdentity: ref.watch(userIdentityProvider));
});

final weeklyReportRepositoryProvider = Provider<WeeklyReportRepository>((ref) {
  return WeeklyReportRepositoryImpl(ref.watch(_dbProvider));
});

final cardioCatalogRepositoryProvider =
    Provider<CardioCatalogRepository>((ref) {
  return CardioCatalogRepositoryImpl(ref.watch(_dbProvider));
});

final favoriteExerciseRepositoryProvider =
    Provider<FavoriteExerciseRepository>((ref) {
  return FavoriteExerciseRepositoryImpl(ref.watch(_dbProvider));
});

final userProfileRepositoryProvider = Provider<UserProfileRepository>((ref) {
  return UserProfileRepositoryImpl(ref.watch(_dbProvider));
});

/// Onboarding is the single owner of the athlete's training preferences.
final onboardingProfileProvider = FutureProvider<UserProfile?>((ref) {
  return ref.watch(userProfileRepositoryProvider).getProfile();
});
