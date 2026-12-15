import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/energy_budget.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('v28 settings keep their fixed target during v29 upgrade', () async {
    final directory = await Directory.systemTemp.createTemp('budget_v29_');
    addTearDown(() => directory.delete(recursive: true));
    final path = '${directory.path}/settings.db';
    final old = await openDatabase(path, version: 28, onCreate: (db, _) async {
      await db.execute('''
        CREATE TABLE nutrition_settings (
          user_id TEXT PRIMARY KEY,
          daily_calorie_target INTEGER
        )
      ''');
      await db.insert('nutrition_settings', {
        'user_id': 'member',
        'daily_calorie_target': 2000,
      });
    });
    await old.close();

    final helper = await DatabaseHelper.openForTesting(path);
    final db = await helper.database;
    addTearDown(db.close);
    final repo = NutritionRepository(helper);
    final settings = await repo.getEnergyBudgetSettings('member');
    expect(await db.getVersion(), 31);
    expect(settings.fixedTargetKcal, 2000);
    expect(settings.mode, IntakeTargetMode.expenditureMinusDeficit);
    expect(settings.deficitKcal, 300);
    expect(settings.baselineActivityFactor, 1.3);
    expect(await repo.getDailyCalorieTarget('member'), 2000);
  });

  test('new settings round-trip per user and legacy writes keep the mode',
      () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    addTearDown((await helper.database).close);
    final repo = NutritionRepository(helper);
    await repo.setEnergyBudgetSettings(
        'a',
        const EnergyBudgetSettings(
          mode: IntakeTargetMode.fixedPlusExercise,
          fixedTargetKcal: 2100,
          deficitKcal: 450,
          baselineActivityFactor: 1.4,
        ));
    expect(await repo.getDailyCalorieTarget('a'), 2100);
    await repo.setDailyCalorieTarget('a', 2200);
    final settings = await repo.getEnergyBudgetSettings('a');
    expect(settings.fixedTargetKcal, 2200);
    expect(settings.mode, IntakeTargetMode.fixedPlusExercise);
    expect(settings.deficitKcal, 450);
    expect(settings.baselineActivityFactor, 1.4);
    expect((await repo.getEnergyBudgetSettings('b')).fixedTargetKcal, isNull);
    await repo.setEnergyBudgetSettings('a', const EnergyBudgetSettings());
    expect(await repo.getDailyCalorieTarget('a'), isNull);
  });

  test('out-of-range settings leave the saved target intact', () async {
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    addTearDown((await helper.database).close);
    final repo = NutritionRepository(helper);
    await repo.setDailyCalorieTarget('a', 2000);

    for (final settings in [
      const EnergyBudgetSettings(fixedTargetKcal: 2200, deficitKcal: -1),
      const EnergyBudgetSettings(fixedTargetKcal: 2200, deficitKcal: 1001),
      const EnergyBudgetSettings(
          fixedTargetKcal: 2200, baselineActivityFactor: 1.7),
    ]) {
      await expectLater(
          repo.setEnergyBudgetSettings('a', settings), throwsArgumentError);
    }
    expect((await repo.getEnergyBudgetSettings('a')).fixedTargetKcal, 2000);
  });
}
