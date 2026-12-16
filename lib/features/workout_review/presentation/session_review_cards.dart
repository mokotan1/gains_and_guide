import 'package:flutter/material.dart';

import '../../../core/constants/deload_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../domain/session_review.dart';
import '../domain/session_volume.dart';

/// 자체 스크롤/고정 높이를 두지 않아 홈·저장 기록 어디서든 사용할 수 있다.
class SessionReviewCards extends StatelessWidget {
  final SessionReview review;
  const SessionReviewCards({super.key, required this.review});

  @override
  Widget build(BuildContext context) {
    final unrecorded = review.plannedStrengthSets - review.recordedStrengthSets;
    final strengthEffort = review.effortFor(cardio: false);
    final cardioEffort = review.effortFor(cardio: true);
    final cardioLoad = review.cardioEffortLoad;
    final fatigue = review.fatigueScore;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _card(context, '이번 운동 수행', [
        Text('${review.date} · ${review.goalLabel}',
            style: Theme.of(context).textTheme.bodySmall),
        if (review.isDeloadSession)
          const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('회복 운동 기록 · 일반 운동과 성장 비교 제외')),
        const SizedBox(height: 12),
        Text(review.performanceSummary,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 16),
        Wrap(spacing: 20, runSpacing: 12, children: [
          _metric(context, '${review.successfulStrengthSets}', '성공 세트'),
          _metric(context, '${review.failedStrengthSets}', '미달 세트'),
          _metric(context, '${unrecorded < 0 ? 0 : unrecorded}', '미기록 세트'),
        ]),
        const Divider(height: 28, thickness: 0.5),
        Text(
            '근력 ${review.recordedStrengthSets} / ${review.plannedStrengthSets}세트 기록'),
        const SizedBox(height: 6),
        Text(
            '유산소 ${_number(review.cardioMinutes)}분 기록 · ${_number(review.plannedCardioMinutes)}분 계획'),
        if (review.exercises.isEmpty)
          const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('평가할 운동 기록이 없습니다.')),
      ]),
      _card(context, '운동 강도', [
        Wrap(spacing: 20, runSpacing: 12, children: [
          if (review.plannedStrengthSets > 0)
            _metric(
                context,
                strengthEffort.average?.toStringAsFixed(1) ?? '미기록',
                '근력 세트 강도'),
          if (review.recordedCardioSegments > 0)
            _metric(context, cardioEffort.average?.toStringAsFixed(1) ?? '미기록',
                '유산소 구간 강도'),
          if (review.exercises.isEmpty && review.averageRpe != null)
            _metric(context, review.averageRpe!.toStringAsFixed(1), '기존 통합 평균'),
        ]),
        if (review.exercises.isEmpty && review.averageRpe == null)
          const Text('기록된 강도가 없습니다.'),
        if (review.recordedCardioSegments > 0) ...[
          const SizedBox(height: 8),
          Text(
              '유산소 ${review.recordedCardioSegments}구간 중 ${cardioEffort.samples}구간 강도 입력'),
          if (cardioLoad != null)
            Text('유산소 부하 ${_number(cardioLoad)} · 실제 시간(분) × 강도'),
        ],
        const SizedBox(height: 6),
        const Text('직접 기록한 강도의 평균입니다. 강도 미기록 세트는 표본에서 제외합니다.',
            style: TextStyle(fontSize: 12, color: Colors.black54)),
        const Divider(height: 28, thickness: 0.5),
        if (review.isDeloadSession)
          const Text('회복 운동 회차 · 일반 피로도 재판정 제외')
        else if (review.hasTrainingData && fatigue != null && fatigue.isFinite)
          _fatigueGauge(context, fatigue.clamp(0.0, 100.0))
        else
          const Text('피로도 판정 보류 · 비교할 일반 운동 자료가 부족합니다.'),
      ]),
      _card(context, '운동별 수행 비교', [
        if (review.exercises.isEmpty) const Text('비교할 운동이 없습니다.'),
        for (var i = 0; i < review.exercises.length; i++) ...[
          if (i > 0) const Divider(height: 28, thickness: 0.5),
          _exercise(context, review.exercises[i]),
        ],
      ]),
    ]);
  }

  Widget _fatigueGauge(BuildContext context, double score) {
    const threshold = DeloadConstants.fatigueScoreThreshold;
    const fraction = threshold / 100;
    final value = _number((score * 10).floor() / 10);
    final label = '디로드 기준 ${_number(threshold)}점';
    final color = score >= threshold ? AppTheme.primary : AppTheme.teal;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('피로도 $value / 100',
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(fontWeight: FontWeight.w700, color: color)),
        const SizedBox(height: 8),
        LayoutBuilder(builder: (context, constraints) {
          final width = constraints.maxWidth;
          return Stack(
            alignment: Alignment.centerLeft,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  key: const ValueKey('review-fatigue-gauge'),
                  value: score / 100,
                  minHeight: 12,
                  backgroundColor: AppTheme.line,
                  color: color,
                  semanticsLabel: '피로도',
                  semanticsValue: '$value점, 100점 만점, $label',
                ),
              ),
              const SizedBox(height: 24),
              Positioned(
                left: width * fraction - 2.5,
                child: Container(
                  key: const ValueKey('review-deload-marker'),
                  width: 5,
                  height: 24,
                  decoration: BoxDecoration(
                    color: AppTheme.primary,
                    borderRadius: BorderRadius.circular(3),
                    border: Border.all(color: Colors.white),
                  ),
                ),
              ),
            ],
          );
        }),
        FractionallySizedBox(
          alignment: Alignment.centerRight,
          widthFactor: 2 * (1 - fraction),
          child: Text(label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppTheme.primary, fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }

  Widget _exercise(BuildContext context, ExerciseReview exercise) {
    final comparable =
        exercise.previousValue != null && exercise.comparisonValue != null;
    final unit = switch (exercise.targetUnit) {
      'seconds' => '초',
      'minutes' => '분',
      _ => '회',
    };
    final assisted = strengthVolumeKind(exercise.name,
            isBodyweight: exercise.isBodyweight, unit: exercise.targetUnit) ==
        StrengthVolumeKind.assisted;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(exercise.name,
          style: Theme.of(context)
              .textTheme
              .titleSmall
              ?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      Text(exercise.isCardio
          ? '${_number(exercise.cardioMinutes)}분 기록'
          : '${exercise.successfulSets}세트 성공 · ${exercise.failedSets}세트 미달 · ${exercise.plannedSets - exercise.recordedSets}세트 미기록'),
      if (exercise.recordedSets > 0)
        Text(exercise.averageRpe == null
            ? '체감 강도 미기록'
            : '체감 강도 ${exercise.averageRpe!.toStringAsFixed(1)} · ${exercise.rpeSampleCount}/${exercise.recordedSets}${exercise.isCardio ? '구간' : '세트'}'),
      if (!exercise.isCardio)
        Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(exercise.externalVolume == null
                ? '${assisted ? '보조 수행 ' : exercise.isBodyweight ? '맨몸 ' : ''}${exercise.totalReps}$unit 기록'
                : '${exercise.totalReps}회 기록 · 외부중량 합계 ${_number(exercise.externalVolume ?? 0)} kg·회')),
      if (exercise.setDetails?.isNotEmpty ?? false)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(exercise.isCardio ? '구간별 강도' : '세트별 강도'),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final set in exercise.setDetails!)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text('${set.number}${exercise.isCardio ? '구간' : '세트'} · '
                    '${set.actual}$unit · 강도 ${set.intensity ?? '미기록'}'),
              ),
          ],
        ),
      const SizedBox(height: 8),
      if (comparable) ...[
        Text('${exercise.previousDate} → 이번 운동',
            style: const TextStyle(fontSize: 12, color: Colors.black54)),
        const SizedBox(height: 4),
        Text(
            '${_number(exercise.previousValue!)} → ${_number(exercise.comparisonValue!)} ${exercise.comparisonUnit}',
            style: const TextStyle(
                color: AppTheme.primaryBlue, fontWeight: FontWeight.w700)),
      ],
      Text(exercise.comparisonNote,
          style: const TextStyle(fontSize: 12, color: Colors.black54)),
    ]);
  }

  Widget _metric(BuildContext context, String value, String label) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  color: AppTheme.primaryBlue, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(label)
        ],
      );

  Widget _card(BuildContext context, String title, List<Widget> children) =>
      Card(
        color: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        margin: const EdgeInsets.only(bottom: 12),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFFE5E7EB))),
        child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Colors.black87, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                ...children,
              ],
            )),
      );
  static String _number(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toStringAsFixed(1);
}
