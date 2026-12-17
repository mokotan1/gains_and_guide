import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gains_and_guide/features/deload/application/deload_service.dart';
import 'package:gains_and_guide/features/deload/presentation/fatigue_monitor.dart';
import 'package:gains_and_guide/features/weekly_report/application/workout_progress_providers.dart';
import 'package:gains_and_guide/features/weekly_report/domain/cardio_progress.dart';
import 'package:gains_and_guide/core/constants/deload_constants.dart';
import 'package:gains_and_guide/core/presentation/app_card.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/core/domain/models/deload_recommendation.dart';
import 'package:gains_and_guide/features/deload/presentation/deload_banner_widget.dart';
import 'package:gains_and_guide/features/deload/presentation/deload_prediction_card.dart';
import 'package:gains_and_guide/features/deload/presentation/beginner_next_session_card.dart';
import 'package:gains_and_guide/core/domain/models/fatigue_signal.dart';
import 'package:gains_and_guide/features/routine/domain/beginner_program_catalog.dart';

const recommendation = DeloadRecommendation(
  shouldDeload: true,
  totalScore: 80,
  signals: [],
  reductionRatio: 0.6,
  cycleSessions: 1,
  summary: '회복 권장',
);

Widget shell(Widget child, {double textScale = 1}) => MaterialApp(
      theme: AppTheme.lightTheme,
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!),
      home: Scaffold(
          body: SingleChildScrollView(
              child: Padding(padding: const EdgeInsets.all(16), child: child))),
    );

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  final programs = beginnerPrograms();
  DeloadRecommendation fatigue(double score, {bool evidence = true}) =>
      DeloadRecommendation(
        shouldDeload: score >= 65,
        totalScore: score,
        signals: evidence
            ? const [
                FatigueSignal(
                    type: FatigueSignalType.rpeFatigue,
                    score: 0,
                    weight: 0.35,
                    reason: '최근 3세션 평균 RPE 7.0')
              ]
            : const [
                FatigueSignal(
                    type: FatigueSignalType.timeBased,
                    score: 50,
                    weight: 0.2,
                    reason: '디로드 이력 없음 (기본 50점)')
              ],
        reductionRatio: 0.6,
        cycleSessions: 1,
        summary: '',
      );

  test('모든 초보 목표는 현재 피로 경계에 맞는 다음 회차 안내를 선택한다', () {
    for (final program in programs) {
      expect(beginnerNextSessionTip(program, fatigue(39.9)), program.stable);
      expect(beginnerNextSessionTip(program, fatigue(40)), program.mild);
      expect(beginnerNextSessionTip(program, fatigue(54.9)), program.mild);
      expect(beginnerNextSessionTip(program, fatigue(55)), program.mild);
      expect(beginnerNextSessionTip(program, fatigue(64.9)), program.mild);
      expect(beginnerNextSessionTip(program, fatigue(65)), program.high);
      expect(beginnerProgramFor(program.weeklyExercises.values.first)?.id,
          program.id);
    }
  });

  test('수행 근거가 없으면 피로 점수만으로 증량을 안내하지 않는다', () {
    for (final rec in [
      null,
      fatigue(10, evidence: false),
      const DeloadRecommendation.none()
    ]) {
      expect(
          beginnerNextSessionTip(programs.first, rec), contains('현재 기준을 유지'));
    }
    const noData = DeloadRecommendation(
      shouldDeload: false,
      totalScore: 10,
      signals: [
        FatigueSignal(
            type: FatigueSignalType.rpeFatigue,
            score: 0,
            weight: 0.35,
            reason: '어떤 언어로 표현해도 자료 없음',
            hasData: false)
      ],
      reductionRatio: 1,
      cycleSessions: 0,
      summary: '',
    );
    expect(
        beginnerNextSessionTip(programs.first, noData), contains('현재 기준을 유지'));
  });

  testWidgets('재시작한 활성 디로드는 빈 신호여도 고피로 안내를 유지한다', (tester) async {
    await tester.pumpWidget(shell(BeginnerNextSessionCard(
      program: programs.first,
      recommendation: recommendation,
      isDeloadActive: true,
    )));
    expect(find.text(programs.first.high), findsOneWidget);
    expect(find.textContaining('기록을 쌓으며'), findsNothing);
  });

  testWidgets('자료 없는 일반 예고는 증량을 권하지 않는다', (tester) async {
    await tester.pumpWidget(shell(const DeloadPredictionCard(
      recommendation: DeloadRecommendation.none(),
    )));
    expect(find.textContaining('증량'), findsNothing);
    expect(find.textContaining('현재 기준을 유지'), findsOneWidget);
  });

  testWidgets('다음 회차 카드는 목표와 수동 선택 안내를 표시한다', (tester) async {
    await tester.pumpWidget(shell(BeginnerNextSessionCard(
      program: programs.first,
      recommendation: fatigue(55),
    )));
    expect(find.text(programs.first.mild), findsOneWidget);
    expect(find.textContaining('직접 선택하세요'), findsOneWidget);
    expect(find.textContaining('다음 회차 팁'), findsOneWidget);
  });

  testWidgets('추천은 수락 전임을 알리고 두 선택을 제공한다', (tester) async {
    var accepted = 0;
    var skipped = 0;
    await tester.pumpWidget(shell(DeloadBannerWidget(
      recommendation: recommendation,
      onAccept: () => accepted++,
      onSkip: () => skipped++,
    )));
    expect(find.textContaining('아직 적용하지 않았습니다'), findsOneWidget);
    expect(find.text('이번 회차 디로드'), findsNothing);
    await tester.tap(find.text('이번 회차만 가볍게'));
    await tester.tap(find.text('계획대로'));
    expect(accepted, 1);
    expect(skipped, 1);
  });

  testWidgets('적용 상태는 진행 전 취소할 수 있다', (tester) async {
    var cancelled = false;
    await tester.pumpWidget(shell(DeloadBannerWidget(
      recommendation: recommendation,
      isActive: true,
      onSkip: () => cancelled = true,
    )));
    expect(find.text('이번 회차 디로드'), findsOneWidget);
    expect(find.text('이번 회차만 가볍게'), findsNothing);
    await tester.tap(find.text('취소하고 계획대로'));
    expect(cancelled, isTrue);
  });

  testWidgets('진행 후에는 디로드 변경 버튼을 숨긴다', (tester) async {
    await tester.pumpWidget(shell(const DeloadBannerWidget(
      recommendation: recommendation,
      isActive: true,
      canChange: false,
    )));
    expect(find.byType(OutlinedButton), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.textContaining('변경할 수 없습니다'), findsOneWidget);
  });

  testWidgets('예고는 높은 피로도여도 자동 적용을 주장하지 않는다', (tester) async {
    await tester.pumpWidget(shell(DeloadPredictionCard(
      recommendation: fatigue(80),
    )));
    expect(find.textContaining('자동 적용되지 않습니다'), findsNothing);
    await tapVisible(tester, find.text('상세'));
    expect(find.textContaining('자동 적용되었습니다'), findsNothing);
    expect(find.textContaining('자동 적용되지 않습니다'), findsOneWidget);
  });

  testWidgets('관측 자료가 없는 점수는 피로도와 양호 상태로 표시하지 않는다', (tester) async {
    for (final rec in [
      fatigue(10, evidence: false),
      fatigue(80, evidence: false),
      const DeloadRecommendation(
          shouldDeload: false,
          totalScore: 10,
          signals: [
            FatigueSignal(
                type: FatigueSignalType.rpeFatigue,
                score: 0,
                weight: .35,
                reason: '자료 없음',
                hasData: false)
          ],
          reductionRatio: 1,
          cycleSessions: 0,
          summary: ''),
    ]) {
      await tester.pumpWidget(shell(DeloadPredictionCard(recommendation: rec)));
      expect(find.byType(AppCard), findsOneWidget);
      expect(find.text('평가 대기'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.textContaining('/ 100'), findsNothing);
      expect(find.text('양호'), findsNothing);
      expect(find.text('회복 권장'), findsNothing);
    }
  });

  testWidgets('기존 피로도 상태의 점수 경계를 유지한다', (tester) async {
    for (final entry
        in {39.9: '양호', 40.0: '피로 누적 중', 55.0: '주의', 65.0: '회복 권장'}.entries) {
      await tester.pumpWidget(
          shell(DeloadPredictionCard(recommendation: fatigue(entry.key))));
      expect(find.text(entry.value), findsOneWidget);
      expect(
          tester
              .widget<LinearProgressIndicator>(
                  find.byKey(const ValueKey('fatigue-gauge')))
              .value,
          closeTo(entry.key / 100, .00001));
    }
  });

  testWidgets('경계 바로 아래 점수는 반올림으로 회복 기준을 넘지 않는다', (tester) async {
    await tester.pumpWidget(
        shell(DeloadPredictionCard(recommendation: fatigue(64.99))));
    expect(find.text('64.9 / 100점'), findsOneWidget);
    expect(find.text('주의'), findsOneWidget);
    expect(find.text('디로드 기준: 65점'), findsOneWidget);
  });

  testWidgets('전체와 이번 루틴을 바꿔도 유산소는 동일하고 강도 보완 시 즉시 갱신한다', (tester) async {
    tester.view.physicalSize = const Size(320, 1300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final date = progressDate(DateTime.now());
    double? rpe;
    final container = ProviderContainer(overrides: [
      overallStrengthProvider(date).overrideWith((_) async =>
          DeloadRecommendation(
              shouldDeload: false,
              totalScore: 31.2,
              signals: fatigue(31.2).signals,
              reductionRatio: 1,
              cycleSessions: 0,
              summary: '',
              strength: (
                exercises: 13,
                dailySets: [0, 0, 0, 12, 15, 0, 19, 0, 0, 0, 12, 15, 0, 0]
              ))),
      recentCardioProvider(date).overrideWith((_) async => [
            CardioMeasurement(
                key: 'walk', date: date, activity: '걷기', minutes: 45, rpe: rpe),
            CardioMeasurement(
                key: 'jog', date: date, activity: '러닝', minutes: 40, rpe: 6),
          ]),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: shell(FatigueMonitor(session: fatigue(0), finished: false),
            textScale: 1.6)));
    await tester.pumpAndSettle();
    expect(find.text('31.2 / 100점'), findsOneWidget);
    expect(find.text('13종목 · 73세트'), findsOneWidget);
    expect(find.text('부하 240'), findsOneWidget);
    expect(find.textContaining('강도 미입력 45분'), findsOneWidget);
    await tapVisible(tester, find.text('이번 루틴'));
    expect(find.text('0 / 100점'), findsOneWidget);
    expect(find.text('부하 240'), findsOneWidget);
    rpe = 8.7;
    container.invalidate(recentCardioProvider(date));
    await tester.pumpAndSettle();
    expect(find.text('부하 631.5'), findsOneWidget);
    expect(find.text('강도 입력 2/2구간'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('유산소 단독 기록과 미입력 강도를 구분한다', (tester) async {
    tester.view.physicalSize = const Size(320, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final rated in [0, 1]) {
      final rec = DeloadRecommendation.none(
          cardioOnly: true,
          cardio: CardioLoad(
              minutes: 40, load: rated * 120.0, rated: rated, intervals: 2));
      await tester.pumpWidget(
          shell(DeloadPredictionCard(recommendation: rec), textScale: 1.6));
      expect(find.textContaining(rated == 0 ? '강도 미기록' : '부하 120'),
          findsOneWidget);
      expect(find.textContaining('/ 100'), findsNothing);
      expect(find.text('평가 대기'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  for (final scale in [1.3, 1.6]) {
    testWidgets('피로도 카드 19pt·320px·배율 $scale에서 수치와 상세가 맞는다', (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(shell(
          DeloadPredictionCard(recommendation: fatigue(80)),
          textScale: scale));
      expect(find.text('80 / 100점'), findsOneWidget);
      expect(find.text('회복 권장'), findsOneWidget);
      expect(find.text('세부 지표'), findsNothing);
      final gauge = tester.getRect(find.byKey(const ValueKey('fatigue-gauge')));
      final marker = tester
          .getRect(find.byKey(const ValueKey('fatigue-threshold-marker')));
      expect(
          marker.center.dx - gauge.left,
          closeTo(
              gauge.width * DeloadConstants.fatigueScoreThreshold / 100, .01));
      expect(gauge.width, closeTo(256, .01));
      await tapVisible(tester, find.text('상세'));
      expect(find.text('세부 지표'), findsOneWidget);
      await tester.ensureVisible(find.text('최근 3세션 평균 RPE 7.0'));
      await tester.pumpAndSettle();
      expect(find.textContaining('자동 적용되지 않습니다'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('디로드 19pt·320px·배율 $scale에서 선택과 진행 잠금이 유지된다', (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var accepted = 0, skipped = 0;
      await tester.pumpWidget(shell(
          DeloadBannerWidget(
              recommendation: fatigue(80),
              onAccept: () => accepted++,
              onSkip: () => skipped++),
          textScale: scale));
      expect(find.text('선택 전'), findsOneWidget);
      expect(find.textContaining('아직 적용하지 않았습니다'), findsOneWidget);
      expect(find.text('판단 근거'), findsNothing);
      await tapVisible(tester, find.text('이번 회차만 가볍게'));
      await tapVisible(tester, find.text('계획대로'));
      expect(accepted, 1);
      expect(skipped, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(shell(
          DeloadBannerWidget(
              recommendation: recommendation,
              isActive: true,
              onSkip: () => skipped++),
          textScale: scale));
      expect(find.text('적용 중'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      await tapVisible(tester, find.text('취소하고 계획대로'));
      expect(skipped, 2);
      await tester.pumpWidget(shell(
          DeloadBannerWidget(
              recommendation: fatigue(80),
              isActive: true,
              canChange: false,
              onAccept: () => accepted++,
              onSkip: () => skipped++),
          textScale: scale));
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
      expect(find.textContaining('변경할 수 없습니다'), findsOneWidget);
      expect(accepted, 1);
      expect(skipped, 2);
      expect(tester.takeException(), isNull);
    });
  }
}
