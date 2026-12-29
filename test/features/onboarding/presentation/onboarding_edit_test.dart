import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/domain/models/user_profile.dart';
import 'package:gains_and_guide/core/domain/repositories/user_profile_repository.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/onboarding/presentation/onboarding_screen.dart';

class _ProfileRepository implements UserProfileRepository {
  final pending = Completer<void>();
  UserProfile? saved;
  @override
  Future<UserProfile?> getProfile() async => saved;
  @override
  Future<bool> isOnboardingCompleted() async => true;
  @override
  Future<void> saveProfile(UserProfile profile) async {
    saved = profile;
    await pending.future;
  }
}

void main() {
  testWidgets('기존 온보딩 설정을 다시 저장해도 출생연도와 가입일을 보존한다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final profile = UserProfile(
        goal: TrainingGoal.hypertrophy,
        level: TrainingLevel.beginner,
        frequency: WeeklyFrequency.moderate,
        equipment: {EquipmentType.machine},
        createdAt: DateTime(2025, 1, 1),
        birthYear: 1990);
    final repo = _ProfileRepository();
    var completed = 0;
    await tester.pumpWidget(ProviderScope(
        overrides: [
          userProfileRepositoryProvider.overrideWithValue(repo),
        ],
        child: MaterialApp(
            home: OnboardingScreen(
                initialProfile: profile, onComplete: () => completed++))));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Gains & Guide'), findsOneWidget);
    for (var page = 0; page < 3; page++) {
      await tester.tap(find.text('다음'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('설정 저장'));
    await tester.pump();
    await tester.tap(find.text('저장 중'));
    repo.pending.complete();
    await tester.pumpAndSettle();
    expect(completed, 1);
    expect(repo.saved!.birthYear, 1990);
    expect(repo.saved!.createdAt, profile.createdAt);
    expect(repo.saved!.goal, TrainingGoal.hypertrophy);
  });
}
