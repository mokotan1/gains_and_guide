// Explicit opt-in: calls the deployed food API, stores only test-user memory data.
import 'dart:io';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:gains_and_guide/features/nutrition/data/mfds_food_catalog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/nutrition/data/food_search_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/food_entry.dart';
import 'package:gains_and_guide/features/nutrition/presentation/food_entry_form_screen.dart';
import 'nutrition_widgets_test.dart' as fixtures;

class _LiveFoods extends fixtures.SearchFoods {
  _LiveFoods(this.found);
  final List<FoodReference> found;
  @override
  Future<List<FoodReference>> search(String query) async {
    expect(query, '김밥');
    return found;
  }
}

void main() {
  testWidgets('live Supabase response → selection → amount → calorie record',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previousOverrides);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final live = await tester.runAsync(() async {
      sqfliteFfiInit();
      sqflite.databaseFactory = databaseFactoryFfi;
      final dir = await Directory.systemTemp.createTemp('live-food-');
      final catalog = container.read(mfdsFoodCatalogProvider);
      try {
        await databaseFactoryFfi.setDatabasesPath(dir.path);
        final repository = container.read(foodSearchRepositoryProvider);
        final page = await repository.searchPage('김밥');
        expect(page.source, FoodSearchSource.catalog);
        // The compact seed has far fewer matches. Prove this went to Supabase.
        expect(page.total, greaterThan(2000));
        return page.items;
      } finally {
        await catalog.close();
        await dir.delete(recursive: true);
      }
    });
    expect(live, isNotEmpty);
    final search = _LiveFoods(live!);
    final memory = fixtures.MemoryNutrition();
    await tester.pumpWidget(fixtures.app(
      Scaffold(
          body: Builder(
              builder: (context) => TextButton(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) => const FoodEntryFormScreen(
                                date: '2026-12-07', meal: 'lunch'))),
                    child: const Text('식단 추가'),
                  ))),
      memory,
      search: search,
    ));
    await tester.tap(find.text('식단 추가'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '김밥');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('food-search-submit')));
    await tester.pumpAndSettle();
    expect(search.found, isNotEmpty);
    final first = search.found.first;
    expect(first.id, startsWith('mfds:'));
    expect(find.byType(ExpansionTile), findsWidgets);
    await fixtures.selectFirstFoodResult(tester);
    final amount = first.basisQuantity * 2.5;
    await tester.enterText(
        find.byKey(const ValueKey('food-quantity')), '$amount');
    await tester.pumpAndSettle();
    expect(find.textContaining('먹은 열량 ${first.caloriesFor(amount)} kcal'),
        findsOneWidget);
    await tester
        .ensureVisible(find.byKey(const ValueKey('food-save-and-finish')));
    await tester.tap(find.byKey(const ValueKey('food-save-and-finish')));
    await tester.pumpAndSettle();
    expect(memory.saved.single.food.id, first.id);
    expect(memory.saved.single.quantity, amount);
    expect(memory.saved.single.calories, first.caloriesFor(amount));
    expect(memory.saved.single.food.sourceDate, first.sourceDate);
    expect(find.text('식단 추가'), findsOneWidget);
  }, skip: !const bool.fromEnvironment('LIVE_FOOD_API'));
}
