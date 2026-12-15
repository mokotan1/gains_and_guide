import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/presentation/app_card.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/home/presentation/today_screen.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/weekly_report/application/workout_progress_providers.dart';
import 'package:gains_and_guide/features/weekly_report/domain/cardio_progress.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/widgets/cardio_progress_panel.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/widgets/progress_charts.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/widgets/strength_progress_panel.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/workout_progress_screen.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review_generator.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_volume.dart';

import '../../../mocks/fake_deload_service.dart';
import '../../../mocks/fake_workout_service.dart';

SessionVolume _session(String date, double weight) => SessionVolume.fromReview(
        SessionReviewGenerator.generate(date: date, exercises: [
      Exercise.initial(
              id: 'press', name: '체스트 프레스', sets: 1, reps: 10, weight: weight)
          .copyWith(setStatus: [true], setRpe: [8]),
    ]));

void main() {
  testWidgets('strength comparison waits only until a matching session exists',
      (tester) async {
    final first = _session('2026-12-01', 50);
    final second = _session('2026-12-08', 60);
    Future<void> show(SessionVolume selected) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StrengthProgressPanel(
                session: selected, history: [first, second]),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    final panel = find.widgetWithText(ProgressPanel, '직전 같은 구성 회차와 비교');
    Finder inPanel(String text) =>
        find.descendant(of: panel, matching: find.text(text));

    await show(first);
    expect(inPanel('비교 대기'), findsOneWidget);
    expect(inPanel('같은 구성의 기록이 한 번 더 필요해요.'), findsOneWidget);
    await show(second);
    expect(inPanel('비교 대기'), findsNothing);
    expect(inPanel('비교 기준 · 12/1 회차'), findsOneWidget);
    expect(inPanel('직전 같은 루틴 대비 +100 kg·회 (+20%) · 훈련량 증가'), findsOneWidget);
    expect(find.text('프로그램 예상과 비교'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, '12/1'));
    await tester.pumpAndSettle();
    expect(inPanel('비교 대기'), findsOneWidget);
    expect(inPanel('비교 기준 · 12/1 회차'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('today and report show the same volume unit for one session',
      (tester) async {
    const date = '2026-12-08';
    final now = DateTime.parse(date);
    final weighted = _session(date, 60.25);
    final bodyweight = SessionVolume.fromReview(SessionReviewGenerator.generate(
      date: date,
      exercises: [
        Exercise.initial(
                id: 'push-up',
                name: '푸시업',
                sets: 1,
                reps: 10,
                weight: 0,
                isBodyweight: true)
            .copyWith(setStatus: [true], setRpe: [7]),
      ],
    ));
    var latest = weighted;
    final notifier = WorkoutNotifier(
        FakeWorkoutService(), FakeDeloadService(), const TokenUserIdentity('a'),
        now: () => now);
    await notifier.ready;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        workoutProvider.overrideWith((_) => notifier),
        diaryClockProvider.overrideWithValue(() => now),
        dayHealthProvider(date).overrideWith((_) => (
              DiaryEnergyWindow.forDate(now, now: now),
              const DiaryHealthDay(),
            )),
        sessionVolumeHistoryProvider(date).overrideWith((_) => [latest]),
      ],
      child: MaterialApp(
          home: Builder(
              builder: (context) => TodayScreen(
                    onWorkout: () {},
                    onPrograms: () {},
                    onSteps: (_) {},
                    onCalendar: () {},
                    onProfile: () {},
                    onReport: () =>
                        Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => Scaffold(
                          body: SingleChildScrollView(
                        child: StrengthProgressPanel(
                            session: weighted, history: [weighted]),
                      )),
                    )),
                  ))),
    ));
    await tester.pumpAndSettle();
    final todayCard = find.widgetWithText(AppCard, '최근 루틴 총볼륨');
    expect(find.descendant(of: todayCard, matching: find.text('602.5 kg·회')),
        findsOneWidget);
    await tester
        .tap(find.descendant(of: todayCard, matching: find.text('리포트 보기')));
    await tester.pumpAndSettle();
    expect(find.text('602.5 kg·회'), findsOneWidget);
    Navigator.of(tester.element(find.byType(StrengthProgressPanel))).pop();
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(tester.element(todayCard));
    latest = bodyweight;
    container.invalidate(sessionVolumeHistoryProvider(date));
    await tester.pumpAndSettle();
    expect(find.descendant(of: todayCard, matching: find.text('1세트')),
        findsOneWidget);
    expect(
        find.descendant(of: todayCard, matching: find.textContaining('kg·회')),
        findsNothing);
    expect(tester.takeException(), isNull);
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
                WorkoutActivityWeek(DateTime(2026, 12, 7), 1, 15)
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
    expect(find.textContaining('체감 강도 7'), findsOneWidget);
    expect(find.text('비교 대기 · 거리와 코스를 입력하면 비교할 수 있어요.'), findsOneWidget);
    await show(distance: 1.2);
    expect(find.text('비교 대기 · 코스 입력 필요'), findsOneWidget);
    expect(find.text('1.2 km'), findsOneWidget);
    expect(time, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('실제 루틴 추이, 펼친 종목 볼륨, 유산소 조건 부족을 표시한다', (tester) async {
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
          onboardingProfileProvider.overrideWith((_) async => null),
          sessionVolumeHistoryProvider(end).overrideWith(
            (_) async => [_session(end, 60), _session('2026-12-01', 50)],
          ),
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
                [WorkoutActivityWeek(DateTime(2026, 12, 7), 1, 30)],
              )),
        ],
        child: MaterialApp(home: WorkoutProgressScreen(through: date)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('600 kg·회'), findsOneWidget);
    expect(find.textContaining('+100 kg·회 (+20%)'), findsOneWidget);
    expect(find.byType(ReportLineChart), findsOneWidget);
    expect(find.byType(VolumePie), findsNothing);
    await tester.tap(find.text('종목별 볼륨'));
    await tester.pumpAndSettle();
    expect(find.byType(VolumePie), findsOneWidget);
    expect(find.text('600 kg·회 · 100.0%'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, '심폐 지구력'));
    await tester.pumpAndSettle();
    expect(find.text('2.5 km'), findsOneWidget);
    expect(find.text('비교 대기 · 코스 입력 필요'), findsOneWidget);
    expect(find.byType(ReportLineChart), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
