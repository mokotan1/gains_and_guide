import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/presentation/app_card.dart';
import '../domain/energy_budget.dart';
import 'energy_burn_chart.dart';

final _number = NumberFormat.decimalPattern('ko_KR');

String _kcal(num? value) => value == null ? '—' : _number.format(value.round());

class EnergyBudgetCard extends StatelessWidget {
  const EnergyBudgetCard({
    super.key,
    required this.budget,
    required this.through,
    required this.onEdit,
    this.onAuthorizeEnergy,
    this.diary = false,
  });

  final EnergyBudget budget;
  final DateTime through;
  final VoidCallback? onEdit;
  final VoidCallback? onAuthorizeEnergy;
  final bool diary;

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
          final through =
              DateFormat('M월 d일').format(DateTime.parse(budget.date));
          final reason = budget.bodyDate == null
              ? '$through까지 체성분 기록이 없어'
              : '$through에 적용할 기초대사량을 계산할 수 없어';
          return '$reason $fixed kcal 적용';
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bmr = budget.bmrFullDayKcal;
    final deviceTotal = budget.deviceTotalSoFarKcal;
    final excludedKcal = budget.duplicateExcludedKcal ?? 0;
    final excludedLabels = budget.duplicateExcludedLabels;
    final remaining = budget.remainingKcal;
    final limit = budget.intakeTargetKcal;
    final intake = budget.intakeKcal;
    final hasMeals = budget.intakeEntryCount > 0;
    final equation = _targetEquation();
    final source =
        [budget.bmrSourceLabel, budget.bodyDate].nonNulls.join(' · ');
    final overLimit = hasMeals && remaining != null && remaining < 0;
    final headline = switch ((hasMeals, remaining)) {
      (false, _) => '식사 미기록',
      (_, null) => limit == null ? '목표 없음' : '남은 칼로리 확인 불가',
      (_, final int amount) =>
        '${overLimit ? '한도 초과' : '남은 칼로리'} ${_kcal(amount.abs())} kcal',
    };

    final details = <Widget>[
      if (equation != null) Text(equation, style: theme.textTheme.bodyMedium),
      if (bmr != null && source.isNotEmpty) Text('기초대사량 · $source'),
      if (budget.isToday && bmr != null && deviceTotal == null)
        Text('하루 기초대사량 ${_kcal(bmr)} kcal'),
      if (budget.isToday &&
          deviceTotal == null &&
          budget.lifeActivityIsBaseline)
        Text('하루 생활 활동 예상 ${_kcal(budget.lifeActivityKcal)} kcal'),
      if (budget.isToday &&
          bmr != null &&
          deviceTotal != null &&
          budget.deviceRestOfDayKcal != null)
        Text('이후 기초 소모 예상 ${_kcal(budget.deviceRestOfDayKcal)} kcal'),
      if (deviceTotal == null && budget.lifeActivityIsBaseline)
        const Text('활동 기록이 부족해 계수로 계산했어요.'),
      if (budget.exerciseWeightNote case final note?) Text('활동 소모 적용 체중 $note'),
      ..._exerciseDetails(theme.textTheme.bodySmall),
      if (deviceTotal != null &&
          (excludedLabels.isNotEmpty || excludedKcal > 0)) ...[
        Text('중복 제외${excludedKcal > 0 ? ' · ${_kcal(excludedKcal)} kcal' : ''}',
            style: theme.textTheme.titleSmall),
        for (final label in excludedLabels) Text(label),
        const Text('기기 총소모에 이미 포함된 기록이에요.'),
      ],
    ];

    return AppCard(
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (onAuthorizeEnergy != null)
            TextButton(
                onPressed: onAuthorizeEnergy, child: const Text('열량 읽기 권한')),
          TextButton.icon(
            onPressed: onEdit,
            style: TextButton.styleFrom(textStyle: theme.textTheme.labelMedium),
            icon: const Icon(Icons.person_outline),
            label: const Text('프로필에서 체성분·목표 설정'),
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
          const SizedBox(height: 6),
          LayoutBuilder(builder: (context, constraints) {
            final narrow = constraints.maxWidth <
                MediaQuery.textScalerOf(context).scale(288);
            final separator = narrow ? '\n' : ' · ';
            return Text(
              switch ((hasMeals, limit)) {
                (false, null) => '섭취 한도 없음',
                (false, final int amount) => '섭취 한도 ${_kcal(amount)} kcal',
                (_, null) => '먹은 칼로리 ${_kcal(intake)} kcal',
                (_, final int amount) => '섭취 한도 ${_kcal(amount)}$separator'
                    '먹은 칼로리 ${_kcal(intake)}',
              },
              style: theme.textTheme.bodySmall,
            );
          }),
          if (!diary && hasMeals && limit != null && limit > 0) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: (intake / limit).clamp(0.0, 1.0),
              color: overLimit
                  ? theme.colorScheme.error
                  : theme.colorScheme.primary,
              minHeight: 12,
              borderRadius: BorderRadius.circular(6),
              backgroundColor:
                  theme.colorScheme.outlineVariant.withValues(alpha: .58),
              semanticsLabel: '한도 대비 섭취 열량',
              semanticsValue: '${_kcal(intake)} / ${_kcal(limit)} kcal',
            ),
          ],
          if (budget.totalBurnFullDayKcal != null ||
              (!diary &&
                  (budget.exerciseKcal != null ||
                      bmr != null ||
                      budget.lifeActivityKcal != null))) ...[
            const Divider(height: 32),
            EnergyBurnChart(
                budget: budget,
                through: through,
                compact: diary,
                compareIntake: true),
          ],
          if (deviceTotal == null && bmr == null && limit == null)
            const Text('체성분을 입력하면 총 소모와 한도를 계산해요'),
          if (!diary && details.isNotEmpty)
            ExpansionTile(
              key: ValueKey(budget.date),
              tilePadding: EdgeInsets.zero,
              childrenPadding: EdgeInsets.zero,
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              shape: const Border(),
              collapsedShape: const Border(),
              title: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('계산 내역', style: theme.textTheme.labelMedium),
                  if (budget.isPartial) const AppStatusChip('일부 활동 미반영'),
                ],
              ),
              children: [
                for (final detail in details)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: DefaultTextStyle(
                        style: theme.textTheme.bodySmall!, child: detail),
                  ),
              ],
            )
          else if (!diary && budget.isPartial)
            const AppStatusChip('일부 활동 미반영'),
        ],
      ),
    );
  }
}
