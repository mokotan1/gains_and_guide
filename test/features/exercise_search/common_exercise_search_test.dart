import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/data/exercise_name_ko.dart';
import 'package:gains_and_guide/core/domain/models/cardio_catalog.dart';
import 'package:gains_and_guide/core/domain/repositories/cardio_catalog_repository.dart';
import 'package:gains_and_guide/core/domain/repositories/exercise_catalog_repository.dart';
import 'package:gains_and_guide/core/domain/repositories/favorite_exercise_repository.dart';
import 'package:gains_and_guide/features/exercise_search/application/exercise_search_service.dart';
import 'package:gains_and_guide/features/routine/domain/exercise_catalog.dart';

class _Strength extends Fake implements ExerciseCatalogRepository {
  @override
  Future<List<ExerciseCatalog>> searchWithFilters(
          {String keyword = '',
          List<String> muscleKeys = const [],
          String? equipment}) async =>
      [
        for (final name in [
          'Standing Military Press',
          'Split Squat with Dumbbells',
          'Side Lateral Raise',
          'Barbell Bench Press - Medium Grip'
        ])
          ExerciseCatalog(
              name: name,
              category: 'strength',
              equipment: '',
              primaryMuscles: '',
              instructions: ''),
      ];
}

class _Cardio extends Fake implements CardioCatalogRepository {
  @override
  Future<List<CardioCatalog>> getAll() async => const [
        CardioCatalog(name: 'Rowing, Stationary'),
        CardioCatalog(name: 'Air Resistance Bike'),
        CardioCatalog(name: 'Walking'),
      ];
}

class _Favorites extends Fake implements FavoriteExerciseRepository {}

void main() {
  final service = ExerciseSearchService(
      catalogRepo: _Strength(),
      cardioRepo: _Cardio(),
      favoriteRepo: _Favorites());

  test('common abbreviations locate existing catalog entries', () async {
    for (final entry in {
      'OHP': 'Standing Military Press',
      '불스스': 'Split Squat with Dumbbells',
      '불가리안 스플릿 스쿼트': 'Split Squat with Dumbbells',
      '사레레': 'Side Lateral Raise',
      '벤치프레스': 'Barbell Bench Press - Medium Grip',
    }.entries) {
      expect(
          (await service.searchStrength(query: entry.key)).map((e) => e.name),
          contains(entry.value),
          reason: entry.key);
    }
  });

  test('common cardio names remain in the cardio catalog', () async {
    for (final entry in {
      '로잉머신': 'Rowing, Stationary',
      '에어바이크': 'Air Resistance Bike',
      '산책': 'Walking'
    }.entries) {
      expect((await service.searchCardio(query: entry.key)).map((e) => e.name),
          contains(entry.value),
          reason: entry.key);
    }
  });

  test('new Korean names can be used to retrieve the same progression', () {
    expect(ExerciseNameKo.get('Bird Dog'), '버드독');
    expect(ExerciseNameKo.reverse('버드독'), 'Bird Dog');
    expect(
        ExerciseNameKo.progressionLookupAliases('버드독'), contains('Bird Dog'));
    expect(ExerciseNameKo.canonicalProgressionName('Bird Dog'), '버드독');
  });
}
