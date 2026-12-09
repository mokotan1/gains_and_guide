import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/weekly_report/application/workout_progress_providers.dart';
import 'package:gains_and_guide/features/weekly_report/domain/cardio_progress.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/widgets/progress_charts.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/workout_progress_screen.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review_generator.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_volume.dart';

SessionVolume _session(String date, double weight) => SessionVolume.fromReview(
        SessionReviewGenerator.generate(date: date, exercises: [
      Exercise.initial(
              id: 'press', name: '체스트 프레스', sets: 1, reps: 10, weight: weight)
          .copyWith(setStatus: [true], setRpe: [8]),
    ]));

void main() {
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
    expect(find.text('비교 대기 · 코스 또는 기구 정보 필요'), findsOneWidget);
    expect(find.byType(ReportLineChart), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
