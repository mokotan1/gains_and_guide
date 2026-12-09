import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/config/app_config.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/domain/models/user_profile.dart';
import 'package:gains_and_guide/core/network/api_client.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/activity_export/application/activity_export_service.dart';
import 'package:gains_and_guide/features/activity_export/domain/workout_export.dart';
import 'package:gains_and_guide/features/activity_export/presentation/workout_export_screen.dart';
import 'package:gains_and_guide/features/weekly_report/application/weekly_report_service.dart';
import 'package:gains_and_guide/features/weekly_report/domain/models/recommended_routine.dart';
import 'package:gains_and_guide/features/weekly_report/domain/models/report_section.dart';
import 'package:gains_and_guide/features/weekly_report/domain/models/weekly_metrics.dart';
import 'package:gains_and_guide/features/weekly_report/domain/models/weekly_report.dart';
import 'package:gains_and_guide/features/weekly_report/domain/weekly_report_generator.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/weekly_report_screen.dart';
import '../application/weekly_report_service_test.dart';

class ReportFixtureService extends WeeklyReportService {
  WeeklyReport report;
  int loads = 0;
  final requestedWeeks = <DateTime?>[];
  Future<WeeklyReport> Function(DateTime?)? onLoad;
  ReportFixtureService(this.report)
      : super(FakeWorkoutHistoryRepository(), FakeCardioHistoryRepository(),
            FakeExerciseCatalogRepository(), FakeWeeklyReportRepository());
  @override
  Future<WeeklyReport> getOrGenerateReport({DateTime? weekStart}) async {
    loads++;
    requestedWeeks.add(weekStart);
    if (onLoad != null) return onLoad!(weekStart);
    return report;
  }
}

final _weeklyAccountProvider =
    StateProvider((_) => const TokenUserIdentity('account-a'));

class _ExportCaptureService extends ActivityExportService {
  _ExportCaptureService()
      : super(DatabaseHelper.instance,
            userIdentity: const TokenUserIdentity('account-a'));
  final options = <({DateTime start, DateTime end})>[];
  @override
  Future<WorkoutExport> loadWorkout(DateTime start, DateTime end,
      {bool includeDeviceHistory = false}) async {
    options.add((start: start, end: end));
    return WorkoutExport(
        start: workoutExportDate(start), end: workoutExportDate(end), rows: []);
  }
}

WeeklyReport sampleReport(
    {bool empty = false, bool legacy = false, DateTime? weekStart}) {
  final start = weekStart ?? DateTime(2026, 12, 1);
  final metrics = WeeklyMetrics(
    weekStart: start,
    weekEnd: DateTime(start.year, start.month, start.day + 6),
    totalSessions: empty ? 0 : 2,
    totalVolume: empty ? 0 : 2400,
    avgRpe: empty ? 0 : 8,
    acwr: empty ? 0 : 1.2,
    volumeByMuscle: const {},
    estimated1RMs: empty
        ? const {}
        : {
            '스쿼트': const Estimated1RM(
                exerciseName: '스쿼트', current1RM: 80, previous1RM: 75),
          },
    failureRate: 0,
    prevWeekVolume: empty ? null : 2000,
  );
  final report = WeeklyReportGenerator.generate(metrics);
  if (!legacy) return report;
  return WeeklyReport(
    weekStart: report.weekStart,
    weekEnd: report.weekEnd,
    headline: const ReportHeadline(
        text: '구형 다음 주 지시문', severity: InsightSeverity.positive),
    performances: const [],
    warnings: const [],
    actionItems: const [
      ActionItem(instruction: '다음 회차 자동 증량', rationale: '캐시')
    ],
    metrics: metrics,
    aiComment: '저장된 구형 AI 평가',
    recommendedRoutine: RecommendedRoutine(
        title: '구형 루틴 교체',
        rationale: '캐시',
        exercises: const [
          RoutineExercise(name: '교체 운동', sets: 5, reps: 5, weight: 100)
        ],
        generatedAt: DateTime(2026, 12, 1)),
    generatedAt: report.generatedAt,
  );
}

void main() {
  final profile = UserProfile(
      goal: TrainingGoal.fatLoss,
      level: TrainingLevel.beginner,
      frequency: WeeklyFrequency.moderate,
      equipment: const {EquipmentType.bodyweight},
      createdAt: DateTime(2026));

  testWidgets('명시한 지난주를 조회하고 새로고침과 공유도 화면에 표시한 주를 사용한다', (tester) async {
    final priorMonday = DateTime(2026, 11, 23);
    final service = ReportFixtureService(sampleReport(weekStart: priorMonday));
    final export = _ExportCaptureService();
    await tester.pumpWidget(ProviderScope(overrides: [
      userIdentityProvider
          .overrideWithValue(const TokenUserIdentity('account-a')),
      weeklyReportServiceProvider.overrideWithValue(service),
      activityExportServiceProvider.overrideWithValue(export),
      onboardingProfileProvider.overrideWith((_) async => profile),
    ], child: MaterialApp(home: WeeklyReportScreen(weekStart: priorMonday))));
    await tester.pumpAndSettle();
    expect(service.requestedWeeks, [priorMonday]);
    expect(find.text('11월 23일 ~ 11월 29일'), findsOneWidget);
    await tester.tap(find.byTooltip('기록 새로고침'));
    await tester.pumpAndSettle();
    expect(service.requestedWeeks, [priorMonday, priorMonday]);
    await tester.tap(find.byTooltip('이 주의 기록 CSV 내보내기'));
    await tester.pumpAndSettle();
    final screen =
        tester.widget<WorkoutExportScreen>(find.byType(WorkoutExportScreen));
    expect(screen.start, service.report.weekStart);
    expect(screen.end, service.report.weekEnd);
    expect(export.options.single.start, priorMonday);
    expect(export.options.single.end, DateTime(2026, 11, 29));
  });

  testWidgets('계정 전환은 주간 기록을 다시 조회하고 이전 계정의 늦은 결과를 무시한다', (tester) async {
    final first = Completer<WeeklyReport>();
    final second = Completer<WeeklyReport>();
    final week = DateTime(2026, 11, 23);
    var calls = 0;
    final service = ReportFixtureService(sampleReport())
      ..onLoad = (_) => ++calls == 1 ? first.future : second.future;
    final container = ProviderContainer(overrides: [
      userIdentityProvider
          .overrideWith((ref) => ref.watch(_weeklyAccountProvider)),
      weeklyReportServiceProvider.overrideWithValue(service),
      onboardingProfileProvider.overrideWith((_) async => profile),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: MaterialApp(home: WeeklyReportScreen(weekStart: week))));
    await tester.pump();
    container.read(_weeklyAccountProvider.notifier).state =
        const TokenUserIdentity('account-b');
    await tester.pump();
    expect(service.requestedWeeks, [week, week]);
    expect(
        tester
            .widget<IconButton>(
                find.widgetWithIcon(IconButton, Icons.file_download_outlined))
            .onPressed,
        isNull);
    second.complete(sampleReport(empty: true, weekStart: week));
    await tester.pumpAndSettle();
    first.complete(sampleReport(weekStart: DateTime(2026, 12, 1)));
    await tester.pumpAndSettle();
    expect(find.text('11월 23일 ~ 11월 29일'), findsOneWidget);
    expect(find.text('12월 1일 ~ 12월 7일'), findsNothing);
    await tester.scrollUntilVisible(find.text('아직 평가할 기록이 없어요'), 200);
    expect(find.text('아직 평가할 기록이 없어요'), findsOneWidget);
  });

  testWidgets('열린 화면의 기준 주가 바뀌면 이전 주의 늦은 결과를 버린다', (tester) async {
    final first = Completer<WeeklyReport>();
    final second = Completer<WeeklyReport>();
    final firstWeek = DateTime(2026, 11, 16);
    final secondWeek = DateTime(2026, 11, 23);
    final selectedWeek = ValueNotifier(firstWeek);
    addTearDown(selectedWeek.dispose);
    final service = ReportFixtureService(sampleReport())
      ..onLoad = (week) => week == firstWeek ? first.future : second.future;
    await tester.pumpWidget(ProviderScope(
        overrides: [
          weeklyReportServiceProvider.overrideWithValue(service),
          onboardingProfileProvider.overrideWith((_) async => profile),
        ],
        child: MaterialApp(
            home: ValueListenableBuilder<DateTime>(
                valueListenable: selectedWeek,
                builder: (_, week, __) =>
                    WeeklyReportScreen(weekStart: week)))));
    await tester.pump();
    selectedWeek.value = secondWeek;
    await tester.pump();
    second.complete(sampleReport(weekStart: secondWeek));
    await tester.pumpAndSettle();
    first.complete(sampleReport(weekStart: firstWeek));
    await tester.pumpAndSettle();
    expect(service.requestedWeeks, [firstWeek, secondWeek]);
    expect(find.text('11월 23일 ~ 11월 29일'), findsOneWidget);
    expect(find.text('11월 16일 ~ 11월 22일'), findsNothing);
  });

  testWidgets('구형 AI와 다음 회차 추천을 숨기고 카드 새로고침도 HTTP 0회', (tester) async {
    var requests = 0;
    final client = MockClient((_) async {
      requests++;
      return http.Response('{}', 200);
    });
    addTearDown(client.close);
    final service = ReportFixtureService(sampleReport(legacy: true));
    await tester.pumpWidget(ProviderScope(
        overrides: [
          weeklyReportServiceProvider.overrideWithValue(service),
          onboardingProfileProvider.overrideWith((ref) async => profile),
          apiClientProvider.overrideWithValue(ApiClient(
              const AppConfig(
                  apiBaseUrl: 'http://localhost:0',
                  defaultTimeout: Duration(seconds: 1),
                  supabaseUrl: '',
                  supabaseAnonKey: ''),
              httpClient: client)),
        ],
        child: MaterialApp(
            theme: AppTheme.lightTheme, home: const WeeklyReportScreen())));
    await tester.pumpAndSettle();
    expect(find.text('체지방 감소'), findsOneWidget);
    expect(find.textContaining('체지방 감소 여부는 판정하지 않습니다'), findsOneWidget);
    expect(find.text('구형 다음 주 지시문'), findsNothing);
    expect(find.text('저장된 구형 AI 평가'), findsNothing);
    expect(find.text('구형 루틴 교체'), findsNothing);
    expect(find.text('다음 회차 자동 증량'), findsNothing);
    await tester.tap(find.byTooltip('기록 새로고침'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('판정 기록 없음'), 250);
    expect(find.text('판정 기록 없음'), findsOneWidget);
    expect(find.text('RPE 10 세트 비율'), findsNothing);
    await tester.scrollUntilVisible(find.text('지난주와 비교'), 250);
    expect(find.text('지난주와 비교'), findsOneWidget);
    expect(service.loads, 2);
    expect(requests, 0);
    expect(find.textContaining('추천 받기'), findsNothing);
  });

  testWidgets('320px 큰 글자에서 기록 없음과 자료 부족을 과장 없이 표시한다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
        overrides: [
          weeklyReportServiceProvider.overrideWithValue(
              ReportFixtureService(sampleReport(empty: true))),
          onboardingProfileProvider.overrideWith(
              (ref) async => profile.copyWith(goal: TrainingGoal.strength)),
          apiClientProvider
              .overrideWith((ref) => throw StateError('주간 평가는 API 의존성이 없어야 함')),
        ],
        child: MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.6)),
                child: child!),
            home: const WeeklyReportScreen())));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('아직 평가할 기록이 없어요'), 180);
    expect(find.text('아직 평가할 기록이 없어요'), findsOneWidget);
    expect(find.textContaining('목표에 실패했다고 판단하지 않습니다'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(find.textContaining('추천'), findsNothing);
  });
}
