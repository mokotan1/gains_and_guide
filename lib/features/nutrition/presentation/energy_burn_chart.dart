import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/presentation/app_card.dart';
import '../domain/energy_budget.dart';

final _numbers = NumberFormat.decimalPattern('ko_KR');
String _amount(num kcal) => _numbers.format(kcal.round());

/// Use unrounded kcal for the bars. A missing denominator is not a goal.
class EnergyProgress extends StatelessWidget {
  const EnergyProgress({
    super.key,
    required this.label,
    required this.value,
    required this.total,
    required this.color,
    this.height = 10,
    this.projected,
    this.description,
  });

  final String label;
  final double value;
  final double total;
  final Color color;
  final double height;
  final double? projected;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    double fraction(double x) => total > 0 ? (x / total).clamp(0.0, 1.0) : 0;
    final end = projected;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [
          Container(
              height: height,
              color: colors.outlineVariant.withValues(alpha: .58)),
          if (end != null && end > value)
            FractionallySizedBox(
              widthFactor: fraction(end),
              child: Container(
                  height: height, color: color.withValues(alpha: .27)),
            ),
          LinearProgressIndicator(
            minHeight: height,
            borderRadius: BorderRadius.circular(height / 2),
            color: color,
            backgroundColor: Colors.transparent,
            value: fraction(value),
            semanticsLabel: label,
            semanticsValue:
                description ?? '${_amount(value)} / ${_amount(total)} kcal',
          ),
        ],
      ),
    );
  }
}

typedef _Part = ({
  String name,
  Color color,
  double daily,
  double? elapsed,
  String? source,
});

class EnergyBurnChart extends StatelessWidget {
  const EnergyBurnChart(
      {super.key,
      required this.budget,
      this.through,
      this.compact = false,
      this.compareIntake = false});

  final EnergyBudget budget;
  final DateTime? through;
  final bool compact;
  final bool compareIntake;

  List<_Part> _parts(ColorScheme colors) {
    final device = budget.deviceTotalSoFarKcal;
    final blue = colors.brightness == Brightness.dark
        ? const Color(0xff94bdf7)
        : const Color(0xff426ba3);
    final bmr = budget.bmrFullDayKcal;
    final life = budget.lifeActivityKcal;
    if (device != null) {
      return [
        (
          name: '삼성 헬스',
          daily: device,
          elapsed: null,
          color: blue,
          source: null
        ),
        (
          name: '앱 기록 운동',
          daily: budget.appExtraKcal ?? 0.0,
          elapsed: null,
          color: colors.primary,
          source: null
        ),
        if (budget.isToday && bmr != null && budget.deviceRestOfDayKcal != null)
          (
            name: '남은 기초 소모',
            daily: budget.deviceRestOfDayKcal!,
            elapsed: null,
            color: colors.secondary,
            source: null
          ),
      ];
    }
    return [
      if (bmr != null)
        (
          name: '기초대사량',
          daily: bmr,
          elapsed: budget.isToday ? budget.bmrSoFarKcal : null,
          color: blue,
          source: null
        ),
      if (life != null)
        (
          name: '생활 활동',
          daily: life,
          elapsed: budget.isToday && budget.lifeActivityIsBaseline
              ? budget.lifeActivitySoFarKcal
              : null,
          color: colors.secondary,
          source: switch (budget.lifeActivitySource) {
            LifeActivitySource.device => '기기 기록',
            LifeActivitySource.walking => '걷기 기록',
            LifeActivitySource.baseline => '계수 추정',
          }
        ),
      if (bmr != null || budget.exerciseKcal != null)
        (
          name: '운동',
          daily: budget.exerciseKcal ?? 0.0,
          elapsed: null,
          color: colors.primary,
          source: null
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final text = theme.textTheme;
    final total = budget.totalBurnFullDayKcal;
    final now = budget.isToday ? budget.totalBurnSoFarKcal : null;
    final parts = _parts(colors);
    final projected = budget.isToday || budget.totalBurnSoFarKcal == null;
    final showElapsed = parts.any((part) => part.elapsed != null);
    final title = projected ? '하루 예상 소모' : '하루 총 소모';
    final time =
        through == null ? '지금까지' : "${DateFormat('HH:mm').format(through!)}까지";
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (total != null) ...[
          Wrap(
            spacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(title, style: text.titleSmall),
              Text('${_amount(total)} kcal', style: text.titleLarge),
            ],
          ),
          if (total > 0 && now != null) ...[
            const SizedBox(height: 8),
            EnergyProgress(
              label: '하루 예상 소모 대비 현재 소모',
              value: now,
              total: total,
              height: 16,
              color: colors.secondary,
            ),
            const SizedBox(height: 6),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              children: [
                Text('$time ${_amount(now)} kcal', style: text.bodySmall),
                Text('${(now / total * 100).round()}%',
                    style: text.labelMedium?.copyWith(
                        fontWeight: FontWeight.bold, color: colors.secondary)),
              ],
            ),
          ] else if (total > 0 &&
              parts.isNotEmpty &&
              !(compact && compareIntake)) ...[
            const SizedBox(height: 8),
            Semantics(
              label: '하루 소모 구성',
              value: parts
                  .map((p) => '${p.name} ${_amount(p.daily)} kcal')
                  .join(', '),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Row(children: [
                  for (final p in parts)
                    if (p.daily > 0)
                      Expanded(
                        flex: (p.daily * 1000).round().clamp(1, 100000000),
                        child: ColoredBox(
                            color: p.color, child: const SizedBox(height: 16)),
                      ),
                ]),
              ),
            ),
            if (compact) ...[
              const SizedBox(height: 6),
              Wrap(spacing: 12, runSpacing: 4, children: [
                for (final p in parts)
                  Text('${p.name} ${_amount(p.daily)}',
                      style: text.labelMedium?.copyWith(color: p.color)),
              ]),
            ],
          ],
          if (compareIntake && budget.intakeEntryCount > 0) ...[
            const SizedBox(height: 10),
            _IntakeDifference(
              intake: budget.intakeKcal,
              daily: total.round(),
              elapsed: now?.round(),
              projected: projected,
            ),
          ],
        ],
        if (!compact && parts.isNotEmpty) ...[
          if (total != null) const SizedBox(height: 18),
          if (showElapsed)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('지금까지 / 하루 예상',
                  textAlign: TextAlign.end, style: text.labelSmall),
            ),
          for (final p in parts)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _BurnRow(part: p, total: total),
            ),
        ],
      ],
    );
  }
}

class _IntakeDifference extends StatelessWidget {
  const _IntakeDifference(
      {required this.intake,
      required this.daily,
      required this.elapsed,
      required this.projected});

  final int intake, daily;
  final int? elapsed;
  final bool projected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget line(String label, int burn) {
      final delta = intake - burn;
      final value = delta == 0
          ? '같음'
          : '${_amount(delta.abs())} kcal ${delta > 0 ? '더 섭취' : '덜 섭취'}';
      return Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(label, style: theme.textTheme.bodySmall),
            Text(value,
                style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurface,
                    fontWeight: FontWeight.w700)),
          ]);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (elapsed case final current?) line('현재 소모 대비', current),
      line(projected ? '하루 예상 대비' : '하루 소모 대비', daily),
    ]);
  }
}

class _BurnRow extends StatelessWidget {
  const _BurnRow({required this.part, required this.total});
  final _Part part;
  final double? total;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final elapsed = part.elapsed;
    final amount = elapsed == null
        ? '${_amount(part.daily)} kcal'
        : '${_amount(elapsed)} / ${_amount(part.daily)} kcal';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(part.name,
                      style: text.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: Theme.of(context).colorScheme.onSurface)),
                  if (part.source case final source?) AppStatusChip(source),
                ]),
            Text(amount,
                style: text.bodySmall
                    ?.copyWith(fontWeight: FontWeight.w700, color: part.color)),
          ],
        ),
        if (total != null && total! > 0) ...[
          const SizedBox(height: 5),
          EnergyProgress(
            label: '${part.name} 비중',
            value: elapsed ?? part.daily,
            projected: part.daily,
            total: total!,
            color: part.color,
            description: elapsed == null
                ? amount
                : '지금까지 ${_amount(elapsed)} kcal, 하루 예상 ${_amount(part.daily)} kcal',
          ),
        ],
      ],
    );
  }
}
