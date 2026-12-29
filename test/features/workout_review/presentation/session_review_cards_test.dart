import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/constants/deload_constants.dart';
import 'package:gains_and_guide/core/domain/models/deload_recommendation.dart';
import 'package:gains_and_guide/core/domain/models/fatigue_signal.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review_generator.dart';
import 'package:gains_and_guide/features/workout_review/presentation/session_review_cards.dart';

void main() {
  testWidgets('운동 강도 카드에서 피로도만 변하고 디로드 기준선은 고정된다', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final base =
        SessionReviewGenerator.generate(date: '2026-12-04', exercises: []);
    final gauge = find.byKey(const ValueKey('review-fatigue-gauge'));
    final marker = find.byKey(const ValueKey('review-deload-marker'));
    for (final score in [0.0, 35.0, 64.99, 65.0, 86.0, 100.0, null]) {
      final review = SessionReview.fromJson({
        ...base.toJson(),
        'hasTrainingData': true,
        'fatigueScore': score ?? 35.0,
        'isDeloadSession': score == null,
      });
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
              body: SingleChildScrollView(
                  child: SessionReviewCards(review: review))),
        ),
      ));
      expect(tester.takeException(), isNull);
      if (score == null) {
        expect(gauge, findsNothing);
        expect(marker, findsNothing);
        expect(find.textContaining('재판정 제외'), findsOneWidget);
        continue;
      }
      final bar = tester.getRect(gauge);
      final line = tester.getRect(marker);
      expect(
          line.center.dx - bar.left,
          closeTo(
              bar.width * DeloadConstants.fatigueScoreThreshold / 100, .01));
      expect(line.height, greaterThan(bar.height));
      final progress = tester.widget<LinearProgressIndicator>(gauge);
      expect(progress.value, closeTo(score / 100, .00001));
      expect(progress.color, score >= 65 ? AppTheme.copper : AppTheme.success);
      expect(find.text('디로드 기준 65점'), findsOneWidget);
      if (score == 64.99) expect(find.text('피로도 64.9 / 100'), findsOneWidget);
    }
  });

  testWidgets('기존 피로도 숫자와 사실 요약을 표시하고 내부 구현 문구는 숨긴다', (tester) async {
    const fatigue = DeloadRecommendation(
        shouldDeload: false,
        totalScore: 42,
        signals: [
          FatigueSignal(
              type: FatigueSignalType.rpeFatigue,
              score: 50,
              weight: 0.35,
              reason: '관측')
        ],
        reductionRatio: 1,
        cycleSessions: 0,
        summary: '');
    final exercise =
        Exercise.initial(id: 's', name: '스쿼트', sets: 1, reps: 5, weight: 60)
            .copyWith(setStatus: [true], setRpe: [10]);
    final review = SessionReviewGenerator.generate(
        date: '2026-12-04', exercises: [exercise], fatigue: fatigue);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
      child: SessionReviewCards(review: review),
    ))));
    expect(find.text('피로도 42 / 100'), findsOneWidget);
    expect(find.text('계획한 모든 세트를 기록하고 성공했습니다.'), findsOneWidget);
    expect(find.textContaining('RPE 10도'), findsNothing);
    expect(find.textContaining('표본에서 제외'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('320px와 큰 글자에서도 긴 운동명을 줄바꿈해 이번 운동 카드만 표시한다', (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final exercise = Exercise.initial(
            id: 'long',
            name: '아주 긴 운동 이름을 가진 덤벨과 바벨을 활용하는 운동 기록 비교',
            sets: 3,
            reps: 10,
            weight: 10)
        .copyWith(setStatus: [true, false, false]);
    final review = SessionReviewGenerator.generate(
        date: '2026-12-04', exercises: [exercise]);
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
              body: SingleChildScrollView(
                  child: SessionReviewCards(review: review))),
        )));
    expect(find.text('이번 운동 수행'), findsOneWidget);
    expect(find.text('미기록'), findsOneWidget);
    expect(find.textContaining('피로도 판정 보류'), findsOneWidget);
    expect(find.byKey(const ValueKey('review-fatigue-gauge')), findsNothing);
    expect(find.textContaining('다음 회차'), findsNothing);
    expect(find.textContaining('추천'), findsNothing);
    await tester.drag(
        find.byType(SingleChildScrollView), const Offset(0, -1000));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('빈 세션은 데이터 부족을 표시하고 점수를 만들지 않는다', (tester) async {
    final review =
        SessionReviewGenerator.generate(date: '2026-12-04', exercises: []);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
      child: SessionReviewCards(review: review),
    ))));
    expect(find.text('평가할 운동 기록이 없습니다.'), findsOneWidget);
    expect(find.text('기록된 강도가 없습니다.'), findsOneWidget);
    expect(find.textContaining('점수'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
