import 'package:flutter/material.dart';
import '../../../core/domain/models/deload_recommendation.dart';
import '../../../core/domain/models/fatigue_signal.dart';
import '../../../core/presentation/app_card.dart';
import 'cardio_load_summary.dart';

/// 이번 회차의 디로드 제안 또는 사용자가 선택한 적용 상태.
class DeloadBannerWidget extends StatelessWidget {
  final DeloadRecommendation recommendation;
  final bool isActive;
  final bool canChange;
  final VoidCallback? onAccept;
  final VoidCallback? onSkip;

  const DeloadBannerWidget({
    super.key,
    required this.recommendation,
    this.isActive = false,
    this.canChange = true,
    this.onAccept,
    this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    if (!recommendation.shouldDeload) return const SizedBox.shrink();
    final ratio = (recommendation.reductionRatio * 100).toStringAsFixed(0);
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      title: isActive ? '이번 회차 디로드' : '이번 회차는 가볍게 해볼까요?',
      trailing: AppStatusChip(isActive ? '적용 중' : '선택 전',
          tone: AppStatusTone.warning),
      footer: canChange
          ? Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (!isActive)
                  FilledButton(
                    onPressed: onAccept,
                    child: const Text('이번 회차만 가볍게'),
                  ),
                OutlinedButton(
                  onPressed: onSkip,
                  child: Text(isActive ? '취소하고 계획대로' : '계획대로'),
                ),
              ],
            )
          : const Text('세트 진행 후에는 이번 회차의 디로드 선택을 변경할 수 없습니다.'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(isActive
              ? '이번 회차만 기존의 약 $ratio%로 낮췄습니다. 다음 회차의 기본 계획은 유지합니다.'
              : '이번 회차를 기존의 약 $ratio%로 낮추는 선택입니다. 아직 적용하지 않았습니다.'),
          const SizedBox(height: 12),
          if (recommendation.hasTrainingData)
            _buildScoreBar(context)
          else
            Text('수행 기록이 부족해 피로도 점수를 표시하지 않습니다.',
                style: Theme.of(context).textTheme.bodySmall),
          if (recommendation.cardio case final cardio?) ...[
            const Divider(height: 24),
            CardioLoadSummary(cardio),
          ],
          const SizedBox(height: 12),
          ExpansionTile(
            key: const ValueKey('deload-banner-details'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: Text('상세', style: Theme.of(context).textTheme.titleSmall),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(isActive
                      ? '이번 회차만 중량 운동의 세트별 무게, 맨몸 운동의 횟수, 유산소의 시간을 기존의 약 $ratio%로 낮췄습니다. 다음 회차의 기본 계획은 유지합니다.'
                      : '피로 신호를 바탕으로 중량 운동의 세트별 무게, 맨몸 운동의 횟수, 유산소의 시간을 이번 회차만 기존의 약 $ratio%로 낮추는 선택을 제안합니다. 아직 적용하지 않았습니다.'),
                  if (recommendation.signals.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _buildSignalSummary(context),
                  ] else if (recommendation.restoredScore &&
                      recommendation.summary.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(recommendation.summary),
                  ],
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSignalSummary(BuildContext context) {
    final sorted = List<FatigueSignal>.from(recommendation.signals)
      ..sort((a, b) => b.weightedScore.compareTo(a.weightedScore));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('판단 근거', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 12),
        for (final signal in sorted.where((s) => s.score > 0).take(3))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(_iconForType(signal.type),
                        size: 20, color: Theme.of(context).colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(child: Text(signal.reason)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                    signal.hasData
                        ? '${signal.weightedScore.toStringAsFixed(0)}점'
                        : '자료 없음',
                    style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildScoreBar(BuildContext context) {
    final pct = (recommendation.totalScore / 100).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(recommendation.restoredScore ? '선택 당시 근력 피로도' : '근력 피로도',
                style: Theme.of(context).textTheme.bodySmall),
            Text('${recommendation.scoreLabel} / 100',
                style: Theme.of(context).textTheme.titleLarge),
          ],
        ),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: pct,
            semanticsLabel: '근력 피로도',
            semanticsValue: '${recommendation.scoreLabel}점, 100점 만점',
            backgroundColor:
                Theme.of(context).colorScheme.surfaceContainerHighest,
            color: Theme.of(context).colorScheme.tertiary,
            minHeight: 12,
          ),
        ),
      ],
    );
  }

  IconData _iconForType(FatigueSignalType type) {
    switch (type) {
      case FatigueSignalType.rpeFatigue:
        return Icons.whatshot;
      case FatigueSignalType.plateau:
        return Icons.trending_flat;
      case FatigueSignalType.timeBased:
        return Icons.calendar_today;
      case FatigueSignalType.failureRate:
        return Icons.warning_amber;
    }
  }
}
