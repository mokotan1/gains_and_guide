import 'package:flutter/material.dart';
import '../../../core/constants/deload_constants.dart';
import '../../../core/domain/models/deload_recommendation.dart';
import '../../../core/domain/models/fatigue_signal.dart';
import '../../../core/presentation/app_card.dart';
import 'cardio_load_summary.dart';
import 'fatigue_charts.dart';

/// 근력 피로도와 최근 유산소 부하를 구분해 보여준다.
class DeloadPredictionCard extends StatelessWidget {
  final DeloadRecommendation recommendation;

  final bool overall;
  final ValueChanged<bool>? onScope;
  const DeloadPredictionCard(
      {super.key,
      required this.recommendation,
      this.overall = false,
      this.onScope});

  @override
  Widget build(BuildContext context) {
    if (!recommendation.hasTrainingData) {
      final cardio = recommendation.cardio;
      return AppCard(
        margin: const EdgeInsets.only(bottom: 12),
        title: '피로도 모니터',
        trailing: AppStatusChip(recommendation.cardioOnly ? '유산소' : '평가 대기'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!recommendation.cardioOnly)
              const Text(
                  '현재 기준을 유지하세요. 최근 ${DeloadConstants.strengthWindowDays}일의 해당 근력 운동 기록이 쌓이면 피로도를 표시합니다.')
            else if (cardio == null)
              const Text(
                  '최근 ${DeloadConstants.cardioWindowDays}일 동안 기록한 유산소 운동이 없습니다.'),
            if (cardio != null) ...[
              if (!recommendation.cardioOnly) const Divider(height: 24),
              CardioLoadSummary(cardio),
            ],
          ],
        ),
      );
    }
    final status = _FatigueStatus.from(recommendation.totalScore);
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      title: '피로도 모니터',
      trailing: AppStatusChip(status.label,
          tone: status.label == '양호'
              ? AppStatusTone.success
              : status.label == '회복 권장'
                  ? AppStatusTone.danger
                  : AppStatusTone.warning),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (onScope != null) ...[
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                  textStyle: Theme.of(context).textTheme.labelMedium,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  side: BorderSide(
                      color: Theme.of(context).colorScheme.outlineVariant),
                  selectedForegroundColor:
                      Theme.of(context).colorScheme.onSecondary,
                  selectedBackgroundColor:
                      Theme.of(context).colorScheme.secondary),
              segments: const [
                ButtonSegment(value: false, label: Text('전체 종목')),
                ButtonSegment(value: true, label: Text('이번 루틴'))
              ],
              selected: {!overall},
              onSelectionChanged: (value) => onScope!(value.single),
            ),
            const SizedBox(height: 14),
          ],
          StrengthChart(recommendation,
              color: status.label == '양호'
                  ? Theme.of(context).colorScheme.secondary
                  : status.color),
          if (recommendation.cardio case final cardio?) ...[
            const Divider(height: 24),
            CardioLoadSummary(cardio),
          ],
          const SizedBox(height: 12),
          ExpansionTile(
            key: const ValueKey('fatigue-prediction-details'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: Text('상세', style: Theme.of(context).textTheme.titleSmall),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(status.prediction),
                  const SizedBox(height: 8),
                  Text(
                      '${recommendation.restDays == 0 ? "오늘 기록 포함" : "마지막 기록 ${recommendation.restDays}일 전"} · '
                      '최근 ${DeloadConstants.strengthWindowDays}일간 ${overall ? "전체 근력 운동" : "이번 루틴과 같은 종목"}의 실제 세트를 사용합니다. '
                      '운동 후 ${DeloadConstants.fullWeightDays}일이 지나면 점수가 점차 낮아집니다.',
                      style: Theme.of(context).textTheme.bodySmall),
                  if (overall)
                    const Text('전체 점수는 참고용입니다. 디로드 제안은 이번 루틴에 포함된 종목으로 판단해요.'),
                  const SizedBox(height: 8),
                  Text(
                      '체감 강도는 종목별 최근 ${DeloadConstants.rpeLookbackSessions}회, 실패율은 최근 운동일 ${DeloadConstants.failureLookbackSessions}일을 봅니다. 중량은 같은 종목의 하루 최고 성공 중량을 비교해 정체·하락 점수가 가장 높은 한 종목을 반영해요.',
                      style: Theme.of(context).textTheme.bodySmall),
                  if (recommendation.signals.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    _buildSignalBreakdown(context),
                  ],
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSignalBreakdown(BuildContext context) {
    final sorted = List<FatigueSignal>.from(recommendation.signals)
      ..sort((a, b) => b.weightedScore.compareTo(a.weightedScore));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('세부 지표', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 12),
        for (final signal in sorted) _buildSignalRow(context, signal),
      ],
    );
  }

  Widget _buildSignalRow(BuildContext context, FatigueSignal signal) {
    final barPct = (signal.score / 100).clamp(0.0, 1.0);
    final color = signal.score >= 60
        ? Colors.red.shade400
        : signal.score >= 30
            ? Colors.orange.shade400
            : Colors.green.shade400;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(_iconForType(signal.type), size: 20, color: color),
              const SizedBox(width: 8),
              Expanded(child: Text(_labelForType(signal.type))),
            ],
          ),
          const SizedBox(height: 4),
          Text(
              signal.hasData
                  ? '${signal.score.toStringAsFixed(0)}점 · 반영 비중 ${(signal.weight * 100).toStringAsFixed(2).replaceFirst(RegExp(r"\.00$"), "")}%'
                  : '자료 없음',
              style: Theme.of(context).textTheme.bodySmall),
          if (signal.hasData) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: barPct,
              backgroundColor:
                  Theme.of(context).colorScheme.surfaceContainerHighest,
              color: color,
              minHeight: 6,
            ),
          ],
          const SizedBox(height: 8),
          Text(signal.reason, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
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

  String _labelForType(FatigueSignalType type) {
    switch (type) {
      case FatigueSignalType.rpeFatigue:
        return 'RPE 피로';
      case FatigueSignalType.plateau:
        return '정체/퇴보';
      case FatigueSignalType.timeBased:
        return '주기';
      case FatigueSignalType.failureRate:
        return '실패율';
    }
  }
}

/// 피로도 점수 구간별 상태 정의
class _FatigueStatus {
  final String label;
  final String prediction;
  final Color color;
  final IconData icon;

  const _FatigueStatus({
    required this.label,
    required this.prediction,
    required this.color,
    required this.icon,
  });

  factory _FatigueStatus.from(double score) {
    if (score >= DeloadConstants.fatigueScoreThreshold) {
      return _FatigueStatus(
        label: '회복 권장',
        prediction: '피로 신호가 높습니다. 다음 운동에서 가볍게 진행할지 선택할 수 있습니다. '
            '디로드는 자동 적용되지 않습니다.',
        color: Colors.red.shade600,
        icon: Icons.warning_rounded,
      );
    } else if (score >= 55) {
      return _FatigueStatus(
        label: '주의',
        prediction: '피로가 계속 쌓이면 다음 운동에서 디로드를 제안할 수 있습니다. '
            '수면과 영양에 신경 쓰고, 무리하지 마세요.',
        color: Colors.orange.shade700,
        icon: Icons.trending_up,
      );
    } else if (score >= 40) {
      return _FatigueStatus(
        label: '피로 누적 중',
        prediction: '피로가 쌓이고 있지만 아직 디로드는 불필요합니다. '
            '현재 루틴을 유지하되, 컨디션 변화를 주시하세요.',
        color: Colors.amber.shade700,
        icon: Icons.remove_circle_outline,
      );
    } else {
      return _FatigueStatus(
        label: '양호',
        prediction: '현재 피로 신호가 낮습니다. 기록이 부족하면 현재 기준을 유지하며 '
            '수행과 RPE를 쌓으세요. 다음 회차의 목표는 직접 선택합니다.',
        color: Colors.green.shade600,
        icon: Icons.check_circle_outline,
      );
    }
  }
}
