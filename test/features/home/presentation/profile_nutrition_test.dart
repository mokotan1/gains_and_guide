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
import 'package:gains_and_guide/features/nutrition/data/nutrition_repository.dart';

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
  int? saved;
  @override
  Future<int?> getDailyCalorieTarget(String userId) async => 1800;
  @override
  Future<void> setDailyCalorieTarget(String userId, int? target) async {
    saved = target;
    await pending.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets('프로필의 목표 칼로리를 저장하는 동안 입력을 잠가 화면과 저장값을 맞춘다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final repo = _Nutrition();
    await tester.pumpWidget(ProviderScope(
        overrides: [
          userIdentityProvider
              .overrideWithValue(const TokenUserIdentity('profile')),
          bodyProfileRepositoryProvider.overrideWithValue(_Body()),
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
    expect(repo.saved, 1900);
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
      expect(repo.saved, 2100);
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
