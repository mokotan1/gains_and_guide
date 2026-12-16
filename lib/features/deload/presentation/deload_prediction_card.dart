import 'package:flutter/material.dart';
import '../../../core/constants/deload_constants.dart';
import '../../../core/domain/models/deload_recommendation.dart';
import '../../../core/domain/models/fatigue_signal.dart';
import '../../../core/presentation/app_card.dart';
import 'cardio_load_summary.dart';

/// 근력 피로도와 최근 유산소 부하를 구분해 보여준다.
class DeloadPredictionCard extends StatelessWidget {
  final DeloadRecommendation recommendation;

  const DeloadPredictionCard({super.key, required this.recommendation});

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
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('근력 피로도', style: Theme.of(context).textTheme.bodySmall),
              Text('${recommendation.scoreLabel} / 100점',
                  style: Theme.of(context).textTheme.titleLarge),
            ],
          ),
          const SizedBox(height: 12),
          _buildGaugeBar(context, status),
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
                      '최근 ${DeloadConstants.strengthWindowDays}일의 같은 종목 기록을 사용합니다. '
                      '운동 후 ${DeloadConstants.fullWeightDays}일이 지나면 점수가 점차 낮아집니다.',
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

  Widget _buildGaugeBar(BuildContext context, _FatigueStatus status) {
    final pct = (recommendation.totalScore / 100).clamp(0.0, 1.0);
    const threshold = DeloadConstants.fatigueScoreThreshold / 100;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(builder: (context, constraints) {
          return Stack(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  key: const ValueKey('fatigue-gauge'),
                  value: pct,
                  semanticsLabel: '근력 피로도',
                  semanticsValue: '${recommendation.scoreLabel}점, 100점 만점',
                  backgroundColor:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                  color: status.color,
                  minHeight: 12,
                ),
              ),
              Positioned(
                key: const ValueKey('fatigue-threshold-marker'),
                left: (threshold * constraints.maxWidth - 1)
                    .clamp(0.0, constraints.maxWidth - 2),
                top: 0,
                bottom: 0,
                child: Container(width: 2, color: Colors.red.shade400),
              ),
            ],
          );
        }),
        const SizedBox(height: 8),
        Text(
            '디로드 기준: ${DeloadConstants.fatigueScoreThreshold.toStringAsFixed(0)}점',
            style: Theme.of(context).textTheme.bodySmall),
      ],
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
