import 'package:flutter/material.dart';

import '../../../../core/presentation/app_card.dart';
import '../../application/weekly_activity_view.dart';
import '../../application/workout_progress_providers.dart';

String _day(DateTime date) => '${date.month}/${date.day}';

String activityDuration(num? value) {
  if (value == null) return '미기록';
  final minutes = value.round();
  if (minutes == 0 && value > 0) return '1분 미만';
  if (minutes < 60) return '$minutes분';
  final rest = minutes % 60;
  return '${minutes ~/ 60}시간${rest == 0 ? '' : ' $rest분'}';
}

class WeeklyActivityCard extends StatelessWidget {
  const WeeklyActivityCard({
    super.key,
    required this.view,
    required this.weeks,
    required this.end,
    this.preview = false,
    this.onConfigure,
  });

  final WeeklyActivityView view;
  final List<WorkoutActivityWeek> weeks;
  final DateTime end;
  final bool preview;
  final VoidCallback? onConfigure;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (weeks.isEmpty) return const SizedBox.shrink();
    final current = weeks.last;
    final isCurrent = preview || current.isCurrent;
    final title = switch (view) {
      WeeklyActivityView.summary => isCurrent ? '이번 주 유산소 시간' : '선택한 주 유산소 시간',
      WeeklyActivityView.trend => '유산소 시간 추이',
      WeeklyActivityView.table => '주별 유산소 시간',
    };
    final start =
        view == WeeklyActivityView.summary ? current.start : weeks.first.start;
    final totals = <String, double>{};
    for (final week in view == WeeklyActivityView.summary ? [current] : weeks) {
      for (final item in week.byActivity.entries) {
        totals[item.key] = (totals[item.key] ?? 0) + item.value;
      }
    }
    return AppCard(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title, style: theme.textTheme.titleMedium),
                Text('${_day(start)} – ${_day(end)}',
                    style: theme.textTheme.labelSmall),
              ])),
          if (onConfigure != null)
            IconButton(
                tooltip: '유산소 시간 표시 방식',
                onPressed: onConfigure,
                icon: const Icon(Icons.tune_rounded),
                color: theme.colorScheme.secondary),
        ]),
        const SizedBox(height: 16),
        if (weeks.every((w) => w.minutes == null))
          const Text('기록된 유산소 시간이 없어요.')
        else
          LayoutBuilder(builder: (context, box) {
            final compact =
                box.maxWidth < MediaQuery.textScalerOf(context).scale(270);
            return switch (view) {
              WeeklyActivityView.summary => _Summary(
                  current, weeks.reversed.skip(1).firstOrNull, isCurrent),
              WeeklyActivityView.trend =>
                _CardioTrend(weeks, isCurrent, compact),
              WeeklyActivityView.table =>
                _Comparison(weeks, end, isCurrent, compact),
            };
          }),
        if (totals.isNotEmpty) ...[
          const Divider(height: 24),
          Text(
              '${_day(start)} – ${_day(end)} · 합계 ${activityDuration(totals.values.reduce((a, b) => a + b))}',
              style: theme.textTheme.labelSmall),
          const SizedBox(height: 6),
          Wrap(spacing: 16, runSpacing: 4, children: [
            for (final label in ['러닝', '걷기', '기타 유산소'])
              if (totals[label] case final minutes?)
                Text('$label ${activityDuration(minutes)}',
                    style: theme.textTheme.titleSmall),
          ]),
        ],
      ]),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary(this.week, this.previous, this.isCurrent);
  final WorkoutActivityWeek week;
  final WorkoutActivityWeek? previous;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final before = previous?.minutes;
    final after = week.minutes;
    final peak = (before ?? 0) > (after ?? 0) ? before : after;
    Widget bar(double? minutes, Color color) => LinearProgressIndicator(
          value: peak == null || peak <= 0 ? 0 : (minutes ?? 0) / peak,
          color: color,
          backgroundColor: colors.secondary.withValues(alpha: .10),
          minHeight: 8,
          borderRadius: BorderRadius.circular(4),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(activityDuration(after), style: theme.textTheme.headlineSmall),
      const SizedBox(height: 6),
      bar(after, colors.secondary),
      if (previous != null) ...[
        const SizedBox(height: 14),
        Text('${isCurrent ? "지난주" : "전주"} ${activityDuration(before)}',
            style: theme.textTheme.labelMedium),
        const SizedBox(height: 6),
        bar(before, colors.secondary.withValues(alpha: .5)),
      ],
    ]);
  }
}

class _CardioTrend extends StatelessWidget {
  const _CardioTrend(this.weeks, this.isCurrent, this.compact);
  final bool compact;
  final List<WorkoutActivityWeek> weeks;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final max =
        weeks.fold<double>(0, (m, w) => (w.minutes ?? 0) > m ? w.minutes! : m);
    Widget bar(WorkoutActivityWeek w) {
      final last = w == weeks.last;
      final n = w.minutes;
      final label = activityDuration(n);
      final date = last && isCurrent ? '이번 주' : _day(w.start);
      final style = theme.textTheme.labelSmall?.copyWith(
        fontWeight: last ? FontWeight.w700 : FontWeight.w500,
        color: last ? colors.secondary : colors.onSurfaceVariant,
      );
      final fraction = n == null || max == 0 ? 0.0 : n / max;
      final color =
          last ? colors.secondary : colors.secondary.withValues(alpha: .55);
      if (compact) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 12, children: [
              Text(date, style: style),
              Text(label, style: style)
            ]),
            if (fraction > 0)
              FractionallySizedBox(
                  widthFactor: fraction,
                  child: Container(
                    height: 8,
                    decoration: BoxDecoration(
                        color: color, borderRadius: BorderRadius.circular(4)),
                  )),
          ]),
        );
      }
      return Expanded(
          child: Semantics(
        label: '$date, $label',
        excludeSemantics: true,
        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
          Text(label, textAlign: TextAlign.center, style: style),
          const SizedBox(height: 6),
          Container(
              width: 36,
              height: 88 * fraction,
              decoration: BoxDecoration(
                color: color,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(7)),
              )),
        ]),
      ));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (compact)
        ...weeks.map(bar)
      else ...[
        Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: weeks.map(bar).toList()),
        const Divider(),
        const SizedBox(height: 6),
        ExcludeSemantics(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final w in weeks)
            Expanded(
                child: Text(
                    w == weeks.last && isCurrent ? '이번 주' : _day(w.start),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall)),
        ])),
      ],
    ]);
  }
}

class _Comparison extends StatelessWidget {
  const _Comparison(this.weeks, this.end, this.isCurrent, this.compact);
  final bool compact;
  final List<WorkoutActivityWeek> weeks;
  final DateTime end;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final empty = weeks.reversed
        .where((w) => w != weeks.last && w.minutes == null)
        .toList();
    String range(WorkoutActivityWeek w) {
      final start = w.start;
      final stop = w == weeks.last
          ? end
          : DateTime(start.year, start.month, start.day + 6);
      return '${_day(start)} – ${_day(stop)}';
    }

    Widget row(String date, String time,
        {bool header = false, bool selected = false}) {
      final style = header
          ? theme.textTheme.labelSmall
          : theme.textTheme.titleSmall?.copyWith(
              fontSize: 16,
              color: selected ? colors.secondary : colors.onSurface);
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        decoration: BoxDecoration(
            color: selected ? colors.secondaryContainer : null,
            borderRadius: BorderRadius.circular(10)),
        child: compact
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(date, style: theme.textTheme.labelSmall),
                Text('유산소 $time', style: style),
              ])
            : Row(children: [
                Expanded(
                    flex: 4,
                    child: Text(date,
                        style: header ? style : theme.textTheme.labelSmall)),
                Expanded(
                    flex: 4,
                    child: Text(time, textAlign: TextAlign.end, style: style)),
              ]),
      );
    }

    return Column(children: [
      if (!compact) row('기간', '유산소 시간', header: true),
      for (final w in weeks.reversed)
        if (!empty.contains(w))
          row(w == weeks.last && isCurrent ? '이번 주\n${range(w)}' : range(w),
              activityDuration(w.minutes),
              selected: w == weeks.last),
      if (empty.isNotEmpty)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('기록 없는 ${empty.length}주',
              style: theme.textTheme.labelMedium),
          children: [
            for (final w in empty) row(range(w), '미기록'),
          ],
        ),
    ]);
  }
}
