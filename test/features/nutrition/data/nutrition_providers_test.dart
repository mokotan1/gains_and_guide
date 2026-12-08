import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/user_identity.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Identity implements UserIdentity {
  @override
  final String userId;
  _Identity(this.userId);
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('공유 revision이 식단/날짜마커/목표를 함께 새로 조회한다', () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final repo = NutritionRepository(helper);
    final container = ProviderContainer(overrides: [
      nutritionRepositoryProvider.overrideWithValue(repo),
      userIdentityProvider.overrideWithValue(_Identity('a')),
    ]);
    addTearDown(container.dispose);
    final entries = foodEntriesProvider('2026-12-03');
    final dates = foodRecordDatesProvider(('2026-12-01', '2026-12-31'));
    expect(await container.read(entries.future), isEmpty);
    expect(await container.read(dates.future), isEmpty);
    expect(await container.read(dailyCalorieTargetProvider.future), isNull);
    const food = FoodReference(
        id: 'f',
        name: '밥',
        unit: 'g',
        source: '공식표',
        basisQuantity: 100,
        basisCalories: 150);
    await repo.saveEntry(
        'a',
        const FoodEntry(
            id: 'e',
            date: '2026-12-03',
            meal: 'lunch',
            food: food,
            quantity: 100));
    await repo.saveEntry(
        'b',
        const FoodEntry(
            id: 'private',
            date: '2026-12-02',
            meal: 'lunch',
            food: food,
            quantity: 100));
    await repo.setDailyCalorieTarget('a', 1800);
    container.read(nutritionRevisionProvider.notifier).state++;
    expect((await container.read(entries.future)).single.id, 'e');
    expect(await container.read(dates.future), {'2026-12-03'});
    expect(await container.read(dailyCalorieTargetProvider.future), 1800);
    await repo.deleteEntry('a', 'e');
    container.read(nutritionRevisionProvider.notifier).state++;
    expect(await container.read(entries.future), isEmpty);
    expect(await container.read(dates.future), isEmpty);
  });

  test('공유 날짜 기본값은 자정이고 키는 YYYY-MM-DD이다', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final date = container.read(selectedDiaryDateProvider);
    expect(date.hour, 0);
    expect(date.minute, 0);
    expect(nutritionDateKey(DateTime(2026, 2, 3, 18, 20)), '2026-02-03');
  });
}
