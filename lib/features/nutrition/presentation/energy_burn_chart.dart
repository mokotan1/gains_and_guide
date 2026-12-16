import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../domain/energy_budget.dart';
import 'composition_pie.dart';

final _numbers = NumberFormat.decimalPattern('ko_KR');
String _kcal(num value) => '${_numbers.format(value.round())} kcal';

/// Expenditure is an observation or forecast, never a completion target.
class EnergyBurnChart extends StatelessWidget {
  const EnergyBurnChart({
    super.key,
    required this.budget,
    this.through,
    this.compact = false,
    this.compareIntake = false,
  });

  final EnergyBudget budget;
  final DateTime? through;
  final bool compact;
  final bool compareIntake;

  // Today's slices all use elapsed energy. Forecast-only amounts are
  // listed in the calculation details, never mixed into the pie.
  List<_Part> _parts(ColorScheme colors) {
    final dark = colors.brightness == Brightness.dark;
    final rest = dark ? const Color(0xff92baf9) : const Color(0xff486da6);
    final activity = dark ? const Color(0xff60ceb3) : const Color(0xff14876f);
    final exercise = dark ? const Color(0xffffba85) : const Color(0xffdf803d);
    final device = budget.deviceTotalSoFarKcal;
    if (device != null) {
      return [
        _Part('삼성 헬스', device, rest, Icons.monitor_heart_outlined),
        _Part('앱 기록 운동', budget.appExtraKcal ?? 0, exercise,
            Icons.fitness_center),
      ];
    }
    final bmr = budget.isToday ? budget.bmrSoFarKcal : budget.bmrFullDayKcal;
    final life = budget.isToday && budget.lifeActivityIsBaseline
        ? budget.lifeActivitySoFarKcal
        : budget.lifeActivityKcal;
    return [
      if (bmr != null) _Part('기초대사량', bmr, rest, Icons.air),
      if (life != null)
        _Part('생활 활동', life, activity, Icons.directions_walk,
            source: switch (budget.lifeActivitySource) {
              LifeActivitySource.device => '기기 기록',
              LifeActivitySource.walking => '걷기 기록',
              LifeActivitySource.baseline => '계수 추정',
            }),
      if (bmr != null || budget.exerciseKcal != null)
        _Part('운동', budget.exerciseKcal ?? 0, exercise, Icons.fitness_center),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final total = budget.totalBurnFullDayKcal;
    final now = budget.isToday ? budget.totalBurnSoFarKcal : null;
    final projected = budget.isToday || budget.totalBurnSoFarKcal == null;
    final intake =
        compareIntake && budget.intakeEntryCount > 0 ? budget.intakeKcal : null;
    final parts =
        compact ? const <_Part>[] : _parts(Theme.of(context).colorScheme);
    final time =
        through == null ? '지금까지' : "${DateFormat('HH:mm').format(through!)}까지";
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (total != null)
          _BurnSummary(
            current: now == null
                ? null
                : _BurnMetric('$time 소모', now, intake, Icons.schedule),
            daily: _BurnMetric(projected ? '하루 예상 소모' : '하루 총 소모', total,
                intake, Icons.wb_sunny_outlined),
          ),
        if (total != null && parts.isNotEmpty) const SizedBox(height: 16),
        if (parts.isNotEmpty)
          CompositionPie(
            sections: [
              if ((now ?? total ?? 0) > 0)
                for (final part in parts)
                  (value: part.kcal, color: part.color, icon: part.icon),
            ],
            legend: Column(children: [
              for (final part in parts) _LegendRow(part),
            ]),
          ),
      ],
    );
  }
}

class _BurnSummary extends StatelessWidget {
  const _BurnSummary({required this.current, required this.daily});

  final Widget? current;
  final Widget daily;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.secondaryContainer.withValues(alpha: .60),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: LayoutBuilder(builder: (context, constraints) {
          final first = current;
          if (first == null) return daily;
          if (constraints.maxWidth <
              MediaQuery.textScalerOf(context).scale(272)) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [first, const Divider(height: 24), daily],
            );
          }
          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: first),
                const VerticalDivider(width: 20),
                Expanded(child: daily),
              ],
            ),
          );
        }),
      ),
    );
  }
}

class _BurnMetric extends StatelessWidget {
  const _BurnMetric(this.label, this.burn, this.intake, this.icon);
  final IconData icon;

  final String label;
  final double burn;
  final int? intake;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final delta = intake == null ? null : intake! - burn.round();
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon,
                size: 17, color: Theme.of(context).colorScheme.secondary),
            const SizedBox(width: 5),
            Flexible(child: Text(label, style: text.labelSmall)),
          ]),
          const SizedBox(height: 2),
          Text(_kcal(burn), style: text.titleLarge),
          if (delta != null) ...[
            const SizedBox(height: 4),
            Text(
              delta == 0
                  ? '섭취량과 같음'
                  : '${_kcal(delta.abs())} ${delta > 0 ? '더 섭취' : '덜 섭취'}',
              style: text.labelSmall,
            ),
          ],
        ],
      ),
    );
  }
}

class _Part {
  const _Part(this.name, this.kcal, this.color, this.icon, {this.source});
  final String name;
  final double kcal;
  final Color color;
  final IconData icon;
  final String? source;
}

class _LegendRow extends StatelessWidget {
  const _LegendRow(this.part);
  final _Part part;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            DecoratedBox(
              decoration:
                  BoxDecoration(shape: BoxShape.circle, color: part.color),
              child: const SizedBox.square(dimension: 10),
            ),
            const SizedBox(width: 7),
            Expanded(
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                children: [
                  Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(part.name,
                            style: text.bodySmall
                                ?.copyWith(color: theme.colorScheme.onSurface)),
                        if (part.source != null)
                          Text(part.source!, style: text.labelSmall),
                      ]),
                  Text(_kcal(part.kcal),
                      style: text.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface,
                          fontWeight: FontWeight.w700)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
