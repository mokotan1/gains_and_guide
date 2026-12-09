import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/domain/models/deload_recommendation.dart';
import 'package:gains_and_guide/core/domain/models/fatigue_signal.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review_generator.dart';

Exercise strength(
        {String id = 's',
        String name = '스쿼트',
        List<bool> status = const [true, true],
        List<bool> failed = const [false, false],
        bool bodyweight = false}) =>
    Exercise.initial(
            id: id,
            name: name,
            sets: 2,
            reps: 5,
            weight: 60,
            isBodyweight: bodyweight)
        .copyWith(setStatus: status, setFailed: failed, setRpe: [10, null]);
List<Map<String, dynamic>> history(
        {String date = '2026-12-01',
        int reps = 5,
        int? failed = 0,
        int deload = 0}) =>
    [
      for (int i = 1; i <= 2; i++)
        {
          'name': '스쿼트',
          'date': date,
          'sets': i,
          'reps': reps,
          'weight': 50.0,
          'is_failed': failed,
          'is_deload': deload
        },
    ];

void main() {
  test('근력과 유산소 강도를 분리하고 실제 유산소 시간만 부하에 반영한다', () {
    final review = SessionReviewGenerator.generate(
      date: '2026-12-04',
      exercises: [
        strength().copyWith(setRpe: [8, null]),
        Exercise.initial(
          id: 'walk',
          name: '걷기',
          sets: 3,
          reps: 15,
          weight: 0,
          isCardio: true,
        ).copyWith(
          setStatus: [true, true, true],
          setActualReps: [10, 40, 20],
          setRpe: [6, 6, null],
        ),
      ],
    );
    final restored = SessionReview.fromJson(Map<String, dynamic>.from(
        jsonDecode(jsonEncode(review.toJson())) as Map));
    expect(restored.effortFor(cardio: false), (samples: 1, average: 8.0));
    expect(restored.effortFor(cardio: true), (samples: 2, average: 6.0));
    expect(restored.recordedCardioSegments, 3);
    expect(restored.cardioMinutes, 70);
    expect(restored.cardioEffortLoad, 300);

    final old = review.toJson();
    for (final exercise in old['exercises'] as List<Map<String, dynamic>>) {
      exercise.remove('cardioEffortLoad');
    }
    final legacy = SessionReview.fromJson(old);
    expect(legacy.effortFor(cardio: true), (samples: 2, average: 6.0));
    expect(legacy.cardioEffortLoad, isNull);
  });

  test('사실 요약은 성공·미달·미기록·유산소만·기록없음을 구분한다', () {
    String summary(List<Exercise> exercises) => SessionReviewGenerator.generate(
            date: '2026-12-04', exercises: exercises)
        .performanceSummary;
    expect(summary([strength()]), '계획한 모든 세트를 기록하고 성공했습니다.');
    expect(
        summary([
          strength(failed: [true, false])
        ]),
        contains('미달 1세트'));
    expect(
        summary([
          strength(status: [true, false])
        ]),
        contains('일부 세트'));
    expect(
        summary([
          strength(status: [false, false])
        ]),
        '저장된 수행 기록이 없습니다.');
    final cardio = Exercise.initial(
            id: 'c', name: '걷기', sets: 1, reps: 18, weight: 0, isCardio: true)
        .copyWith(setStatus: [true]);
    expect(summary([cardio]), '유산소 18분을 기록했습니다.');
  });

  test('동일 카탈로그의 한국어와 영어 기록은 같은 운동으로 비교한다', () {
    final exercise = strength(name: '플랫 벤치 프레스');
    final previous = history()
        .map((row) => {...row, 'name': 'Barbell Bench Press - Medium Grip'})
        .toList();
    final result = SessionReviewGenerator.generate(
            date: '2026-12-04',
            exercises: [exercise],
            previousHistory: previous)
        .exercises
        .single;
    expect(result.previousValue, 500);
    expect(result.comparisonValue, 600);
  });

  test('같은 종목 별칭이 한 날짜에 섞이면 비교를 보류한다', () {
    final previous = history();
    previous[0]['name'] = '플랫 벤치 프레스';
    previous[1]['name'] = 'Barbell Bench Press - Medium Grip';
    final result = SessionReviewGenerator.generate(
            date: '2026-12-04',
            exercises: [strength(name: '플랫 벤치 프레스')],
            previousHistory: previous)
        .exercises
        .single;
    expect(result.previousValue, isNull);
    expect(result.comparisonNote, contains('여러 이름'));
  });

  test('회복 여부가 없는 과거 유산소는 시간을 성장 비교로 만들지 않는다', () {
    final cardio = Exercise.initial(
            id: 'c', name: '걷기', sets: 1, reps: 18, weight: 0, isCardio: true)
        .copyWith(setStatus: [true]);
    final result =
        SessionReviewGenerator.generate(date: '2026-12-04', exercises: [
      cardio
    ], previousHistory: [
      {'cardio_name': '걷기', 'date': '2026-12-03', 'duration_minutes': 30.0},
    ]).exercises.single;
    expect(result.cardioMinutes, 18);
    expect(result.previousValue, isNull);
    expect(result.comparisonNote, contains('회복 운동 여부가 없어'));
    expect(result.comparisonNote, contains('이번 기록 시간만'));
  });

  test('RPE10 성공과 명시적 실패 및 미기록을 분리한다', () {
    final review =
        SessionReviewGenerator.generate(date: '2026-12-04', exercises: [
      strength(),
      strength(
          id: 'partial',
          name: '벤치',
          status: [true, false],
          failed: [true, false]),
    ]);
    expect(review.plannedStrengthSets, 4);
    expect(review.recordedStrengthSets, 3);
    expect(review.successfulStrengthSets, 2);
    expect(review.failedStrengthSets, 1);
    expect(review.rpeSampleCount, 2);
    expect(review.averageRpe, 10);
  });

  test('맨몸은 외부중량 합계에서 제외하고 유산소는 분으로 집계한다', () {
    final cardio = Exercise.initial(
            id: 'c', name: '걷기', sets: 2, reps: 20, weight: 0, isCardio: true)
        .copyWith(setStatus: [true, false], setReps: [15, 20]);
    final review =
        SessionReviewGenerator.generate(date: '2026-12-04', exercises: [
      strength(bodyweight: true),
      cardio,
    ]);
    expect(review.exercises.first.externalVolume, isNull);
    expect(review.exercises.first.totalReps, 10);
    expect(review.cardioMinutes, 15);
    expect(review.plannedCardioMinutes, 35);
    expect(review.recordedStrengthSets, 2);
  });

  test('자료가 없는 피로도와 RPE는 0점으로 채우지 않는다', () {
    final review = SessionReviewGenerator.generate(
        date: '2026-12-04',
        exercises: [],
        fatigue: const DeloadRecommendation.none());
    expect(review.averageRpe, isNull);
    expect(review.fatigueScore, isNull);
    expect(review.hasTrainingData, false);
    expect(review.exercises, isEmpty);
  });

  test('계획은 보존하며 수행 합계와 부하는 실제 7분·8회·0회를 사용한다', () {
    final cardio = Exercise.initial(
            id: 'c', name: '걷기', sets: 1, reps: 20, weight: 0, isCardio: true)
        .copyWith(setStatus: [true], setActualReps: [7]);
    final lift =
        Exercise.initial(id: 's', name: '덤벨 로우', sets: 2, reps: 10, weight: 22)
            .copyWith(
                setStatus: [true, true],
                setFailed: [true, true],
                setActualReps: [8, 0]);
    final review = SessionReviewGenerator.generate(
        date: '2026-12-04', exercises: [cardio, lift]);
    expect(cardio.setReps, [20]);
    expect(lift.setReps, [10, 10]);
    expect(review.plannedCardioMinutes, 20);
    expect(review.cardioMinutes, 7);
    expect(review.failedStrengthSets, 2);
    expect(review.exercises.last.totalReps, 8);
    expect(review.exercises.last.externalVolume, 176);
  });

  test('직전 수행과의 비교는 계획값 대신 실제 반복수와 시간을 사용한다', () {
    final lift =
        Exercise.initial(id: 's', name: '스쿼트', sets: 2, reps: 10, weight: 22)
            .copyWith(setStatus: [true, true], setActualReps: [8, 8]);
    final cardio = Exercise.initial(
            id: 'c', name: '걷기', sets: 1, reps: 20, weight: 0, isCardio: true)
        .copyWith(setStatus: [true], setActualReps: [7]);
    final review =
        SessionReviewGenerator.generate(date: '2026-12-04', exercises: [
      lift,
      cardio
    ], previousHistory: [
      ...history(reps: 8)
          .map((row) => {...row, 'weight': 20.0, 'is_bodyweight': 0}),
      {
        'cardio_name': '걷기',
        'date': '2026-12-01',
        'duration_minutes': 5.0,
        'is_deload': 0
      },
    ]);
    expect(review.exercises.first.previousValue, 320);
    expect(review.exercises.first.comparisonValue, 352);
    expect(review.exercises.last.previousValue, 5);
    expect(review.exercises.last.comparisonValue, 7);
    expect(review.plannedCardioMinutes, 20);
  });

  test('관측 피로 신호가 있으면 원래 수치를 보존한다', () {
    const fatigue = DeloadRecommendation(
        shouldDeload: false,
        totalScore: 30,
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
    final review = SessionReviewGenerator.generate(
        date: '2026-12-04', exercises: [], fatigue: fatigue);
    expect(review.hasTrainingData, true);
    expect(review.fatigueScore, 30);
  });

  test('이전 일자 중 직전 같은 종목을 비교하고 현재일과 미래는 제외한다', () {
    final review =
        SessionReviewGenerator.generate(date: '2026-12-04', exercises: [
      strength()
    ], previousHistory: [
      ...history(),
      ...history(date: '2026-12-03'),
      ...history(date: '2026-12-04'),
      ...history(date: '2026-12-05')
    ]);
    final result = review.exercises.single;
    expect(result.previousDate, '2026-12-03');
    expect(result.previousValue, 500);
    expect(result.comparisonValue, 600);
    expect(result.comparisonUnit, 'kg·회');
  });

  test('직전 반복기준이 다르면 오래된 일자로 우회 비교하지 않는다', () {
    final result = SessionReviewGenerator.generate(
        date: '2026-12-04',
        exercises: [
          strength()
        ],
        previousHistory: [
          ...history(),
          ...history(date: '2026-12-03', reps: 3)
        ]).exercises.single;
    expect(result.previousDate, '2026-12-03');
    expect(result.previousValue, isNull);
  });

  test('중복 이름·부분 수행·실패·회복운동·과거성공 미상은 숫자비교하지 않는다', () {
    for (final exercises in [
      [strength(), strength(id: 'duplicate')],
      [
        strength(status: [true, false])
      ],
      [
        strength(failed: [true, false])
      ],
    ]) {
      final review = SessionReviewGenerator.generate(
          date: '2026-12-04', exercises: exercises, previousHistory: history());
      expect(
          review.exercises.every((item) => item.previousValue == null), true);
    }
    final deload = SessionReviewGenerator.generate(
        date: '2026-12-04',
        exercises: [strength()],
        previousHistory: history(),
        isDeloadSession: true);
    expect(deload.exercises.single.previousValue, isNull);
    final unknown = SessionReviewGenerator.generate(
        date: '2026-12-04',
        exercises: [strength()],
        previousHistory: history(failed: null));
    expect(unknown.exercises.single.previousValue, isNull);
  });

  test('저장 JSON 왕복은 nullable자료와 운동별 비교를 보존한다', () {
    final review = SessionReviewGenerator.generate(
        date: '2026-12-04',
        exercises: [strength()],
        previousHistory: history());
    final restored = SessionReview.fromJson(
        jsonDecode(jsonEncode(review.toJson())) as Map<String, dynamic>);
    expect(restored.toJson(), review.toJson());
    expect(() => restored.exercises.clear(), throwsUnsupportedError);
    expect(
        () =>
            SessionReviewGenerator.generate(date: '2026-02-30', exercises: []),
        throwsArgumentError);
  });
}
