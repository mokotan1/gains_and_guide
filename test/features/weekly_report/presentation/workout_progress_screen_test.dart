import 'package:gains_and_guide/features/weekly_report/application/routine_progress_provider.dart';
import 'package:gains_and_guide/features/weekly_report/data/routine_progress_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/weekly_report/application/workout_progress_providers.dart';
import 'package:gains_and_guide/features/weekly_report/domain/cardio_progress.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/widgets/cardio_progress_panel.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/widgets/progress_charts.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/workout_progress_screen.dart';

void main() {
  testWidgets('최근 30회보다 오래된 운동 평가의 유산소 기록도 선택할 수 있다', (tester) async {
    const date = '2026-12-08';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: CardioProgressPanel(
            data: CardioReportData([
              for (int i = 0; i < 30; i++)
                CardioMeasurement(
                    key: '$i', date: date, activity: '걷기', minutes: 15),
              const CardioMeasurement(
                  key: 'old',
                  date: '2025-07-01',
                  activity: '자전거',
                  minutes: 25,
                  reviewOnly: true),
            ], []),
            end: date,
            onEdit: (_) async {},
          ),
        ),
      ),
    ));
    await tester.tap(find.text('$date · 걷기'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('자전거'), 400,
        scrollable: find.descendant(
            of: find.byType(ListView), matching: find.byType(Scrollable)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('자전거'));
    await tester.pumpAndSettle();
    expect(find.text('2025-07-01 · 자전거'), findsOneWidget);
    expect(find.textContaining('25 분'), findsOneWidget);
    expect(find.text('비교 조건 수정'), findsNothing);
  });

  testWidgets('keeps time visible once and updates only the missing conditions',
      (tester) async {
    const date = '2026-12-08';
    Future<void> show({double? distance}) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: CardioProgressPanel(
              data: CardioReportData([
                CardioMeasurement(
                    key: 'walking',
                    date: date,
                    activity: '걷기',
                    minutes: 15,
                    rpe: 7,
                    distance: distance),
              ], [
                WorkoutActivityWeek(DateTime(2026, 12, 7), 15)
              ]),
              end: date,
              onEdit: (_) async {},
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    final comparison = find.widgetWithText(ProgressPanel, '심폐 지구력');
    final time =
        find.descendant(of: comparison, matching: find.textContaining('15 분'));
    await show();
    expect(time, findsOneWidget);
    expect(find.text('7 / 10'), findsOneWidget);
    expect(find.byTooltip('거리와 코스를 입력하면 비교할 수 있어요.'), findsOneWidget);
    expect(find.byIcon(Icons.timer_outlined), findsOneWidget);
    expect(find.byIcon(Icons.favorite_rounded), findsOneWidget);
    expect(find.byIcon(Icons.route_rounded), findsOneWidget);
    await show(distance: 1.2);
    expect(find.byTooltip('코스 입력 필요'), findsOneWidget);
    expect(find.text('1.2 km'), findsOneWidget);
    expect(time, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('과거 날짜에도 공통 메뉴에서 유산소의 누락된 조건을 볼 수 있다', (tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const end = '2026-12-08';
    final date = DateTime.parse(end);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          userIdentityProvider.overrideWithValue(const TokenUserIdentity('a')),
          routineProgressProvider
              .overrideWith((_, __) async => const ProgressBook([], [], [])),
          onboardingProfileProvider.overrideWith((_) async => null),
          cardioReportProvider(end).overrideWith((_) async => CardioReportData(
                const [
                  CardioMeasurement(
                    key: 'walking',
                    date: end,
                    activity: '걷기',
                    minutes: 30,
                    distance: 2.5,
                    rpe: 5,
                  ),
                ],
                [WorkoutActivityWeek(DateTime(2026, 12, 7), 30)],
              )),
        ],
        child: MaterialApp(home: WorkoutProgressScreen(through: date)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ChoiceChip, '루틴 성장'), findsOneWidget);
    expect(find.text('루틴 총볼륨'), findsNothing);
    expect(find.byTooltip('주간 운동 평가'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, '소모 열량'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, '심폐 지구력'));
    await tester.pumpAndSettle();
    expect(find.text('2.5 km'), findsOneWidget);
    expect(find.byTooltip('코스 입력 필요'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
