import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/data/exercise_name_ko.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/providers/repository_providers.dart';
import '../data/calendar_alias_repository.dart';
import '../data/device_calendar_repository.dart';
import '../domain/calendar_catalog_matcher.dart';

final deviceCalendarRepositoryProvider = Provider<DeviceCalendarRepository>(
  (_) => DeviceCalendarRepository(),
);

final calendarAliasRepositoryProvider = Provider<CalendarAliasRepository>(
  (_) => CalendarAliasRepository(DatabaseHelper.instance),
);

final calendarCatalogMatcherProvider =
    FutureProvider.autoDispose<CalendarCatalogMatcher>((ref) async {
  final owner = ref.watch(userIdentityProvider).userId;
  final strengthRepo = ref.watch(exerciseCatalogRepositoryProvider);
  final cardioRepo = ref.watch(cardioCatalogRepositoryProvider);
  final aliasRepo = ref.watch(calendarAliasRepositoryProvider);
  final strength = await strengthRepo.getAll();
  final cardio = await cardioRepo.getAll();
  final aliases = await aliasRepo.getAliases(owner);
  return CalendarCatalogMatcher([
    for (final row in strength)
      if (row['id'] is int && row['name'] is String)
        CalendarCatalogExercise(
          catalogId: row['id'] as int,
          isCardio: false,
          name: row['name'] as String,
          displayName: ExerciseNameKo.get(row['name'] as String),
          equipment: row['equipment'] as String? ?? '',
          category: row['category'] as String? ?? '',
        ),
    for (final row in cardio)
      if (row.id != null)
        CalendarCatalogExercise(
          catalogId: row.id!,
          isCardio: true,
          name: row.name,
          displayName: ExerciseNameKo.get(row.name),
          equipment: row.equipment,
          category: 'cardio',
        ),
  ], preferredAliases: aliases);
});
