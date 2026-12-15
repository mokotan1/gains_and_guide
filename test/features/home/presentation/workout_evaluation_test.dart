import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/config/app_config.dart';
import 'package:gains_and_guide/core/domain/health/workout_timing.dart';
import 'package:gains_and_guide/core/domain/models/user_profile.dart';
import 'package:gains_and_guide/core/domain/models/deload_recommendation.dart';
import 'package:gains_and_guide/core/domain/repositories/workout_history_repository.dart';
import 'package:gains_and_guide/core/network/api_client.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/calendar_import/domain/calendar_catalog_matcher.dart';
import 'package:gains_and_guide/features/calendar_import/domain/calendar_event_parser.dart';
import 'package:gains_and_guide/features/deload/application/deload_service.dart';
import 'package:gains_and_guide/features/home/domain/next_set_load_suggestion.dart';
import 'package:gains_and_guide/features/home/presentation/home_screen.dart';
import 'package:gains_and_guide/features/home/presentation/today_screen.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/routine/application/workout_service.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/routine/domain/calendar_exercise_details.dart';
import 'package:gains_and_guide/features/deload/presentation/deload_banner_widget.dart';
import 'package:gains_and_guide/features/weekly_report/application/weekly_report_service.dart';
import 'package:gains_and_guide/features/weekly_report/application/workout_progress_providers.dart';
import 'package:gains_and_guide/features/weekly_report/domain/models/weekly_report.dart';
import 'package:gains_and_guide/features/weekly_report/domain/models/weekly_metrics.dart';
import 'package:gains_and_guide/features/weekly_report/domain/weekly_report_generator.dart';
import 'package:gains_and_guide/features/weekly_report/presentation/weekly_report_screen.dart';
import 'package:gains_and_guide/features/workout_review/application/session_review_providers.dart';
import 'package:gains_and_guide/features/workout_review/data/session_review_repository.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review.dart';
import 'package:gains_and_guide/features/workout_review/presentation/session_review_screen.dart';

import '../../../mocks/fake_deload_service.dart';
import '../../../mocks/fake_workout_service.dart';

class _Network extends http.BaseClient {
  int requests = 0;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests++;
    throw StateError('평가에는 네트워크가 필요하지 않습니다.');
  }
}

class _History implements WorkoutHistoryRepository {
  Completer<List<Map<String, dynamic>>>? pending;
  @override
  Future<List<Map<String, dynamic>>> getAllHistory() =>
      pending?.future ?? Future.value(<Map<String, dynamic>>[]);
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _Week implements WeeklyReportService {
  bool cardioLastWeek = false;
  final requested = <DateTime?>[];
  @override
  Future<WeeklyReport> getOrGenerateReport({DateTime? weekStart}) async {
    requested.add(weekStart);
    if (!cardioLastWeek) throw StateError('이전 주 없음');
    final start = weekStart ?? DateTime.now();
    return WeeklyReportGenerator.generate(WeeklyMetrics(
        weekStart: start,
        weekEnd: start.add(const Duration(days: 6)),
        totalSessions: 0,
        totalVolume: 0,
        avgRpe: 0,
        acwr: 0,
        volumeByMuscle: const {},
        estimated1RMs: const {},
        failureRate: 0,
        totalCardioSessions: 1,
        totalCardioMinutes: 20));
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _ReviewRepository extends SessionReviewRepository {
  SessionReview? latest;
  bool fail = false;
  @override
  Future<SessionReview?> loadLatest(String userId) async => latest;
  @override
  Future<void> save(String userId, SessionReview review) async {
    if (fail) throw StateError('평가 보관 실패');
    latest = review;
  }
}

class _WorkoutService extends FakeWorkoutService {
  int saves = 0;
  bool fail = false;
  Completer<void>? pending;
  bool failCleanup = false;
  bool failFinishedPrefs = false;
  bool failTimerStart = false;

  @override
  Future<void> clearSession() async {
    if (failCleanup) throw StateError('세션 정리 실패');
    await super.clearSession();
  }

  @override
  Future<void> saveCurrentSession(
    List<Exercise> state,
    bool finished, {
    List<Exercise>? beforeDeload,
    bool declinedDeload = false,
    String? sessionId,
    String? sessionDate,
    WorkoutTimer? timer,
  }) async {
    if (finished && failFinishedPrefs) throw StateError('종료 캐시 저장 실패');
    if (failTimerStart && timer?.isRunning == true) {
      throw StateError('타이머 저장 실패');
    }
    await super.saveCurrentSession(state, finished,
        beforeDeload: beforeDeload,
        declinedDeload: declinedDeload,
        sessionId: sessionId,
        sessionDate: sessionDate,
        timer: timer);
  }

  @override
  Future<bool> commitWorkoutSession({
    required String userId,
    required String sessionId,
    required String date,
    required List<Exercise> exercises,
    required List<Map<String, dynamic>> weightHistory,
    required List<Map<String, dynamic>> cardioRows,
    required Map<String, double> progressions,
    required bool completeDeload,
    WorkoutTiming? timing,
  }) async {
    saves++;
    if (pending != null) await pending!.future;
    if (fail) throw StateError('운동 기록 저장 실패');
    return super.commitWorkoutSession(
      userId: userId,
      sessionId: sessionId,
      date: date,
      exercises: exercises,
      weightHistory: weightHistory,
      cardioRows: cardioRows,
      progressions: progressions,
      completeDeload: completeDeload,
      timing: timing,
    );
  }
}

void main() {
  late _WorkoutService service;
  late FakeDeloadService deload;
  late _ReviewRepository reviews;
  late _Network network;
  late WorkoutNotifier notifier;
  late _History history;
  late _Week week;

  Future<void> launch(WidgetTester tester,
      {bool partial = false,
      List<Exercise>? initial,
      Size surfaceSize = const Size(440, 1100),
      double textScale = 1,
      Widget home = const HomeScreen(),
      List<Override> overrides = const []}) async {
    final today = DateTime.now().toIso8601String().split('T').first;
    service.lastDate = today;
    service.currentSession = initial ??
        [
          Exercise(
            id: 'beginner_strength_d5_row',
            name: '시티드 로우',
            sets: 2,
            reps: 10,
            weight: 20,
            setStatus: [true, !partial],
            setRpe: [10, 7],
            setFailed: [false, !partial],
          )
        ];
    service.legacy = false;
    notifier = WorkoutNotifier(
        service, deload, const TokenUserIdentity('review-user'));
    await notifier.ready;
    await tester.binding.setSurfaceSize(surfaceSize);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(ProviderScope(
        overrides: [
          workoutProvider.overrideWith((ref) => notifier),
          workoutServiceProvider.overrideWithValue(service),
          deloadServiceProvider.overrideWithValue(deload),
          workoutHistoryRepositoryProvider.overrideWithValue(history),
          weeklyReportServiceProvider.overrideWithValue(week),
          userIdentityProvider
              .overrideWithValue(const TokenUserIdentity('review-user')),
          onboardingProfileProvider.overrideWith((ref) async => UserProfile(
                goal: TrainingGoal.strength,
                level: TrainingLevel.beginner,
                frequency: WeeklyFrequency.moderate,
                equipment: {EquipmentType.machine},
                createdAt: DateTime(2026),
              )),
          sessionReviewRepositoryProvider.overrideWithValue(reviews),
          apiClientProvider.overrideWithValue(ApiClient(
              const AppConfig(
                apiBaseUrl: 'https://unavailable.invalid',
                defaultTimeout: Duration(seconds: 1),
                supabaseUrl: '',
                supabaseAnonKey: '',
              ),
              httpClient: network)),
          ...overrides,
        ],
        child: MaterialApp(
            theme: AppTheme.lightTheme,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!),
            home: home)));
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester) async {
    final button = find.text('운동 시작');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(notifier.canRecordSets, isTrue);
  }

  Future<void> finish(WidgetTester tester) async {
    if (find.byType(SnackBar).evaluate().isNotEmpty) {
      await tester.tap(find.descendant(
          of: find.byType(SnackBar), matching: find.byType(IconButton)));
      await tester.pumpAndSettle();
    }
    final button = find.text('운동 종료 · 평가 보기');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    service = _WorkoutService();
    deload = FakeDeloadService();
    reviews = _ReviewRepository();
    network = _Network();
    history = _History();
    week = _Week();
  });

  for (final zone in [2, 3]) {
    testWidgets(
        'imported Zone $zone and its duration survive both workout views',
        (tester) async {
      final name = 'Zone $zone';
      final parser = CalendarEventParser(CalendarCatalogMatcher(const []));
      final draft = parser
          .parse(title: '$name 30분', description: '', sourceId: 'zone-$zone')
          .planDrafts
          .single;
      final exercise = draft.resolve(useOriginalName: true)!;
      await launch(
        tester,
        initial: [exercise],
        overrides: [
          dayHealthProvider.overrideWith((_, date) => (
                DiaryEnergyWindow.forDate(DateTime.parse(date),
                    now: DateTime.now()),
                const DiaryHealthDay(),
              )),
          sessionVolumeHistoryProvider.overrideWith((_, __) => []),
        ],
        home: Builder(
          builder: (context) => TodayScreen(
            onWorkout: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const HomeScreen())),
            onPrograms: () {},
            onReport: () {},
            onSteps: (_) {},
            onCalendar: () {},
            onProfile: () {},
          ),
        ),
      );
      expect(find.text(name), findsOneWidget);
      expect(find.textContaining('목표 30분'), findsOneWidget);
      await tester.tap(find.text('운동 시작'));
      await tester.pumpAndSettle();
      expect(find.text(name), findsOneWidget);
      expect(find.textContaining('30분', findRichText: true), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  for (final width in [320.0, 390.0]) {
    testWidgets('${width}px 운동 시작 전과 정지 중에는 근력·유산소 결과 입력을 잠근다', (tester) async {
      await launch(tester, surfaceSize: Size(width, 900), initial: [
        Exercise.initial(id: 'lift', name: '스쿼트', sets: 1, reps: 5, weight: 30),
        Exercise.initial(
            id: 'run',
            name: '달리기',
            sets: 1,
            reps: 10,
            weight: 0,
            isCardio: true),
      ]);
      final showCardio = find.byTooltip('달리기 세트 펼치기');
      await tester.ensureVisible(showCardio);
      await tester.tap(showCardio);
      await tester.pumpAndSettle();
      void checkLocked(bool locked) {
        final boxes = tester.widgetList<Checkbox>(find.byType(Checkbox));
        expect(boxes, hasLength(2));
        for (final box in boxes) {
          expect(box.onChanged == null, locked);
        }
      }

      checkLocked(true);
      expect(find.textContaining('‘운동 시작’을 눌러'), findsOneWidget);
      expect(find.byKey(const ValueKey('next_set_lift_0')), findsNothing);
      await start(tester);
      checkLocked(false);
      expect(find.byKey(const ValueKey('next_set_lift_0')), findsOneWidget);
      await tester.tap(find.text('일시정지'));
      await tester.pumpAndSettle();
      checkLocked(true);
      await tester.tap(find.text('운동 계속'));
      await tester.pumpAndSettle();
      checkLocked(false);
      await tester.tap(find.text('일시정지'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('타이머 초기화'));
      await tester.pumpAndSettle();
      checkLocked(true);
      expect(notifier.state.every((e) => e.completedSetCount == 0), isTrue);
    });
  }

  testWidgets('시작 저장이 실패하면 체크 잠금을 유지하고 다시 시작할 수 있다', (tester) async {
    await launch(tester, initial: [
      Exercise.initial(
          id: 'press', name: '벤치 프레스', sets: 1, reps: 5, weight: 40)
    ]);
    service.failTimerStart = true;
    await tester.tap(find.text('운동 시작'));
    await tester.pumpAndSettle();
    expect(notifier.timer, isNull);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).onChanged, isNull);
    expect(find.textContaining('운동 타이머를 저장하지 못했어요'), findsOneWidget);
    service.failTimerStart = false;
    await start(tester);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).onChanged, isNotNull);
  });

  testWidgets('내 운동에서 타이머를 시작하고 일시정지와 초기화를 할 수 있다', (tester) async {
    await launch(tester);
    await tester.ensureVisible(find.text('운동 시작'));
    await tester.tap(find.text('운동 시작'));
    await tester.pumpAndSettle();
    expect(find.textContaining('운동 시간 '), findsOneWidget);
    await tester.tap(find.text('일시정지'));
    await tester.pumpAndSettle();
    expect(find.text('운동 계속'), findsOneWidget);
    await tester.tap(find.byTooltip('타이머 초기화'));
    await tester.pumpAndSettle();
    expect(find.text('운동 시작'), findsOneWidget);
    expect(find.textContaining('운동 시간 '), findsNothing);
  });

  testWidgets('서버 없이 저장하고 성공·미달 평가 카드를 표시한다', (tester) async {
    await launch(tester);
    await finish(tester);
    expect(find.byType(SessionReviewScreen), findsOneWidget);
    expect(find.text('이번 운동 수행'), findsOneWidget);
    expect(find.text('운동 강도'), findsOneWidget);
    expect(reviews.latest!.successfulStrengthSets, 1);
    expect(reviews.latest!.failedStrengthSets, 1);
    expect(reviews.latest!.goalLabel, '스트렝스 향상');
    expect(service.savedHistoryData, hasLength(2));
    expect(service.savedWeeklyProgram, isNull);
    expect(network.requests, 0);
    expect(find.textContaining('AI'), findsNothing);
    expect(find.textContaining('다음 회차'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('저장 중 중복 종료를 막는다', (tester) async {
    service.pending = Completer<void>();
    await launch(tester);
    final button = find.text('운동 종료 · 평가 보기');
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(service.saves, 1);
    final loading = find.text('운동 기록 저장 중');
    await tester.tap(loading, warnIfMissed: false);
    await tester.pump();
    expect(service.saves, 1);
    service.pending!.complete();
    await tester.pumpAndSettle();
    expect(service.savedHistoryData, hasLength(2));
    expect(network.requests, 0);
  });

  testWidgets('기록 저장 실패는 입력을 보존하고 다시 저장할 수 있다', (tester) async {
    service.fail = true;
    await launch(tester);
    await finish(tester);
    expect(find.byType(SessionReviewScreen), findsNothing);
    expect(notifier.state, hasLength(1));
    expect(reviews.latest, isNull);
    service.fail = false;
    await finish(tester);
    expect(service.savedHistoryData, hasLength(2));
    expect(find.byType(SessionReviewScreen), findsOneWidget);
    expect(network.requests, 0);
  });

  testWidgets('평가 보관 실패가 운동 기록 재저장으로 이어지지 않는다', (tester) async {
    reviews.fail = true;
    await launch(tester);
    await finish(tester);
    expect(find.byType(SessionReviewScreen), findsOneWidget);
    expect(find.textContaining('운동 기록은 저장됐습니다.'), findsOneWidget);
    expect(service.savedHistoryData, hasLength(2));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('평가 카드 보기'), findsOneWidget);
    expect(find.text('운동 종료 · 평가 보기'), findsNothing);
    expect(service.saves, 1);
  });

  testWidgets('일부 미기록 상태에서 종료를 취소하거나 실제 기록만 평가한다', (tester) async {
    await launch(tester, partial: true);
    await finish(tester);
    expect(find.textContaining('1세트는 미기록'), findsOneWidget);
    await tester.tap(find.text('계속 운동하기'));
    await tester.pumpAndSettle();
    expect(service.saves, 0);
    await finish(tester);
    await tester.tap(find.text('종료하고 평가 보기'));
    await tester.pumpAndSettle();
    expect(reviews.latest!.plannedStrengthSets, 2);
    expect(reviews.latest!.recordedStrengthSets, 1);
    expect(service.savedHistoryData, hasLength(1));
    expect(network.requests, 0);
  });

  for (final failure in ['cleanup', 'finished']) {
    testWidgets('기록 커밋 뒤 $failure 캐시 실패에도 평가를 제공하고 다시 저장하지 않는다',
        (tester) async {
      service.failCleanup = failure == 'cleanup';
      service.failFinishedPrefs = failure == 'finished';
      await launch(tester);
      await finish(tester);
      expect(find.byType(SessionReviewScreen), findsOneWidget);
      expect(service.savedHistoryData, hasLength(2));
      expect(reviews.latest, isNotNull);
      expect(find.textContaining('기록을 저장하지 못했습니다'), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('운동 종료 · 평가 보기'), findsNothing);
      expect(service.saves, 1);
      expect(network.requests, 0);
      expect(tester.takeException(), isNull);
    });
  }
  testWidgets('편집한 유산소 시간으로 시작하고 실제 확인한 시간·미입력 강도를 평가한다', (tester) async {
    await launch(tester, initial: [
      Exercise.initial(
              id: 'walk',
              name: '걷기',
              sets: 1,
              reps: 20,
              weight: 0,
              isCardio: true)
          .copyWith(setReps: [3])
    ]);
    await start(tester);
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    expect(find.text('계획 3분'), findsOneWidget);
    await tester.tap(find.text('운동 종료'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '2');
    await tester.tap(find.text('확인하고 기록'));
    await tester.pumpAndSettle();
    await finish(tester);
    expect(service.savedCardioRows.single['duration_minutes'], 2);
    expect(service.savedCardioRows.single['rpe'], isNull);
    expect(reviews.latest!.cardioMinutes, 2);
    expect(reviews.latest!.plannedCardioMinutes, 3);
    expect(reviews.latest!.averageRpe, isNull);
    expect(network.requests, 0);
  });

  for (final success in [true, false]) {
    testWidgets('근력 ${success ? "성공" : "실패"}에서 강도를 건너뛰면 null을 보존한다',
        (tester) async {
      await launch(tester, initial: [
        Exercise.initial(
            id: 'beginner_row', name: '시티드 로우', sets: 1, reps: 10, weight: 20)
      ]);
      await start(tester);
      await tester.tap(find.byType(Checkbox).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(success ? '성공' : '실패'));
      await tester.pumpAndSettle();
      if (!success) {
        await tester.tap(find.widgetWithText(ElevatedButton, '실패 기록'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('강도 입력 건너뛰기'));
      await tester.pumpAndSettle();
      await finish(tester);
      expect(service.savedHistoryData.single['rpe'], isNull);
      expect(service.savedHistoryData.single['is_failed'], success ? 0 : 1);
      expect(reviews.latest!.averageRpe, isNull);
    });
  }

  testWidgets('강도 10을 선택한 성공 세트는 실패로 바뀌지 않는다', (tester) async {
    await launch(tester, initial: [
      Exercise.initial(
          id: 'beginner_row', name: '시티드 로우', sets: 1, reps: 10, weight: 20)
    ]);
    await start(tester);
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('성공'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10').last);
    await tester.pumpAndSettle();
    await finish(tester);
    expect(service.savedHistoryData.single['rpe'], 10);
    expect(service.savedHistoryData.single['is_failed'], 0);
    expect(reviews.latest!.successfulStrengthSets, 1);
  });

  for (final accept in [true, false]) {
    testWidgets('첫 세트 강도 2에 두 번째 세트만 선택형 증량 · ${accept ? '수락' : '유지'}',
        (tester) async {
      await launch(tester, initial: [
        Exercise.initial(
            id: 'press', name: '체스트 프레스', sets: 3, reps: 10, weight: 20)
      ]);
      expect(find.textContaining('같은 자세로 약 3회'), findsOneWidget);
      await start(tester);
      final firstSet = find.byType(Checkbox).first;
      await tester.ensureVisible(firstSet);
      await tester.tap(firstSet);
      await tester.pumpAndSettle();
      await tester.tap(find.text('성공'));
      await tester.pumpAndSettle();
      expect(find.text('같은 자세로 몇 번 더 할 수 있었나요?'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '2'));
      await tester.pumpAndSettle();
      expect(find.text('첫 세트가 아주 가벼웠네요'), findsOneWidget);
      expect(notifier.state.single.setWeights, [20, 20, 20]);
      if (accept) {
        await tester.enterText(find.byType(TextFormField), '22.5');
        await tester.tap(find.text('무게 선택'));
      } else {
        await tester.tap(find.text('그대로 하기'));
      }
      await tester.pumpAndSettle();
      expect(find.text('휴식 타이머'), findsOneWidget);
      expect(notifier.state.single.setWeights, [20, accept ? 22.5 : 20, 20]);
      expect(notifier.state.single.setRpe, [2, null, null]);
      await tester.tap(find.text('건너뛰기'));
      await tester.pumpAndSettle();
    });
  }

  test('증량은 완료한 첫 작업 세트와 같은 무게의 미기록 두 번째 세트에만 제안한다', () {
    final exercise = Exercise.initial(
            id: 'press', name: '체스트 프레스', sets: 2, reps: 10, weight: 20)
        .copyWith(
      setStatus: [true, false],
      setRpe: [2, null],
      setActualReps: [10, null],
    );
    expect(canSuggestSecondSetLoad(exercise, isDeload: false), isTrue);
    expect(canSuggestSecondSetLoad(exercise, isDeload: true), isFalse);
    for (final unavailable in [
      exercise.copyWith(setRpe: [3, null]),
      exercise.copyWith(setRpe: [null, null]),
      exercise.copyWith(setActualReps: [9, null]),
      exercise.copyWith(setFailed: [true, false]),
      exercise.copyWith(setStatus: [true, true]),
      exercise.copyWith(setWeights: [20, 25]),
      exercise.copyWith(name: '보조 풀업'),
      exercise.copyWith(name: '체스트 프레스 워밍업'),
      exercise.copyWith(isBodyweight: true),
      exercise.copyWith(
          calendarDetails:
              CalendarExerciseDetails(sourceKey: 'w5', rawText: '')),
    ]) {
      expect(canSuggestSecondSetLoad(unavailable, isDeload: false), isFalse);
    }
  });
  testWidgets('비교 자료 조회 중 프로그램·세트를 바꿔도 원래 회차만 정산한다', (tester) async {
    history.pending = Completer<List<Map<String, dynamic>>>();
    await launch(tester);
    final finishButton = find.text('운동 종료 · 평가 보기');
    await tester.ensureVisible(finishButton);
    await tester.tap(finishButton);
    await tester.pump();
    expect(notifier.isSettling, isTrue);
    expect(service.saves, 0);
    await notifier.applyWeeklyProgram({
      DateTime.now().weekday: [
        Exercise.initial(
            id: 'other', name: '다른 운동', sets: 1, reps: 5, weight: 10)
      ]
    });
    notifier.updateSetReps(0, 0, 1);
    expect(notifier.state.single.name, '시티드 로우');
    history.pending!.complete([]);
    await tester.pumpAndSettle();
    expect(service.savedHistoryData, hasLength(2));
    expect(
        service.savedHistoryData
            .every((row) => row['name'] == '시티드 로우' && row['reps'] == 10),
        isTrue);
    expect(reviews.latest!.exercises.single.name, '시티드 로우');
    expect(service.saves, 1);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(notifier.isSettling, isFalse);
  });

  testWidgets('지난주 유산소만 있어도 배너가 뜨고 동일한 주 평가를 연다', (tester) async {
    week.cardioLastWeek = true;
    await launch(tester);
    final now = DateTime.now();
    final monday = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1 + 7));
    await tester.tap(find.text('지난주 운동 리포트'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<WeeklyReportScreen>(find.byType(WeeklyReportScreen))
            .weekStart,
        monday);
    expect(week.requested, [monday, monday]);
    expect(find.textContaining('20분'), findsWidgets);
  });

  for (final spec in [
    (
      name: 'AMRAP',
      minimum: 5,
      maximum: null,
      actual: 8,
      unit: 'reps',
      target: '5+회'
    ),
    (
      name: '반복 범위',
      minimum: 8,
      maximum: 10,
      actual: 9,
      unit: 'reps',
      target: '8–10회'
    ),
    (
      name: '초 범위',
      minimum: 30,
      maximum: 60,
      actual: 45,
      unit: 'seconds',
      target: '30–60초'
    ),
  ]) {
    testWidgets('일정 ${spec.name} 성공은 실제 수행값을 입력받고 계획을 보존한다', (tester) async {
      await launch(tester, initial: [
        Exercise.initial(
          id: 'calendar_import_input',
          name: '일정 운동',
          sets: 1,
          reps: spec.minimum,
          weight: 0,
          calendarDetails: CalendarExerciseDetails(
              sourceKey: 'source',
              rawText: '원문',
              amrap: [spec.maximum == null],
              repMax: [spec.maximum],
              minWeights: [12],
              maxWeights: [16],
              perHand: true,
              targetUnit: spec.unit),
        ),
      ]);
      expect(find.textContaining(spec.target), findsWidgets);
      expect(find.textContaining('한 손 12~16kg'), findsWidgets);
      await start(tester);
      await tester.tap(find.byType(Checkbox).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('성공'));
      await tester.pumpAndSettle();
      expect(find.byType(TextFormField), findsOneWidget);
      expect(
          tester
              .widget<TextFormField>(find.byType(TextFormField))
              .controller!
              .text,
          isEmpty);
      await tester.tap(find.text('확인하고 기록'));
      await tester.pumpAndSettle();
      expect(notifier.state.single.setActualReps.single, isNull);
      expect(find.text('강도 입력 건너뛰기'), findsNothing);
      await tester.enterText(find.byType(TextFormField), '${spec.actual}');
      await tester.tap(find.text('확인하고 기록'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('강도 입력 건너뛰기'));
      await tester.pumpAndSettle();
      expect(notifier.state.single.setReps.single, spec.minimum);
      expect(notifier.state.single.setActualReps.single, spec.actual);
      expect(notifier.state.single.setFailed.single, isFalse);
      expect(find.text('${spec.actual}${_unitLabel(spec.unit)}'), findsWidgets);
      await finish(tester);
      expect(service.savedHistoryData.single['reps'], spec.actual);
    });
  }

  testWidgets('일정 실제 수행값이 최소 목표보다 작으면 미달로 보존한다', (tester) async {
    await launch(tester, initial: [
      Exercise.initial(
          id: 'calendar_import_under',
          name: '일정 운동',
          sets: 1,
          reps: 5,
          weight: 20,
          calendarDetails: CalendarExerciseDetails(
              sourceKey: 'source', rawText: '원문', amrap: [true])),
    ]);
    await start(tester);
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('성공'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '3');
    await tester.tap(find.text('확인하고 기록'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('강도 입력 건너뛰기'));
    await tester.pumpAndSettle();
    expect(notifier.state.single.setReps, [5]);
    expect(notifier.state.single.setActualReps, [3]);
    expect(notifier.state.single.setFailed, [true]);
  });

  testWidgets('실제 입력 중 같은 ID의 다른 처방으로 교체되면 기록하지 않는다', (tester) async {
    final original = Exercise.initial(
        id: 'calendar_import_replaced',
        name: '원래 운동',
        sets: 1,
        reps: 5,
        weight: 20,
        calendarDetails: CalendarExerciseDetails(
            sourceKey: 'source', rawText: '원문', amrap: [true]));
    await launch(tester, initial: [original]);
    await start(tester);
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('성공'));
    await tester.pumpAndSettle();
    await notifier.applyWeeklyProgram({
      DateTime.now().weekday: [
        original.copyWith(name: '새 운동', weight: 60, setWeights: [60])
      ]
    });
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '8');
    await tester.tap(find.text('확인하고 기록'));
    await tester.pumpAndSettle();
    expect(notifier.state.single.name, '새 운동');
    expect(notifier.state.single.setActualReps, [null]);
    expect(find.text('강도 입력 건너뛰기'), findsNothing);
  });

  testWidgets('일정 디로드는 표시하고 추가 자동 디로드를 제안하지 않는다', (tester) async {
    deload.nextEvaluationResult = const DeloadRecommendation(
        shouldDeload: true,
        totalScore: 80,
        signals: [],
        reductionRatio: 0.6,
        cycleSessions: 1,
        summary: '자동 디로드 제안');
    await launch(tester, initial: [
      Exercise.initial(
          id: 'calendar_import_deload',
          name: '일정 운동',
          sets: 1,
          reps: 5,
          weight: 35,
          calendarDetails: CalendarExerciseDetails(
              sourceKey: 'source', rawText: '원문', isScheduledDeload: true)),
    ]);
    expect(find.textContaining('일정 디로드'), findsWidgets);
    expect(notifier.deloadRecommendation!.shouldDeload, isTrue);
    expect(find.byType(DeloadBannerWidget), findsNothing);
    expect(notifier.state.single.setWeights, [35]);
  });

  testWidgets('초 단위 목표의 실패 입력도 시간을 명시하고 실제 초를 보존한다', (tester) async {
    await launch(tester, initial: [
      Exercise.initial(
          id: 'calendar_import_hold',
          name: '플랭크',
          sets: 1,
          reps: 30,
          weight: 0,
          calendarDetails: CalendarExerciseDetails(
              sourceKey: 'source',
              rawText: '원문',
              targetUnit: 'seconds',
              repMax: [60])),
    ]);
    await start(tester);
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('실패'));
    await tester.pumpAndSettle();
    expect(find.text('목표: 30–60초'), findsOneWidget);
    expect(find.text('실제 완료 시간 (초)'), findsOneWidget);
    expect(find.text('실제 완료 횟수'), findsNothing);
    await tester.tap(find.widgetWithText(ElevatedButton, '실패 기록'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('강도 입력 건너뛰기'));
    await tester.pumpAndSettle();
    expect(notifier.state.single.setReps, [30]);
    expect(notifier.state.single.setActualReps, [29]);
    expect(find.text('29초'), findsOneWidget);
  });

  testWidgets('실제값 입력 뒤 강도 선택 중 교체한 운동에는 기록하지 않는다', (tester) async {
    final original = Exercise.initial(
        id: 'calendar_import_rpe_guard',
        name: '원래 운동',
        sets: 1,
        reps: 5,
        weight: 20,
        calendarDetails: CalendarExerciseDetails(
            sourceKey: 'source', rawText: '원문', amrap: [true]));
    await launch(tester, initial: [original]);
    await start(tester);
    await tester.tap(find.byType(Checkbox).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('성공'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '8');
    await tester.tap(find.text('확인하고 기록'));
    await tester.pumpAndSettle();
    await notifier.applyWeeklyProgram({
      DateTime.now().weekday: [original.copyWith(name: '새 운동')]
    });
    await tester.tap(find.text('강도 입력 건너뛰기'));
    await tester.pumpAndSettle();
    expect(notifier.state.single.name, '새 운동');
    expect(notifier.state.single.setActualReps, [null]);
  });

  testWidgets('휴식 중 회차가 교체되면 이전 타이머를 닫는다', (tester) async {
    final original = Exercise.initial(
        id: 'calendar_import_timer_guard',
        name: '원래 운동',
        sets: 2,
        reps: 5,
        weight: 20,
        calendarDetails: CalendarExerciseDetails(
            sourceKey: 'source', rawText: '원문', amrap: [true, true]));
    await launch(tester, initial: [original]);
    await start(tester);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('성공'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '8');
    await tester.tap(find.text('확인하고 기록'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('강도 입력 건너뛰기'));
    await tester.pumpAndSettle();
    expect(find.text('휴식 타이머'), findsOneWidget);
    await notifier.applyWeeklyProgram({
      DateTime.now().weekday: [original.copyWith(name: '새 운동')]
    });
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('휴식 타이머'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('기록한 운동 삭제를 취소하면 다시 열어도 세트 결과가 남는다', (tester) async {
    await launch(tester, initial: [
      Exercise(
        id: 'recorded-row',
        name: '시티드 로우',
        sets: 2,
        reps: 10,
        weight: 20,
        setStatus: [true, true],
        setRpe: [7, 9],
        setFailed: [false, true],
        setActualReps: [10, 8],
      ),
    ]);
    final remove = find.text('운동 삭제');
    await tester.ensureVisible(remove);
    await tester.tap(remove);
    await tester.pumpAndSettle();
    expect(find.textContaining('기록한 2세트도 삭제됩니다'), findsOneWidget);
    await tester.tap(find.text('취소'));
    await tester.pumpAndSettle();

    final reopened = WorkoutNotifier(
        service, deload, const TokenUserIdentity('review-user'));
    addTearDown(reopened.dispose);
    await reopened.ready;
    expect(reopened.state.single.setActualReps, [10, 8]);
    expect(reopened.state.single.setRpe, [7, 9]);

    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, '삭제'));
    await tester.pumpAndSettle();
    expect(notifier.state, isEmpty);
    expect(service.currentSession, isEmpty);
  });

  for (final scale in [1.3, 1.6]) {
    testWidgets('320px · 글자 $scale배에서 목표·실패를 읽고 다음 운동을 펼친다', (tester) async {
      await launch(tester,
          surfaceSize: const Size(320, 1000),
          textScale: scale,
          initial: [
            Exercise(
                id: 'readable_active',
                name: '한 손 덤벨 프레스',
                sets: 2,
                reps: 8,
                weight: 14,
                setStatus: [true, false],
                setRpe: [9, null],
                setFailed: [true, false],
                setActualReps: [6, null],
                calendarDetails: CalendarExerciseDetails(
                    sourceKey: 'source',
                    rawText: '천천히 내리고 자세를 유지합니다.',
                    repMax: [12, 12],
                    minWeights: [12, 12],
                    maxWeights: [16, 16],
                    perHand: true,
                    isScheduledDeload: true)),
            Exercise.initial(
                id: 'readable_next',
                name: '다음 운동',
                sets: 2,
                reps: 10,
                weight: 20),
          ]);
      expect(find.text('내 운동'), findsOneWidget);
      expect(find.text('목표 미달'), findsOneWidget);
      expect(find.text('6회'), findsOneWidget);
      expect(find.text('8–12회'), findsNWidgets(2));
      expect(find.textContaining('일정 디로드'), findsOneWidget);
      expect(find.text('천천히 내리고 자세를 유지합니다.'), findsNothing);
      expect(find.byKey(const ValueKey('set_result_readable_next_0')),
          findsNothing);
      expect(tester.takeException(), isNull);

      final expand = find.byTooltip('다음 운동 세트 펼치기');
      await tester.ensureVisible(expand);
      await tester.tap(expand);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('set_result_readable_next_0')),
          findsOneWidget);
      expect(tester.takeException(), isNull);

      final edit = find.byKey(const ValueKey('set_edit_readable_next_0'));
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(find.text('세트 1 조정'), findsOneWidget);
      expect(find.text('이후 세트에도 적용'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('무게 (kg) 늘리기'));
      await tester.tap(find.text('확인'));
      await tester.pumpAndSettle();
      expect(notifier.state.last.setWeights, [22.5, 22.5]);

      final add = find.text('세트 추가').last;
      await tester.ensureVisible(add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(notifier.state.last.sets, 3);
      final removeSet = find.byKey(const ValueKey('readable_next_set_2'));
      await tester.ensureVisible(removeSet);
      await tester.drag(removeSet, const Offset(-300, 0));
      await tester.pumpAndSettle();
      expect(notifier.state.last.sets, 2);

      final removeExercise = find.text('운동 삭제').last;
      await tester.ensureVisible(removeExercise);
      await tester.tap(removeExercise);
      await tester.pumpAndSettle();
      expect(notifier.state, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('390px에서 완료 종목을 접고 다음 세트를 표시하며 이전 기록도 다시 연다', (tester) async {
    final squat = Exercise.initial(
        id: 'squat', name: '스쿼트', sets: 2, reps: 8, weight: 50);
    await launch(tester, surfaceSize: const Size(390, 770), initial: [
      squat.copyWith(setStatus: [true, true]),
      Exercise.initial(
          id: 'press', name: '벤치 프레스', sets: 3, reps: 10, weight: 40),
    ]);
    await start(tester);
    expect(find.byKey(const ValueKey('set_result_squat_0')), findsNothing);
    expect(find.byKey(const ValueKey('next_set_press_0')), findsOneWidget);
    for (final key in ['set_result_press_0', 'set_edit_press_0']) {
      final control = find.byKey(ValueKey(key));
      expect(tester.getSize(control), const Size(48, 48));
      expect(control.hitTestable(), findsOneWidget);
    }
    await tester.tap(find.text('스쿼트'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('set_result_squat_0')), findsOneWidget);
    expect(notifier.state.first.completedSetCount, 2);
  });

  testWidgets('모든 세트 입력 후 스크롤 없이 종료하고 저장할 수 있다', (tester) async {
    await launch(tester, surfaceSize: const Size(375, 680), initial: [
      for (var i = 0; i < 6; i++)
        Exercise.initial(
                id: 'done$i', name: '종목 $i', sets: 4, reps: 5, weight: 40)
            .copyWith(setStatus: [true, true, true, true]),
    ]);
    final button = find.text('운동 종료 · 평가 보기');
    expect(button.hitTestable(), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(service.saves, 1);
    expect(service.savedHistoryData, hasLength(24));
  });

  testWidgets('412px 기본 글자는 세트·무게·횟수·동작을 한 줄에 정렬한다', (tester) async {
    await launch(tester, surfaceSize: const Size(412, 915), initial: [
      Exercise(
          id: 'compact_squat',
          name: '백 스쿼트',
          sets: 3,
          reps: 8,
          weight: 40,
          setStatus: [true, true, false],
          setRpe: [7, 9, null],
          setActualReps: [10, 6, null],
          setFailed: [false, true, false],
          calendarDetails: CalendarExerciseDetails(
              sourceKey: 'source',
              rawText: '깊이와 자세를 유지합니다.',
              repMax: [10, 10, 10])),
    ]);
    await start(tester);
    expect(find.text('중량'), findsOneWidget);
    expect(find.text('횟수'), findsOneWidget);
    expect(tester.getSize(find.text('세트')).height, lessThanOrEqualTo(28));
    expect(find.textContaining('완료 · 목표 8–10회'), findsOneWidget);
    expect(find.textContaining('목표 미달 · 목표 8–10회'), findsOneWidget);
    for (var index = 0; index < 3; index++) {
      final number = find.byKey(ValueKey('set_number_compact_squat_$index'));
      final load = find.byKey(ValueKey('set_load_compact_squat_$index'));
      final reps = find.byKey(ValueKey('set_reps_compact_squat_$index'));
      final edit = find.byKey(ValueKey('set_edit_compact_squat_$index'));
      final result = find.byKey(ValueKey('set_result_compact_squat_$index'));
      final y = tester.getCenter(number).dy;
      for (final cell in [load, reps, edit, result]) {
        expect(tester.getCenter(cell).dy, closeTo(y, 1));
      }
      expect(tester.getSize(edit).width, greaterThanOrEqualTo(44));
      expect(tester.getSize(result).width, greaterThanOrEqualTo(44));
      expect(
          tester
              .getSize(find.byKey(ValueKey('compact_set_compact_squat_$index')))
              .height,
          lessThanOrEqualTo(112));
    }
    final record = find.byKey(const ValueKey('set_result_compact_squat_2'));
    expect(tester.getBottomRight(record).dy, lessThan(915));
    await tester.tap(record);
    await tester.pumpAndSettle();
    expect(find.text('세트 3 결과'), findsOneWidget);
    expect(find.textContaining('8–10회'), findsWidgets);
    await tester.tap(find.text('성공'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '9');
    await tester.tap(find.text('확인하고 기록'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('강도 입력 건너뛰기'));
    await tester.pumpAndSettle();
    expect(notifier.state.single.setActualReps, [10, 6, 9]);
    expect(tester.takeException(), isNull);
  });
}

String _unitLabel(String unit) => unit == 'seconds' ? '초' : '회';
