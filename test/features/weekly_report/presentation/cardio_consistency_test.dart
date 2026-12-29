import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/weekly_report/application/routine_progress_provider.dart';
import 'package:gains_and_guide/features/weekly_report/data/cardio_comparison_repository.dart';
import 'package:gains_and_guide/features/weekly_report/data/routine_progress_repository.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/workout_progress_screen.dart';
import 'package:gains_and_guide/features/workout_review/application/session_review_providers.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/running/domain/run_record.dart';
import 'package:gains_and_guide/features/weekly_report/application/weekly_activity_view.dart';
import 'package:gains_and_guide/features/weekly_report/application/workout_progress_providers.dart';
import 'package:gains_and_guide/features/weekly_report/domain/cardio_progress.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/widgets/cardio_progress_panel.dart';

void main() {
  test('구간 측정으로 누락된 시간, 거리, 강도를 보완하되 원본 측정값은 유지한다', () {
    final repo = CardioComparisonRepository(DatabaseHelper.instance, 'a');
    final row = {
      'id': 1,
      'user_id': 'a',
      'cardio_name': '러닝',
      'date': '2026-12-15',
      'run_json': const RunRecord(
          kind: RunKind.outdoor,
          rpe: 7,
          segments: [RunSegment(seconds: 1800, metres: 5000)]).toJson(),
    };
    final m = repo.measurementFor(row, null)!;
    expect((m.minutes, m.distance, m.rpe), (30, 5, 7));
    final corrected = repo.measurementFor(
        {...row, 'distance_km': 5.1, 'duration_minutes': 31}, null)!;
    expect((corrected.minutes, corrected.distance), (31, 5.1));
  });

  testWidgets('리포트를 열어 둔 채 다음 날 운동을 마치면 두 탭의 조회일이 갱신된다', (tester) async {
    var now = DateTime(2026, 12, 13);
    final dates = <String>{};
    final container = ProviderContainer(overrides: [
      userIdentityProvider.overrideWithValue(const TokenUserIdentity('a')),
      diaryClockProvider.overrideWithValue(() => now),
      routineProgressProvider.overrideWith((ref, day) async {
        dates.add('routine-$day');
        return const ProgressBook([], [], []);
      }),
      cardioReportProvider.overrideWith((ref, day) async {
        dates.add('cardio-$day');
        return const CardioReportData([], []);
      }),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: WorkoutProgressScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '심폐 지구력'));
    await tester.pumpAndSettle();
    now = DateTime(2026, 12, 14);
    container.read(sessionReviewRevisionProvider.notifier).state++;
    await tester.pumpAndSettle();
    expect(
        dates,
        containsAll([
          'routine-2026-12-13',
          'cardio-2026-12-13',
          'routine-2026-12-14',
          'cardio-2026-12-14'
        ]));
  });
  const end = '2026-12-18';
  final data = CardioReportData.through(end, const [
    CardioMeasurement(
        key: 'future', date: '2026-12-19', activity: '실외 러닝', minutes: 100),
    CardioMeasurement(key: 'a', date: end, activity: '걷기', minutes: 15),
    CardioMeasurement(
        key: 'b',
        date: '2026-12-17',
        activity: '런닝머신 조깅',
        minutes: 50,
        distance: 7.35,
        calories: 552,
        run: RunRecord(
            kind: RunKind.treadmill,
            segments: [RunSegment(seconds: 3000, metres: 7350)])),
    CardioMeasurement(
        key: 'c', date: '2026-12-16', activity: 'Zone 2 걷기 (선택)', minutes: 45),
    CardioMeasurement(
        key: 'd',
        date: '2026-12-15',
        activity: '런닝머신 조깅',
        minutes: 40,
        distance: 6,
        localId: 4),
    CardioMeasurement(
        key: 'e', date: '2026-12-15', activity: '걷기', minutes: 15.9),
    CardioMeasurement(
        key: 'f', date: '2026-12-14', activity: '걷기', minutes: 40),
    CardioMeasurement(
        key: 'g', date: '2026-12-14', activity: '런닝머신 걷기', minutes: 17),
    CardioMeasurement(
        key: 'past',
        date: '2026-12-13',
        activity: '달리기',
        minutes: 30,
        reviewOnly: true),
  ]);
  test('주 경계, 트레드밀 걷기와 구간 없는 조깅을 구분한다', () {
    expect(data.measurements.length, 8);
    expect(data.weeks.last.minutes, closeTo(222.9, .001));
    expect(data.weeks.last.byActivity['러닝'], 90);
    expect(data.weeks.last.byActivity['걷기'], closeTo(132.9, .001));
    expect(data.weeks[2].minutes, 30);
    expect(data.weeks.first.minutes, isNull);
  });

  testWidgets('러닝 분석과 유산소 추이는 같은 기간과 실제 기록을 사용한다', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 2400);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          recordedActivityEnergyProvider.overrideWith((ref, date) async => (
                workoutKcal: null,
                walkingKcal: null,
                app: const AppWorkoutEnergy(cardioKcalById: {4: 480}),
                duplicateExcludedKcal: 0.0,
                weightNote: null
              )),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    child: CardioProgressPanel(
                        data: data,
                        end: end,
                        onEdit: (_) async {},
                        activityView: WeeklyActivityView.trend))))));
    await tester.pumpAndSettle();
    expect(find.text('11/23 – 12/18'), findsNWidgets(2));
    expect(find.text('3회 · 2시간'), findsOneWidget);
    expect(find.text('러닝 2시간'), findsOneWidget);
    expect(find.textContaining('합계 4시간 13분'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<bool>));
    await tester.pumpAndSettle();
    await tester
        .tap(find.text(data.weeks.last.isCurrent ? '이번 주' : '선택한 주').last);
    await tester.pumpAndSettle();
    expect(find.text('12/14 – 12/18'), findsNWidgets(2));
    expect(find.text('2회 · 1시간 30분'), findsOneWidget);
    expect(find.text('13.35 km · 평균 06:44 /km'), findsOneWidget);
    expect(find.text('소모량 1032 kcal · 2/2회 반영'), findsOneWidget);
    expect(find.text('3시간 43분'), findsOneWidget);
    expect(find.text('러닝 1시간 30분'), findsOneWidget);
    expect(find.text('걷기 2시간 13분'), findsOneWidget);
    await tester.tap(find.text('실외 러닝'));
    await tester.pumpAndSettle();
    expect(find.text('이 기간에 러닝 기록이 없어요.'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<bool>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('최근 4주').last);
    await tester.pumpAndSettle();
    expect(find.text('1회 · 30분'), findsOneWidget);
    expect(find.text('11/23 – 12/18'), findsNWidgets(2));
    await tester.tap(find.text('전체 러닝'));
    await tester.pumpAndSettle();
    expect(find.text('3회 · 2시간'), findsOneWidget);
    expect(find.text('13.35 km · 평균 06:44 /km'), findsOneWidget);
    expect(find.textContaining('미기록 1회'), findsOneWidget);
    tester.view.physicalSize = const Size(320, 2400);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
