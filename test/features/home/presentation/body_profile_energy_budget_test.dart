import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/domain/models/user_profile.dart';
import 'package:gains_and_guide/core/domain/repositories/body_profile_repository.dart';
import 'package:gains_and_guide/core/domain/repositories/user_profile_repository.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/home/presentation/body_profile_screen.dart';
import 'package:gains_and_guide/features/nutrition/application/energy_budget_providers.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/data/body_composition_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/energy_budget.dart';

class _BodyProfile extends Fake implements BodyProfileRepository {
  @override
  Future<Map<String, dynamic>?> getProfile() async => {'weight': 85};
}

class _UserProfile extends Fake implements UserProfileRepository {
  @override
  Future<UserProfile?> getProfile() async => null;
}

class _Measurements extends Fake implements BodyCompositionRepository {
  double weight = 85;

  @override
  Future<BodyCompositionMeasurement?> latestThrough(
          String userId, String date) async =>
      BodyCompositionMeasurement(
          date: date,
          weightKg: weight,
          kind: BodyCompositionKind.heightWeight,
          heightCm: 170,
          ageYears: 24,
          equationSex: RestingEnergyEquationSex.male);

  @override
  Future<void> saveBodyProfile(String userId, String today,
      {required double weightKg, required double muscleKg}) async {
    weight = weightKg;
  }
}

class _Settings extends Fake implements NutritionRepository {
  EnergyBudgetSettings value = const EnergyBudgetSettings();

  @override
  Future<EnergyBudgetSettings> getEnergyBudgetSettings(String userId) async =>
      value;

  @override
  Future<void> setEnergyBudgetSettings(
      String userId, EnergyBudgetSettings settings) async {
    value = settings;
  }
}

void main() {
  testWidgets('profile settings and weight refresh an open energy budget',
      (tester) async {
    const date = '2026-12-08';
    final settings = _Settings();
    final container = ProviderContainer(overrides: [
      userIdentityProvider.overrideWithValue(const TokenUserIdentity('member')),
      diaryClockProvider.overrideWithValue(() => DateTime(2026, 12, 8, 12)),
      bodyProfileRepositoryProvider.overrideWithValue(_BodyProfile()),
      bodyCompositionRepositoryProvider.overrideWithValue(_Measurements()),
      userProfileRepositoryProvider.overrideWithValue(_UserProfile()),
      nutritionRepositoryProvider.overrideWithValue(settings),
      onboardingProfileProvider.overrideWith((_) async => null),
      foodEntriesProvider.overrideWith((_, __) => const []),
      recordedActivityEnergyProvider.overrideWith((_, __) => (
            workoutKcal: 200.0,
            walkingKcal: null,
            app: const AppWorkoutEnergy(strengthKcal: 200),
            duplicateExcludedKcal: 0.0,
            weightNote: null,
          )),
    ]);
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: const BodyProfileScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    final budget = energyBudgetProvider(date);
    final subscription = container.listen(budget, (_, __) {});
    expect((await container.read(budget.future)).bmrFullDayKcal, 1797.5);

    await tester.enterText(find.widgetWithText(TextField, '몸무게 (kg)'), '80');
    final scrollable = find.byType(Scrollable).first;
    final mode = find.text('고정 목표 + 운동');
    await tester.scrollUntilVisible(mode.hitTestable(), 120,
        scrollable: scrollable);
    await tester.tap(mode);
    await tester.pumpAndSettle();
    expect(find.text('칼로리 적자 (kcal)'), findsNothing);
    final target = find.byKey(const Key('profile-calorie-target'));
    await tester.scrollUntilVisible(target, 120, scrollable: scrollable);
    await tester.enterText(target, '2000');
    final factor = find.text('1.4 보통');
    await tester.scrollUntilVisible(factor, 120, scrollable: scrollable);
    await tester.tap(factor);
    final save = find.text('저장하기');
    await tester.scrollUntilVisible(save, 120, scrollable: scrollable);
    await tester.tap(save);
    await tester.pumpAndSettle();

    final result = await container.read(budget.future);
    expect(result.bmrFullDayKcal, 1747.5);
    expect(result.intakeTargetKcal, 2200);
    expect(settings.value.mode, IntakeTargetMode.fixedPlusExercise);
    expect(settings.value.baselineActivityFactor, 1.4);
    await tester.scrollUntilVisible(find.text('웹과 앱 연결').hitTestable(), 120,
        scrollable: scrollable);
    expect(find.text('상세 운동 기록'), findsOneWidget);
    expect(find.text('시즌 3대 기록'), findsNothing);
    expect(find.text('웹과 앱 연결'), findsOneWidget);
    expect(tester.takeException(), isNull);
    subscription.close();
    await tester.pumpWidget(const SizedBox.shrink());
    container.dispose();
  });
}
