import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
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
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/domain/energy_budget.dart';
import 'package:gains_and_guide/features/onboarding/presentation/onboarding_screen.dart';
import 'package:gains_and_guide/features/records/data/records_api.dart';
import 'package:gains_and_guide/features/records/data/records_oauth.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, SupabaseClient;

final _accountProvider = StateProvider<String>((ref) => 'A');

class _BodyProfiles extends Fake implements BodyProfileRepository {
  @override
  Future<Map<String, dynamic>?> getProfile() async =>
      {'weight': 70, 'muscle_mass': 30};
}

class _Measurements extends Fake implements BodyCompositionRepository {
  Completer<void>? pendingSave;
  final saved = <(String, String, double, double)>[];

  @override
  Future<BodyCompositionMeasurement?> latestThrough(
          String userId, String date) async =>
      null;

  @override
  Future<void> saveBodyProfile(String userId, String today,
      {required double weightKg, required double muscleKg}) async {
    saved.add((userId, today, weightKg, muscleKg));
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

class _BudgetSettings extends Fake implements NutritionRepository {
  Completer<EnergyBudgetSettings>? delayedA;
  final values = <String, EnergyBudgetSettings>{
    'A': const EnergyBudgetSettings(fixedTargetKcal: 1800),
    'B': const EnergyBudgetSettings(
      mode: IntakeTargetMode.fixedPlusExercise,
      fixedTargetKcal: 2200,
      baselineActivityFactor: 1.4,
    ),
  };
  final reads = <String>[];
  final writes = <String>[];

  @override
  Future<EnergyBudgetSettings> getEnergyBudgetSettings(String userId) async {
    reads.add(userId);
    if (userId == 'A' && delayedA != null) return delayedA!.future;
    return values[userId]!;
  }

  @override
  Future<void> setEnergyBudgetSettings(
      String userId, EnergyBudgetSettings settings) async {
    writes.add(userId);
    values[userId] = settings;
  }
}

Widget _app(_UserProfiles user, _BudgetSettings settings,
        {_Measurements? measurements}) =>
    ProviderScope(
      overrides: [
        userIdentityProvider.overrideWith(
            (ref) => TokenUserIdentity(ref.watch(_accountProvider))),
        bodyProfileRepositoryProvider.overrideWithValue(_BodyProfiles()),
        bodyCompositionRepositoryProvider
            .overrideWithValue(measurements ?? _Measurements()),
        diaryClockProvider.overrideWithValue(() => DateTime(2026, 12, 8)),
        userProfileRepositoryProvider.overrideWithValue(user),
        nutritionRepositoryProvider.overrideWithValue(settings),
        onboardingProfileProvider.overrideWith((ref) async => null),
        availableLogins.overrideWith((ref) async => const []),
        recordsClientProvider.overrideWith((ref) {
          final client = SupabaseClient('https://example.invalid', 'local-test',
              authOptions: const AuthClientOptions(autoRefreshToken: false));
          ref.onDispose(client.dispose);
          return client;
        }),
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

  testWidgets('계산기를 연 채 계정을 바꾸면 이전 사용자의 측정값과 저장 버튼을 숨긴다', (tester) async {
    await large(tester);
    await tester.pumpWidget(_app(_UserProfiles(), _BudgetSettings()));
    await tester.pumpAndSettle();
    final scope = container(tester);
    await tester.enterText(find.widgetWithText(TextField, '몸무게 (kg)'), '76.5');
    await tester.tap(find.text('기초대사량 계산기'));
    await tester.pumpAndSettle();
    final weight = find.widgetWithText(TextField, '체중 (kg)');
    expect(tester.widget<TextField>(weight).controller!.text, '76.5');
    expect(find.text('체성분 저장'), findsOneWidget);
    expect(find.text('측정일 · 2026-12-08'), findsOneWidget);
    scope.read(_accountProvider.notifier).state = 'B';
    await tester.pumpAndSettle();
    expect(find.text('체성분 저장'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(targetText(tester), '2200');
  });

  testWidgets('웹 연결에서 돌아오면 가져온 섭취 목표만 갱신한다', (tester) async {
    await large(tester);
    FlutterSecureStorage.setMockInitialValues({});
    final targets = _BudgetSettings();
    await tester.pumpWidget(_app(_UserProfiles(), targets));
    await tester.pumpAndSettle();
    final scope = container(tester);
    final weight = find.widgetWithText(TextField, '몸무게 (kg)');
    await tester.enterText(weight, '74.5');
    await tester.scrollUntilVisible(find.text('웹과 앱 연결').hitTestable(), 180,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('웹과 앱 연결'));
    await tester.pumpAndSettle();
    expect(find.text('로그인'), findsOneWidget);
    targets.values['A'] = const EnergyBudgetSettings(
        mode: IntakeTargetMode.fixed, fixedTargetKcal: 2130);
    scope.read(nutritionRevisionProvider.notifier).state++;
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(weight.hitTestable(), -180,
        scrollable: find.byType(Scrollable).first);
    expect(targetText(tester), '2130');
    expect(tester.widget<TextField>(weight).controller!.text, '74.5');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('주간 운동 미리보기 중 계정이 바뀌면 설정 화면을 닫는다', (tester) async {
    await large(tester);
    await tester.pumpWidget(_app(_UserProfiles(), _BudgetSettings()));
    await tester.pumpAndSettle();
    final scope = container(tester);
    await tester.tap(find.text('유산소 시간 표시 방식'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('주별 비교표'));
    await tester.pumpAndSettle();
    expect(find.text('주별 유산소 시간'), findsOneWidget);
    scope.read(_accountProvider.notifier).state = 'B';
    await tester.pumpAndSettle();
    expect(find.text('주별 유산소 시간'), findsNothing);
    expect(find.text('운동 설정 확인'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('계정 A의 늦은 목표 조회는 전환한 B의 목표를 덮어쓰지 않는다', (tester) async {
    await large(tester);
    final targets = _BudgetSettings()
      ..delayedA = Completer<EnergyBudgetSettings>();
    await tester.pumpWidget(_app(_UserProfiles(), targets));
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
    targets.delayedA!.complete(targets.values['A']!);
    await tester.pumpAndSettle();

    expect(targets.reads, contains('B'));
    expect(targetText(tester), '2200');
    expect(find.text('칼로리 적자 (kcal)'), findsNothing);
    expect(tester.widget<TextField>(targetField).enabled, true);
    expect(tester.takeException(), isNull);
  });

  testWidgets('A의 신체 정보 저장을 기다리는 중 B로 전환하면 A의 목표를 B에 저장하지 않는다', (tester) async {
    await large(tester);
    final measurements = _Measurements()..pendingSave = Completer<void>();
    final targets = _BudgetSettings();
    final settingsB = targets.values['B'];
    await tester
        .pumpWidget(_app(_UserProfiles(), targets, measurements: measurements));
    await tester.pumpAndSettle();
    await tester.enterText(targetField, '1900');
    await tester.ensureVisible(find.text('저장하기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('저장하기'));
    await tester.pump();
    expect(measurements.saved, [('A', '2026-12-08', 70.0, 30.0)]);
    expect(tester.widget<TextField>(targetField).enabled, false);

    container(tester).read(_accountProvider.notifier).state = 'B';
    await tester.pump();
    await tester.pump();
    measurements.pendingSave!.complete();
    await tester.pumpAndSettle();

    expect(targets.writes, isEmpty);
    expect(targets.values['B'], same(settingsB));
    expect(measurements.saved, hasLength(1));
    expect(targetText(tester), '2200');
    expect(tester.takeException(), isNull);
  });

  testWidgets('저장된 사용자 프로필이 없으면 기존 온보딩 화면에서 운동 설정을 시작한다', (tester) async {
    await large(tester);
    await tester.pumpWidget(_app(_UserProfiles(), _BudgetSettings()));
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
    await tester.pumpWidget(_app(user, _BudgetSettings()));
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
