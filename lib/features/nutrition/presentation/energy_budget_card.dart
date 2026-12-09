import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/presentation/app_card.dart';
import '../domain/energy_budget.dart';

final _number = NumberFormat.decimalPattern('ko_KR');

String _kcal(num? value) => value == null ? '—' : _number.format(value.round());

class EnergyBudgetCard extends StatelessWidget {
  const EnergyBudgetCard({
    super.key,
    required this.budget,
    required this.through,
    required this.onEdit,
  });

  final EnergyBudget budget;
  final DateTime through;
  final VoidCallback? onEdit;

  String? _targetEquation() {
    final settings = budget.settings;
    final limit = budget.intakeTargetKcal;
    if (limit == null) return null;
    final fixed = '고정 목표 ${_kcal(settings.fixedTargetKcal)}';
    switch (settings.mode) {
      case IntakeTargetMode.fixed:
        return fixed;
      case IntakeTargetMode.fixedPlusExercise:
        final hasDeviceTotal = budget.deviceTotalSoFarKcal != null;
        final exerciseLabel = hasDeviceTotal ? '앱 기록 운동' : '운동';
        final exercise =
            hasDeviceTotal ? budget.appExtraKcal : budget.exerciseKcal;
        return '$fixed + $exerciseLabel ${_kcal(exercise ?? 0)}'
            ' = 섭취 한도 ${_kcal(limit)}';
      case IntakeTargetMode.expenditureMinusDeficit:
        final burn = budget.totalBurnFullDayKcal;
        if (burn == null) {
          return settings.fixedTargetKcal == null ? null : fixed;
        }
        final burnLabel = budget.isToday && budget.deviceTotalSoFarKcal != null
            ? '총 소모(하루 예상)'
            : '총 소모';
        final estimate =
            '$burnLabel ${_kcal(burn)} − 적자 ${_kcal(settings.deficitKcal)}';
        if ((burn - settings.deficitKcal).round() < limit) {
          final floor =
              budget.bmrFullDayKcal == null ? '최소 0 kcal 적용' : '기초대사량 하한 적용';
          return '$estimate → 섭취 한도 ${_kcal(limit)}\n$floor';
        }
        return '$estimate = 섭취 한도 ${_kcal(limit)}';
    }
  }

  String _strengthDurationLabel(double minutes) {
    final duration = '${_kcal(minutes)}분';
    if (!budget.appStrengthMinutesEstimated) return '타이머 $duration';

    // The daily estimate uses 3 minutes per set, clamped to 10–120 minutes.
    final hasExactSetCount = minutes > 10 && minutes < 120 && minutes % 3 == 0;
    final basis = hasExactSetCount ? '${_kcal(minutes / 3)}세트' : '세트 수';
    return '$basis 기준 $duration 추정';
  }

  List<Widget> _exerciseDetails(TextStyle? style) {
    final strength = budget.appStrengthKcal;
    final cardio = budget.appCardioKcal;
    final minutes = budget.appStrengthMinutes;
    final met = budget.appStrengthMet;
    final split = [
      if (strength != null) '웨이트 ${_kcal(strength)}',
      if (cardio != null) '유산소 ${_kcal(cardio)}',
    ];
    return [
      if (split.isNotEmpty) Text(split.join(' · '), style: style),
      if (minutes != null)
        Text(
          '${_strengthDurationLabel(minutes)}'
          '${met == null ? '' : ' · MET ${met.toStringAsFixed(1)}'}',
          style: style,
        ),
    ];
  }

  List<Widget> _deviceBreakdown(TextTheme textTheme, double deviceTotal) {
    final today = budget.isToday;
    final soFar = budget.totalBurnSoFarKcal;
    final fullDay = budget.totalBurnFullDayKcal;
    final restOfDay = budget.deviceRestOfDayKcal;
    final deviceLabel = today ? '삼성 헬스·지금까지' : '삼성 헬스';
    final detailStyle = textTheme.bodySmall;
    return [
      Text('기기 총소모 ($deviceLabel) ${_kcal(deviceTotal)}'),
      const SizedBox(height: 4),
      Text('+ 앱 기록 운동 ${_kcal(budget.appExtraKcal)}'),
      ..._exerciseDetails(detailStyle),
      const SizedBox(height: 8),
      if (today) ...[
        if (soFar != null) ...[
          Text('= 총 소모(지금까지) ${_kcal(soFar)} kcal',
              style: textTheme.titleMedium),
          Text('자정~${DateFormat('HH:mm').format(through)}', style: detailStyle),
          const SizedBox(height: 8),
        ],
        if (restOfDay != null) Text('+ 남은 시간 기초 소모 ${_kcal(restOfDay)}'),
        if (fullDay != null)
          Text('= 하루 예상 ${_kcal(fullDay)} kcal', style: textTheme.titleMedium),
      ] else if (fullDay != null)
        Text('= 총 소모 ${_kcal(fullDay)} kcal', style: textTheme.titleMedium),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bmr = budget.bmrFullDayKcal;
    final life = budget.lifeActivityKcal;
    final exercise = budget.exerciseKcal;
    final projection = budget.totalBurnFullDayKcal;
    final soFar = budget.totalBurnSoFarKcal;
    final deviceTotal = budget.deviceTotalSoFarKcal;
    final excludedKcal = budget.duplicateExcludedKcal ?? 0;
    final excludedLabels = budget.duplicateExcludedLabels;
    final remaining = budget.remainingKcal;
    final limit = budget.intakeTargetKcal;
    final intake = budget.intakeKcal;
    final equation = _targetEquation();
    final source =
        [budget.bmrSourceLabel, budget.bodyDate].nonNulls.join(' · ');
    final overLimit = remaining != null && remaining < 0;
    final headline = switch (remaining) {
      null => limit == null ? '목표 없음' : '남은 칼로리 확인 불가',
      final int amount =>
        '${overLimit ? '한도 초과' : '남은 칼로리'} ${_kcal(amount.abs())} kcal',
    };

    return AppCard(
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (bmr != null && source.isNotEmpty) Text('기초대사량: $source'),
          if (budget.isPartial) const Text('일부 활동 미반영'),
          TextButton.icon(
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('체성분·목표 수정'),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            headline,
            style: theme.textTheme.headlineSmall
                ?.copyWith(color: overLimit ? theme.colorScheme.error : null),
          ),
          const SizedBox(height: 4),
          Text(
            limit == null
                ? '먹은 칼로리 ${_kcal(intake)} kcal'
                : '섭취 한도 ${_kcal(limit)} · 먹은 칼로리 ${_kcal(intake)}',
          ),
          if (limit != null && limit > 0) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: (intake / limit).clamp(0.0, 1.0),
              color: overLimit ? theme.colorScheme.error : null,
              semanticsLabel: '한도 대비 섭취 열량',
              semanticsValue: '${_kcal(intake)} / ${_kcal(limit)} kcal',
            ),
          ],
          const Divider(height: 24),
          if (deviceTotal != null)
            ..._deviceBreakdown(theme.textTheme, deviceTotal)
          else ...[
            if (bmr == null)
              const Text('체성분을 입력하면 총 소모와 한도를 계산해요')
            else ...[
              Text('기초대사량 ${_kcal(bmr)}'),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('+ 생활 활동 ${_kcal(life)}'),
                  if (life != null && budget.lifeActivityIsBaseline)
                    const AppStatusChip('추정'),
                ],
              ),
            ],
            if (bmr != null || exercise != null) ...[
              const SizedBox(height: 4),
              Text('${bmr == null ? '' : '+ '}운동 ${_kcal(exercise ?? 0)}'),
              ..._exerciseDetails(theme.textTheme.bodySmall),
            ],
            if (projection != null) ...[
              const SizedBox(height: 8),
              Text(
                '${bmr == null ? '' : '= '}'
                '총 소모 ${_kcal(projection)} kcal (하루 예상)',
                style: theme.textTheme.titleMedium,
              ),
            ],
            if (budget.isToday && soFar != null) ...[
              const SizedBox(height: 4),
              Text(
                '지금까지 소모 ${_kcal(soFar)} kcal (자정~${DateFormat('HH:mm').format(through)})',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
          if (equation != null) ...[
            const SizedBox(height: 12),
            Text(equation, style: theme.textTheme.titleSmall),
          ],
          if (deviceTotal != null &&
              (excludedLabels.isNotEmpty || excludedKcal > 0)) ...[
            const SizedBox(height: 12),
            Text(
              '중복 제외${excludedKcal > 0 ? ' · ${_kcal(excludedKcal)} kcal' : ''}',
              style: theme.textTheme.titleSmall,
            ),
            for (final label in excludedLabels)
              Text(label, style: theme.textTheme.bodySmall),
            Text('기기 총소모에 이미 포함된 기록이에요.', style: theme.textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}
