import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/home/data/workout_log_repository.dart';
import 'package:gains_and_guide/features/workout_review/application/session_review_providers.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review_generator.dart';
import 'package:gains_and_guide/features/workout_review/presentation/session_review_screen.dart';
import 'package:gains_and_guide/features/home/presentation/workout_history_screen.dart';

class _Log extends Fake implements WorkoutLogRepository {
  bool failOnce = true;

  @override
  Future<List<WorkoutDaySummary>> getDays(String userId) async {
    expect(userId, 'me');
    if (failOnce) {
      failOnce = false;
      throw StateError('read failed');
    }
    return [
      (
        date: '2026-06-10',
        strengthSets: 1,
        cardioMinutes: 20.5,
        cardioSessions: 1
      )
    ];
  }

  @override
  Future<WorkoutDayDetails> getDay(String userId, String date) async {
    expect((userId, date), ('me', '2026-06-10'));
    return (
      strength: [
        {'name': '스쿼트', 'sets': 1, 'reps': 8, 'weight': 40, 'rpe': 7}
      ],
      cardio: [
        {
          'cardio_name': 'HealthSync|달리기',
          'duration_minutes': 20.5,
          'distance_km': 3.2,
          'avg_heart_rate': 130,
          'source': 'health',
        }
      ],
    );
  }
}

void main() {
  testWidgets('다시 시도한 뒤 날짜를 누르면 근력과 건강 앱 기록을 함께 볼 수 있다', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        userIdentityProvider.overrideWithValue(const TokenUserIdentity('me')),
        workoutLogRepositoryProvider.overrideWithValue(_Log()),
        sessionReviewForDateProvider.overrideWith((ref, date) async =>
            SessionReviewGenerator.generate(date: date, exercises: [])),
      ],
      child: const MaterialApp(home: WorkoutHistoryListScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('근력 1세트 · 유산소 20.5분'));
    await tester.pumpAndSettle();
    expect(find.text('스쿼트'), findsOneWidget);
    expect(find.text('달리기'), findsOneWidget);
    expect(find.text('20.5분 · 3.2km · 평균 심박 130bpm · 건강 앱'), findsOneWidget);
    await tester.tap(find.text('이 날짜의 운동 평가'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<SessionReviewScreen>(find.byType(SessionReviewScreen))
            .review
            .date,
        '2026-06-10');
  });
}
