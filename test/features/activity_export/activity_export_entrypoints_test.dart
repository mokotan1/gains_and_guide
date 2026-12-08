import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/activity_export/application/activity_export_service.dart';
import 'package:gains_and_guide/features/activity_export/application/activity_share_service.dart';
import 'package:gains_and_guide/features/activity_export/domain/workout_export.dart';
import 'package:gains_and_guide/features/activity_export/presentation/workout_export_screen.dart';
import 'package:gains_and_guide/features/home/data/workout_log_repository.dart';
import 'package:gains_and_guide/features/home/presentation/workout_history_screen.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/weekly_report/application/weekly_report_service.dart';
import 'package:gains_and_guide/features/weekly_report/domain/models/weekly_metrics.dart';
import 'package:gains_and_guide/features/weekly_report/domain/models/weekly_report.dart';
import 'package:gains_and_guide/features/weekly_report/domain/weekly_report_generator.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/weekly_report_screen.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review_generator.dart';
import 'package:gains_and_guide/features/workout_review/presentation/session_review_screen.dart';

class _Export extends ActivityExportService {
  _Export()
      : super(DatabaseHelper.instance,
            userIdentity: const TokenUserIdentity('test'));
  final seen = <({DateTime start, DateTime end, bool deviceRecords})>[];
  @override
  Future<WorkoutExport> loadWorkout(DateTime start, DateTime end,
      {bool includeDeviceHistory = false}) async {
    seen.add((start: start, end: end, deviceRecords: includeDeviceHistory));
    final date = workoutExportDate(start);
    return WorkoutExport(
      start: date,
      end: workoutExportDate(end),
      rows: [
        WorkoutExportRow(
            date: date, name: '시티드 로우', isCardio: false, set: 1, reps: 10)
      ],
    );
  }
}

class _Share extends ActivityShareService {
  int calls = 0;
  @override
  Future<ActivityShareOutcome> shareWorkoutText(String text,
      {required String title, Rect? origin}) async {
    calls++;
    return ActivityShareOutcome.dismissed;
  }
}

class _Log extends Fake implements WorkoutLogRepository {
  @override
  Future<WorkoutDayDetails> getDay(String userId, String date) async => (
        strength: <Map<String, dynamic>>[
          {
            'name': '시티드 로우',
            'sets': 1,
            'weight': 20.0,
            'reps': 10,
            'rpe': 7,
            'date': date
          }
        ],
        cardio: <Map<String, dynamic>>[],
      );
}

class _Week extends Fake implements WeeklyReportService {
  @override
  Future<WeeklyReport> getOrGenerateReport({DateTime? weekStart}) async =>
      WeeklyReportGenerator.generate(WeeklyMetrics(
        weekStart: DateTime(2026, 6, 1),
        weekEnd: DateTime(2026, 6, 7),
        totalSessions: 0,
        totalVolume: 0,
        avgRpe: 0,
        acwr: 0,
        volumeByMuscle: {},
        estimated1RMs: {},
        failureRate: 0,
      ));
}

void main() {
  Future<void> mount(WidgetTester tester, Widget screen, _Export exporter,
      _Share sharing) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      userIdentityProvider.overrideWithValue(const TokenUserIdentity('test')),
      onboardingProfileProvider.overrideWith((ref) async => null),
      activityExportServiceProvider.overrideWithValue(exporter),
      activityShareServiceProvider.overrideWithValue(sharing),
      workoutLogRepositoryProvider.overrideWithValue(_Log()),
      weeklyReportServiceProvider.overrideWithValue(_Week()),
    ], child: MaterialApp(home: screen)));
    await tester.pumpAndSettle();
  }

  testWidgets('평가의 운동 기록 공유는 해당 날짜만 열고 공유창을 자동 실행하지 않는다', (tester) async {
    final exporter = _Export();
    final sharing = _Share();
    final review =
        SessionReviewGenerator.generate(date: '2026-12-04', exercises: [
      Exercise.initial(id: 'row', name: '시티드 로우', sets: 1, reps: 10, weight: 20)
          .copyWith(setStatus: [true]),
    ]);
    await mount(tester, SessionReviewScreen(review: review, ownerId: 'test'),
        exporter, sharing);
    await tester.tap(find.byTooltip('이 날짜의 운동 기록 공유'));
    await tester.pumpAndSettle();
    expect(find.byType(WorkoutExportScreen), findsOneWidget);
    expect(exporter.seen.last.start, DateTime(2026, 12, 4));
    expect(exporter.seen.last.end, DateTime(2026, 12, 4));
    expect(exporter.seen.last.deviceRecords, isFalse);
    expect(find.text('세트별 기록'), findsOneWidget);
    expect(find.text('최근 7일'), findsNothing);
    expect(sharing.calls, 0);
  });

  testWidgets('상세 기록 공유는 보고 있던 날짜를 유지한다', (tester) async {
    final exporter = _Export();
    final sharing = _Share();
    await mount(
        tester,
        const WorkoutHistoryDetailScreen(sessionDate: '2026-06-10'),
        exporter,
        sharing);
    await tester.tap(find.byTooltip('이 날짜의 상세 기록 공유'));
    await tester.pumpAndSettle();
    expect(exporter.seen.last.start, DateTime(2026, 6, 10));
    expect(exporter.seen.last.end, DateTime(2026, 6, 10));
    expect(sharing.calls, 0);
  });

  testWidgets('주간 평가 공유는 보고서의 주간 범위를 유지한다', (tester) async {
    final exporter = _Export();
    final sharing = _Share();
    await mount(tester, const WeeklyReportScreen(), exporter, sharing);
    await tester.tap(find.byTooltip('이 주의 기록 CSV 내보내기'));
    await tester.pumpAndSettle();
    expect(exporter.seen.last.start, DateTime(2026, 6, 1));
    expect(exporter.seen.last.end, DateTime(2026, 6, 7));
    expect(find.text('CSV 저장'), findsOneWidget);
    expect(sharing.calls, 0);
  });
}
