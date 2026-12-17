import 'package:gains_and_guide/features/weekly_report/application/routine_progress_provider.dart';
import 'package:gains_and_guide/features/weekly_report/data/routine_progress_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/weekly_report/application/weekly_activity_view.dart';
import 'package:gains_and_guide/features/weekly_report/application/workout_progress_providers.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/weekly_activity_settings.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/widgets/weekly_activity_card.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/workout_progress_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Preferences extends Fake implements SharedPreferencesAsync {
  final data = <String, String>{};
  final fail = ValueNotifier(false);
  @override
  Future<String?> getString(String key) async => data[key];
  @override
  Future<void> remove(String key) async {
    data.remove(key);
  }

  @override
  Future<void> setString(String key, String value) async {
    if (fail.value) throw StateError('offline');
    data[key] = value;
  }
}

void main() {
  test('휴식 기준선은 계정별로 저장하고 값을 지우면 자동 기준으로 돌아간다', () async {
    final prefs = _Preferences();
    ProviderContainer open(String account) {
      final scope = ProviderContainer(overrides: [
        userIdentityProvider.overrideWithValue(TokenUserIdentity(account)),
        activityPreferencesProvider.overrideWithValue(prefs),
      ]);
      addTearDown(scope.dispose);
      return scope;
    }

    final first = open('A');
    expect(await first.read(cardioRestLineProvider.future), isNull);
    await first.read(cardioRestLineProvider.notifier).save(525);
    expect(await open('B').read(cardioRestLineProvider.future), isNull);
    expect(await open('A').read(cardioRestLineProvider.future), 525);
    await first.read(cardioRestLineProvider.notifier).save(null);
    expect(await open('A').read(cardioRestLineProvider.future), isNull);
  });

  test('restores a saved layout per account and defaults on an unknown value',
      () async {
    final prefs = _Preferences();
    ProviderContainer open(String account) {
      final scope = ProviderContainer(overrides: [
        userIdentityProvider.overrideWithValue(TokenUserIdentity(account)),
        activityPreferencesProvider.overrideWithValue(prefs),
      ]);
      addTearDown(scope.dispose);
      return scope;
    }

    final first = open('A');
    expect(await first.read(weeklyActivityViewProvider.future),
        WeeklyActivityView.summary);
    await first
        .read(weeklyActivityViewProvider.notifier)
        .save(WeeklyActivityView.trend);
    expect(await open('B').read(weeklyActivityViewProvider.future),
        WeeklyActivityView.summary);
    expect(await open('A').read(weeklyActivityViewProvider.future),
        WeeklyActivityView.trend);
    prefs.data[prefs.data.keys.single] = 'unknown';
    expect(await open('A').read(weeklyActivityViewProvider.future),
        WeeklyActivityView.summary);
  });

  testWidgets('preview, cancel, retry and apply to a historical report',
      (tester) async {
    const date = '2025-12-10';
    final prefs = _Preferences();
    await tester.binding.setSurfaceSize(const Size(390, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
        overrides: [
          userIdentityProvider.overrideWithValue(const TokenUserIdentity('A')),
          activityPreferencesProvider.overrideWithValue(prefs),
          routineProgressProvider
              .overrideWith((_, __) async => const ProgressBook([], [], [])),
          onboardingProfileProvider.overrideWith((_) async => null),
          cardioReportProvider(date)
              .overrideWith((_) async => CardioReportData([], [
                    WorkoutActivityWeek(DateTime(2025, 11, 17), null),
                    WorkoutActivityWeek(DateTime(2025, 11, 24), null),
                    WorkoutActivityWeek(DateTime(2025, 12, 1), 135.4),
                    WorkoutActivityWeek(DateTime(2025, 12, 8), 75.6),
                  ])),
        ],
        child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: WorkoutProgressScreen(through: DateTime.parse(date)))));
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.widgetWithText(ChoiceChip, '심폐 지구력'));
    expect(find.text('선택한 주 유산소 시간'), findsOneWidget);
    expect(find.text('1시간 16분'), findsOneWidget);
    final settings = find.byTooltip('유산소 시간 표시 방식');
    await tap(settings);
    expect(find.text('1시간 53분'), findsOneWidget);
    await tap(find.text('4주 추이'));
    expect(find.text('운동 일수'), findsNothing);
    expect(find.text('2시간 5분'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(prefs.data, isEmpty);
    expect(find.text('선택한 주 유산소 시간'), findsOneWidget);
    await tap(settings);
    await tap(find.text('주별 비교표'));
    prefs.fail.value = true;
    await tap(find.text('적용하기'));
    expect(find.textContaining('저장하지 못했어요'), findsOneWidget);
    expect(prefs.data, isEmpty);
    prefs.fail.value = false;
    await tap(find.text('적용하기'));
    expect(find.text('주별 유산소 시간'), findsOneWidget);
    expect(find.text('운동 일수'), findsNothing);
    expect(find.text('1시간 16분'), findsOneWidget);
    expect(find.text('1시간 53분'), findsNothing);
    expect(find.text('11/17 – 11/23'), findsNothing);
    await tap(find.text('기록 없는 2주'));
    expect(find.text('11/17 – 11/23'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('narrow screen with large type supports all three previews',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
        overrides: [
          userIdentityProvider.overrideWithValue(const TokenUserIdentity('A')),
          activityPreferencesProvider.overrideWithValue(_Preferences()),
        ],
        child: MaterialApp(
            theme: AppTheme.darkTheme,
            builder: (context, child) => MediaQuery.withClampedTextScaling(
                minScaleFactor: 1.6, maxScaleFactor: 1.6, child: child!),
            home: const WeeklyActivitySettings())));
    await tester.pumpAndSettle();
    for (final mode in WeeklyActivityView.values) {
      await tester.tap(find.text(mode.label));
      await tester.pumpAndSettle();
      expect(find.textContaining('운동 일수'), findsNothing);
      expect(
          tester
              .widget<WeeklyActivityCard>(find.byType(WeeklyActivityCard))
              .view,
          mode);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('missing cardio time stays missing in all three views',
      (tester) async {
    for (final mode in WeeklyActivityView.values) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(
              body: WeeklyActivityCard(
        view: mode,
        weeks: [WorkoutActivityWeek(DateTime(2026, 12, 14), null)],
        end: DateTime(2026, 12, 16),
      ))));
      await tester.pumpAndSettle();
      expect(find.text('기록된 유산소 시간이 없어요.'), findsOneWidget);
      expect(find.text('0분'), findsNothing);
      expect(find.textContaining('운동 일수'), findsNothing);
    }
  });
}
