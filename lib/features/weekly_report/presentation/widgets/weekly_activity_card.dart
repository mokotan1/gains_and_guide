import 'package:flutter/material.dart';

import '../../../../core/presentation/app_card.dart';
import '../../application/weekly_activity_view.dart';
import '../../application/workout_progress_providers.dart';

String _day(DateTime date) => '${date.month}/${date.day}';

String _duration(num? value) {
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
    final now = DateTime.now();
    final current = weeks.last;
    final nextMonday = DateTime(
        current.start.year, current.start.month, current.start.day + 7);
    final isCurrent =
        preview || (!now.isBefore(current.start) && now.isBefore(nextMonday));
    final title = switch (view) {
      WeeklyActivityView.summary => isCurrent ? '이번 주 운동' : '선택한 주 운동',
      WeeklyActivityView.trend => '주간 운동 추이',
      WeeklyActivityView.table => '주간 운동 기록',
    };
    final start =
        view == WeeklyActivityView.summary ? current.start : weeks.first.start;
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
                tooltip: '주간 운동 표시 방식',
                onPressed: onConfigure,
                icon: const Icon(Icons.tune_rounded),
                color: theme.colorScheme.secondary),
        ]),
        const SizedBox(height: 16),
        if (weeks.every((w) => w.days == 0 && w.minutes == null))
          const Text('운동을 기록하면 유산소 시간과 운동 일수를 볼 수 있어요.')
        else
          LayoutBuilder(builder: (context, box) {
            final compact =
                box.maxWidth < MediaQuery.textScalerOf(context).scale(270);
            return switch (view) {
              WeeklyActivityView.summary => _Summary(current,
                  weeks.reversed.skip(1).firstOrNull, isCurrent, compact),
              WeeklyActivityView.trend => _Trend(weeks, isCurrent, compact),
              WeeklyActivityView.table =>
                _Comparison(weeks, end, isCurrent, compact),
            };
          }),
      ]),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary(this.week, this.previous, this.isCurrent, this.compact);
  final bool compact;
  final WorkoutActivityWeek week;
  final WorkoutActivityWeek? previous;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final prior = isCurrent ? '지난주' : '전주';
    final before = previous?.minutes;
    final after = week.minutes;
    final delta =
        before == null || after == null ? null : after.round() - before.round();
    Widget metric(String label, String value, String last, IconData icon) =>
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon, color: colors.secondary, size: 18),
            const SizedBox(width: 5),
            Flexible(child: Text(label, style: theme.textTheme.labelMedium)),
          ]),
          const SizedBox(height: 4),
          Text(value,
              style: theme.textTheme.headlineSmall?.copyWith(fontSize: 25)),
          if (previous != null)
            Text('$prior $last', style: theme.textTheme.labelSmall),
        ]);
    final time = metric(
        '유산소 시간', _duration(after), _duration(before), Icons.timer_outlined);
    final days = metric('운동 일수', '${week.days}일', '${previous?.days}일',
        Icons.event_available_outlined);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (compact)
        Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [time, const SizedBox(height: 12), days])
      else
        IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 3, child: time),
          const VerticalDivider(width: 24),
          Expanded(flex: 2, child: days),
        ])),
      if (delta != null) ...[
        const SizedBox(height: 16),
        Container(
          decoration: BoxDecoration(
              color: colors.secondaryContainer,
              borderRadius: BorderRadius.circular(12)),
          padding: const EdgeInsets.all(12),
          child: Text(
            delta == 0
                ? '유산소 시간이 $prior와 같아요.'
                : delta < 0 && isCurrent
                    ? '지난주 유산소 시간까지 ${_duration(-delta)} 남았어요.'
                    : '$prior보다 유산소를 ${_duration(delta.abs())} ${delta > 0 ? "더" : "덜"} 했어요.',
            style: theme.textTheme.labelMedium
                ?.copyWith(color: colors.onSecondaryContainer),
          ),
        ),
      ],
    ]);
  }
}

class _Trend extends StatefulWidget {
  const _Trend(this.weeks, this.isCurrent, this.compact);
  final bool compact;
  final List<WorkoutActivityWeek> weeks;
  final bool isCurrent;

  @override
  State<_Trend> createState() => _TrendState();
}

class _TrendState extends State<_Trend> {
  late bool days = widget.weeks.every((w) => w.minutes == null);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final weeks = widget.weeks;
    num? value(WorkoutActivityWeek w) => days ? w.days : w.minutes;
    final max =
        weeks.fold<num>(0, (m, w) => (value(w) ?? 0) > m ? value(w)! : m);
    Widget toggle(bool showDays) => Semantics(
        selected: days == showDays,
        child: TextButton(
          style: TextButton.styleFrom(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            backgroundColor:
                days == showDays ? colors.secondary : Colors.transparent,
            foregroundColor:
                days == showDays ? colors.onSecondary : colors.onSurfaceVariant,
            textStyle: theme.textTheme.labelMedium,
          ),
          onPressed: () => setState(() => days = showDays),
          child: Text(showDays ? '운동 일수' : '유산소 시간'),
        ));
    Widget bar(WorkoutActivityWeek w) {
      final last = w == weeks.last;
      final n = value(w);
      final label =
          days ? (w.days == 0 ? '미기록' : '${w.days}일') : _duration(w.minutes);
      final date = last && widget.isCurrent ? '이번 주' : _day(w.start);
      final style = theme.textTheme.labelSmall?.copyWith(
        fontWeight: last ? FontWeight.w700 : FontWeight.w500,
        color: last ? colors.secondary : colors.onSurfaceVariant,
      );
      final fraction = n == null || max == 0 ? 0.0 : n / max;
      final color =
          last ? colors.secondary : colors.secondary.withValues(alpha: .55);
      if (widget.compact) {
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
      Material(
          color: colors.secondaryContainer,
          borderRadius: BorderRadius.circular(12),
          child: widget.compact
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [toggle(false), toggle(true)])
              : Row(children: [
                  Expanded(child: toggle(false)),
                  Expanded(child: toggle(true))
                ])),
      const SizedBox(height: 18),
      if (widget.compact)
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
                    w == weeks.last && widget.isCurrent
                        ? '이번 주'
                        : _day(w.start),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall)),
        ])),
      ],
      if (days || max == 0) ...[
        const SizedBox(height: 12),
        Text(days ? '근력이나 유산소 운동을 한 날을 세요.' : '기록된 유산소 시간이 없어요.',
            style: theme.textTheme.labelSmall),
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
        .where((w) => w != weeks.last && w.days == 0 && w.minutes == null)
        .toList();
    String range(WorkoutActivityWeek w) {
      final start = w.start;
      final stop = w == weeks.last
          ? end
          : DateTime(start.year, start.month, start.day + 6);
      return '${_day(start)} – ${_day(stop)}';
    }

    Widget row(String date, String time, String days,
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
                Text('운동 $days', style: style),
              ])
            : Row(children: [
                Expanded(
                    flex: 4,
                    child: Text(date,
                        style: header ? style : theme.textTheme.labelSmall)),
                Expanded(
                    flex: 4,
                    child: Text(time, textAlign: TextAlign.end, style: style)),
                Expanded(
                    flex: 3,
                    child: Text(days, textAlign: TextAlign.end, style: style)),
              ]),
      );
    }

    return Column(children: [
      if (!compact) row('기간', '유산소 시간', '운동 일수', header: true),
      for (final w in weeks.reversed)
        if (!empty.contains(w))
          row(w == weeks.last && isCurrent ? '이번 주\n${range(w)}' : range(w),
              _duration(w.minutes), '${w.days}일',
              selected: w == weeks.last),
      if (empty.isNotEmpty)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text('기록 없는 ${empty.length}주',
              style: theme.textTheme.labelMedium),
          children: [
            for (final w in empty) row(range(w), '미기록', '0일'),
          ],
        ),
    ]);
  }
}
