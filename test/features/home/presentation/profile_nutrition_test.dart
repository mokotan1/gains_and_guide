import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/domain/models/user_profile.dart';
import 'package:gains_and_guide/core/domain/repositories/body_profile_repository.dart';
import 'package:gains_and_guide/core/domain/repositories/user_profile_repository.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/home/presentation/body_profile_screen.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/data/body_composition_repository.dart';
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/energy_budget.dart';

class _Body implements BodyProfileRepository {
  @override
  Future<Map<String, dynamic>?> getProfile() async =>
      {'weight': 70, 'muscle_mass': 30};
  @override
  Future<void> saveProfile(Map<String, dynamic> profile) async {}
}

class _User implements UserProfileRepository {
  @override
  Future<UserProfile?> getProfile() async => null;
  @override
  Future<bool> isOnboardingCompleted() async => true;
  @override
  Future<void> saveProfile(UserProfile profile) async {}
}

class _Nutrition implements NutritionRepository {
  final pending = Completer<void>();
  EnergyBudgetSettings? saved;
  @override
  Future<EnergyBudgetSettings> getEnergyBudgetSettings(String userId) async =>
      const EnergyBudgetSettings(
        mode: IntakeTargetMode.fixedPlusExercise,
        fixedTargetKcal: 1800,
        deficitKcal: 425,
        baselineActivityFactor: 1.4,
      );
  @override
  Future<void> setEnergyBudgetSettings(
      String userId, EnergyBudgetSettings settings) async {
    saved = settings;
    await pending.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Measurements extends Fake implements BodyCompositionRepository {
  final writes = <(String, String, double, double)>[];

  @override
  Future<void> saveBodyProfile(String userId, String today,
      {required double weightKg, required double muscleKg}) async {
    writes.add((userId, today, weightKg, muscleKg));
  }
}

void main() {
  testWidgets('프로필의 목표 칼로리를 저장하는 동안 입력을 잠가 화면과 저장값을 맞춘다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _Nutrition();
    final measurements = _Measurements();
    await tester.pumpWidget(ProviderScope(
        overrides: [
          userIdentityProvider
              .overrideWithValue(const TokenUserIdentity('profile')),
          bodyProfileRepositoryProvider.overrideWithValue(_Body()),
          bodyCompositionRepositoryProvider.overrideWithValue(measurements),
          diaryClockProvider.overrideWithValue(() => DateTime(2026, 12, 8)),
          userProfileRepositoryProvider.overrideWithValue(_User()),
          onboardingProfileProvider.overrideWith((ref) async => null),
          nutritionRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
            theme: AppTheme.lightTheme, home: const BodyProfileScreen())));
    await tester.pumpAndSettle();
    final field = find.byKey(const Key('profile-calorie-target'));
    await tester.scrollUntilVisible(field, 300,
        scrollable: find.byType(Scrollable).first);
    await tester.enterText(field, '1900');
    await tester.ensureVisible(find.text('저장하기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장하기'));
    await tester.pump();
    expect(tester.widget<TextField>(field).enabled, false);
    expect(repo.saved?.fixedTargetKcal, 1900);
    expect(repo.saved?.mode, IntakeTargetMode.fixedPlusExercise);
    expect(repo.saved?.deficitKcal, 425);
    expect(repo.saved?.baselineActivityFactor, 1.4);
    expect(measurements.writes, [('profile', '2026-12-08', 70.0, 30.0)]);
    repo.pending.complete();
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).enabled, true);
    expect(tester.widget<TextField>(field).controller!.text, '1900');
  });

  for (final scale in [1.3, 1.6]) {
    testWidgets('프로필 320px 큰 글자 $scale 에서 목표 입력과 저장 유지', (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Nutrition();
      await tester.pumpWidget(ProviderScope(
          overrides: [
            userIdentityProvider
                .overrideWithValue(const TokenUserIdentity('profile')),
            bodyProfileRepositoryProvider.overrideWithValue(_Body()),
            bodyCompositionRepositoryProvider
                .overrideWithValue(_Measurements()),
            userProfileRepositoryProvider.overrideWithValue(_User()),
            onboardingProfileProvider.overrideWith((ref) async => null),
            nutritionRepositoryProvider.overrideWithValue(repo),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: const BodyProfileScreen(),
          )));
      await tester.pumpAndSettle();
      final field = find.byKey(const Key('profile-calorie-target'));
      await tester.scrollUntilVisible(field, 250,
          scrollable: find.byType(Scrollable).first, maxScrolls: 30);
      await tester.enterText(field, '2100');
      await tester.scrollUntilVisible(find.text('저장하기'), 200,
          scrollable: find.byType(Scrollable).first, maxScrolls: 15);
      await tester.tap(find.text('저장하기'));
      await tester.pump();
      expect(repo.saved?.fixedTargetKcal, 2100);
      repo.pending.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(find.text('상세 현황 공유'), 250,
          scrollable: find.byType(Scrollable).first, maxScrolls: 30);
      expect(find.text('상세 현황 공유'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
