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
import 'package:gains_and_guide/features/onboarding/presentation/onboarding_screen.dart';

final _accountProvider = StateProvider<String>((ref) => 'A');

class _BodyProfiles implements BodyProfileRepository {
  Completer<void>? pendingSave;
  final saved = <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>?> getProfile() async =>
      {'weight': 70, 'muscle_mass': 30};

  @override
  Future<void> saveProfile(Map<String, dynamic> profile) async {
    saved.add(Map<String, dynamic>.of(profile));
    if (pendingSave != null) await pendingSave!.future;
  }
}

class _UserProfiles implements UserProfileRepository {
  bool failGet = false;

  @override
  Future<UserProfile?> getProfile() async {
    if (failGet) throw StateError('profile read unavailable');
    return null;
  }

  @override
  Future<bool> isOnboardingCompleted() async => true;

  @override
  Future<void> saveProfile(UserProfile profile) async {}
}

class _CalorieTargets implements NutritionRepository {
  Completer<int?>? delayedA;
  final values = <String, int?>{'A': 1800, 'B': 2200};
  final reads = <String>[];
  final writes = <({String owner, int? target})>[];

  @override
  Future<int?> getDailyCalorieTarget(String userId) async {
    reads.add(userId);
    if (userId == 'A' && delayedA != null) return delayedA!.future;
    return values[userId];
  }

  @override
  Future<void> setDailyCalorieTarget(String userId, int? target) async {
    writes.add((owner: userId, target: target));
    values[userId] = target;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app(_BodyProfiles body, _UserProfiles user, _CalorieTargets targets) =>
    ProviderScope(
      overrides: [
        userIdentityProvider.overrideWith(
            (ref) => TokenUserIdentity(ref.watch(_accountProvider))),
        bodyProfileRepositoryProvider.overrideWithValue(body),
        userProfileRepositoryProvider.overrideWithValue(user),
        nutritionRepositoryProvider.overrideWithValue(targets),
        onboardingProfileProvider.overrideWith((ref) async => null),
      ],
      child: MaterialApp(
          theme: AppTheme.lightTheme, home: const BodyProfileScreen()),
    );

void main() {
  final targetField = find.byKey(const Key('profile-calorie-target'));

  Future<void> large(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(BodyProfileScreen)));

  String targetText(WidgetTester tester) =>
      tester.widget<TextField>(targetField).controller!.text;

  testWidgets('계정 A의 늦은 목표 조회는 전환한 B의 목표를 덮어쓰지 않는다', (tester) async {
    await large(tester);
    final targets = _CalorieTargets()..delayedA = Completer<int?>();
    await tester.pumpWidget(_app(_BodyProfiles(), _UserProfiles(), targets));
    await tester.pump();
    expect(targets.reads, contains('A'));
    expect(
        Theme.of(tester.element(find.byType(BodyProfileScreen)))
            .textTheme
            .bodyMedium!
            .fontSize,
        19);

    container(tester).read(_accountProvider.notifier).state = 'B';
    await tester.pump();
    await tester.pump();
    targets.delayedA!.complete(1800);
    await tester.pumpAndSettle();

    expect(targets.reads, contains('B'));
    expect(targetText(tester), '2200');
    expect(tester.widget<TextField>(targetField).enabled, true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('A의 신체 정보 저장을 기다리는 중 B로 전환하면 A의 목표를 B에 저장하지 않는다', (tester) async {
    await large(tester);
    final body = _BodyProfiles()..pendingSave = Completer<void>();
    final targets = _CalorieTargets();
    await tester.pumpWidget(_app(body, _UserProfiles(), targets));
    await tester.pumpAndSettle();
    await tester.enterText(targetField, '1900');
    await tester.ensureVisible(find.text('저장하기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장하기'));
    await tester.pump();
    expect(body.saved, hasLength(1));
    expect(tester.widget<TextField>(targetField).enabled, false);

    container(tester).read(_accountProvider.notifier).state = 'B';
    await tester.pump();
    await tester.pump();
    body.pendingSave!.complete();
    await tester.pumpAndSettle();

    expect(targets.writes.where((write) => write.owner == 'B'), isEmpty);
    expect(targets.values['B'], 2200);
    expect(targetText(tester), '2200');
    expect(tester.takeException(), isNull);
  });

  testWidgets('저장된 사용자 프로필이 없으면 기존 온보딩 화면에서 운동 설정을 시작한다', (tester) async {
    await large(tester);
    await tester
        .pumpWidget(_app(_BodyProfiles(), _UserProfiles(), _CalorieTargets()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('운동 설정 확인'));
    await tester.pumpAndSettle();

    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(
        tester
            .widget<OnboardingScreen>(find.byType(OnboardingScreen))
            .initialProfile,
        isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('운동 설정 조회 실패는 다시 시도할 수 있는 안내를 보여 주고 예외를 누출하지 않는다',
      (tester) async {
    await large(tester);
    final user = _UserProfiles();
    await tester.pumpWidget(_app(_BodyProfiles(), user, _CalorieTargets()));
    await tester.pumpAndSettle();
    user.failGet = true;
    await tester.tap(find.text('운동 설정 확인'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byType(OnboardingScreen), findsNothing);
    expect(
        find.descendant(
            of: find.byType(SnackBar), matching: find.textContaining('다시')),
        findsOneWidget);

    user.failGet = false;
    await tester.tap(find.text('운동 설정 확인'));
    await tester.pumpAndSettle();
    expect(find.byType(OnboardingScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
