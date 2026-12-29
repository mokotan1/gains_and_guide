import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../nutrition/application/nutrition_providers.dart';
import 'weekly_activity_card.dart';

import '../../application/workout_progress_providers.dart';
import '../../application/weekly_activity_view.dart';
import '../../domain/cardio_progress.dart';
import '../../domain/cardio_load_chart.dart';
import 'cardio_load_panel.dart';
import 'cardio_metrics.dart';
import 'progress_charts.dart';
import 'routine_chart.dart';
import '../../../running/domain/run_record.dart';
import '../../../running/presentation/run_details.dart';

class CardioProgressPanel extends StatefulWidget {
  const CardioProgressPanel({
    super.key,
    required this.data,
    required this.end,
    required this.onEdit,
    this.restLine,
    this.onSaveLine,
    this.activityView,
    this.onConfigure,
  });

  final CardioReportData data;
  final String end;
  final Future<void> Function(CardioMeasurement) onEdit;
  final double? restLine;
  final Future<void> Function(double?)? onSaveLine;
  final WeeklyActivityView? activityView;
  final VoidCallback? onConfigure;

  @override
  State<CardioProgressPanel> createState() => _CardioProgressPanelState();
}

class _CardioProgressPanelState extends State<CardioProgressPanel> {
  String? _selection;
  bool? _allWeeks;

  @override
  void didUpdateWidget(CardioProgressPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activityView != widget.activityView) _allWeeks = null;
  }

  Future<void> _chooseRecord(CardioMeasurement selected) async {
    final records = widget.data.measurements;
    final key = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: records.length,
          itemBuilder: (context, i) {
            final item = records[i];
            final typography = Theme.of(context).textTheme;
            return ListTile(
              selected: item.key == selected.key,
              titleTextStyle: typography.titleMedium,
              subtitleTextStyle: typography.bodySmall,
              title: Text(item.activity),
              subtitle: Text('${item.date} · ${_value(item.minutes, '분')}'),
              trailing:
                  item.key == selected.key ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(context, item.key),
            );
          },
        ),
      ),
    );
    if (mounted && key != null) setState(() => _selection = key);
  }

  @override
  Widget build(BuildContext context) {
    final measurements = widget.data.measurements;
    final view = widget.activityView ?? WeeklyActivityView.summary;
    final allWeeks = widget.data.weeks.length > 1 &&
        (_allWeeks ?? view != WeeklyActivityView.summary);
    final day = DateTime.parse(widget.end);
    final start = progressDate(DateTime(day.year, day.month, day.day - 83));
    final runs = measurements
        .where((m) =>
            m.runningKind != null &&
            m.date.compareTo(start) >= 0 &&
            m.date.compareTo(widget.end) <= 0)
        .toList();
    final selected =
        measurements.where((item) => item.key == _selection).firstOrNull ??
            measurements.firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ProgressPanel('심폐 지구력', [
          if (selected == null)
            const Text('유산소를 기록하면 시간과 거리를 확인할 수 있어요.')
          else ...[
            InkWell(
              onTap: () => _chooseRecord(selected),
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: '유산소 회차',
                  suffixIcon: Icon(Icons.arrow_drop_down),
                ),
                child: Text('${selected.date} · ${selected.activity}'),
              ),
            ),
            const SizedBox(height: 12),
            CardioMetrics(selected),
            if (selected.run case final run?) ...[
              if (selected.localId == null) RunSummary(run: run),
              if (selected.localId != null)
                Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                        onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                                builder: (_) => RunDetails(
                                    run: run,
                                    id: selected.localId!,
                                    date: selected.date))),
                        icon: const Icon(Icons.route_outlined),
                        label: const Text('구간 상세 · 건강 앱 연결'))),
            ],
            if (!selected.reviewOnly) ...[
              _CardioComparison(selected: selected, history: measurements),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (selected.course?.trim().isNotEmpty == true)
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.place_outlined, size: 18),
                      Flexible(
                          child: Text(selected.course!,
                              style: Theme.of(context).textTheme.bodySmall)),
                    ]),
                  TextButton.icon(
                    onPressed: () => widget.onEdit(selected),
                    label: Text(MediaQuery.textScalerOf(context).scale(19) > 24
                        ? '조건 수정'
                        : '비교 조건 수정'),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  if (selected.missingCondition case final reason?)
                    Tooltip(
                        message: reason,
                        triggerMode: TooltipTriggerMode.tap,
                        child: const SizedBox.square(
                            dimension: 48,
                            child: Icon(Icons.info_outline, size: 21))),
                ],
              ),
            ],
          ],
        ]),
        if (widget.data.weeks.isNotEmpty && measurements.isNotEmpty)
          CardioLoadPanel(
              chart: CardioLoadChart.through(widget.end, measurements),
              restLine: widget.restLine,
              onSaveLine: widget.onSaveLine),
        if (widget.data.weeks.isNotEmpty && runs.isNotEmpty)
          _RunTrends(
              data: CardioReportData(runs, widget.data.weeks),
              end: widget.end,
              allWeeks: allWeeks,
              onPeriod: (value) => setState(() => _allWeeks = value)),
        if (widget.activityView != null && widget.data.weeks.isNotEmpty)
          WeeklyActivityCard(
            view: !allWeeks
                ? WeeklyActivityView.summary
                : view == WeeklyActivityView.table
                    ? WeeklyActivityView.table
                    : WeeklyActivityView.trend,
            weeks: widget.data.weeks,
            end: day,
            onConfigure: widget.onConfigure == null
                ? null
                : () {
                    setState(() => _allWeeks = null);
                    widget.onConfigure!();
                  },
          ),
      ],
    );
  }
}

String _value(double? number, String unit) =>
    number == null ? '미기록' : '${progressNumber(number)} $unit'.trim();

class _CardioComparison extends StatelessWidget {
  const _CardioComparison({required this.selected, required this.history});

  final CardioMeasurement selected;
  final List<CardioMeasurement> history;

  @override
  Widget build(BuildContext context) {
    final comparison = selected.compare(history);
    final comparesDistance = comparison.metric == CardioProgressMetric.distance;
    final unit = comparesDistance ? 'km' : '분';
    final series = comparison.records;
    final prior = series.length > 1 ? series[series.length - 2] : null;
    final delta = prior == null
        ? null
        : comparison.value(selected) - comparison.value(prior);
    if (delta == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(delta == 0
                  ? Icons.trending_flat
                  : (delta > 0) == comparesDistance
                      ? Icons.trending_up
                      : Icons.trending_down),
              Text('${progressSigned(delta)} $unit',
                  style: Theme.of(context).textTheme.titleSmall),
              Text('직전 같은 조건 대비', style: Theme.of(context).textTheme.bodySmall),
            ]),
        const SizedBox(height: 12),
        Semantics(
          label: '${selected.activity} ${comparesDistance ? '거리' : '시간'}',
          child: RoutineChart(
              [for (final item in series) progressDay(item.date)],
              [series.map(comparison.value).toList()],
              unit),
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title:
              Text('같은 조건의 기록', style: Theme.of(context).textTheme.titleMedium),
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                columnSpacing: 14,
                columns: const [
                  DataColumn(label: Text('회차')),
                  DataColumn(label: Text('거리'), numeric: true),
                  DataColumn(label: Text('시간'), numeric: true),
                  DataColumn(label: Text('강도'), numeric: true),
                  DataColumn(label: Text('평균 심박'), numeric: true),
                ],
                rows: [
                  for (final item in series)
                    DataRow(cells: [
                      DataCell(Text(progressDay(item.date))),
                      DataCell(Text(_value(item.distance, 'km'))),
                      DataCell(Text(_value(item.minutes, '분'))),
                      DataCell(Text(_value(item.rpe, ''))),
                      DataCell(Text(_value(item.heartRate, 'bpm'))),
                    ]),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RunTrends extends StatefulWidget {
  const _RunTrends(
      {required this.data,
      required this.end,
      required this.allWeeks,
      required this.onPeriod});
  final bool allWeeks;
  final ValueChanged<bool> onPeriod;
  final CardioReportData data;
  final String end;
  @override
  State<_RunTrends> createState() => _RunTrendsState();
}

class _RunTrendsState extends State<_RunTrends> {
  RunKind? kind;
  @override
  Widget build(BuildContext context) {
    final weeks = widget.data.weeks;
    final start =
        progressDate((widget.allWeeks ? weeks.first : weeks.last).start);
    final records = widget.data.measurements
        .where((r) => kind == null || r.runningKind == kind)
        .toList();
    final week = records
        .where((r) =>
            r.date.compareTo(start) >= 0 && r.date.compareTo(widget.end) <= 0)
        .toList();
    final timed = week.where((r) => r.averageSpeed != null);
    final knownDistances = week.map((r) => r.distance).nonNulls;
    final km = knownDistances.fold(0.0, (s, d) => s + d);
    final timedKm = timed.fold(0.0, (s, r) => s + r.distance!);
    final timedMinutes = timed.fold(0.0, (s, r) => s + r.minutes!);
    final duration = week.fold(0.0, (s, r) => s + (r.minutes ?? 0));
    final speed = week
        .where((r) => r.averageSpeed != null)
        .take(6)
        .toList()
        .reversed
        .toList();
    final five = records
        .where((r) =>
            r.distance != null &&
            (r.distance! * 100).round() == 500 &&
            r.minutes != null)
        .map((r) => (r.minutes! * 60).round())
        .toList()
      ..sort();
    final incline = week
        .where((r) =>
            r.run?.kind == RunKind.treadmill &&
            r.run!.averageIncline != null &&
            r.run!.averageSpeed != null)
        .toList();
    final atGrade = incline
        .where((r) =>
            r.run!.averageIncline!.toStringAsFixed(1) ==
            incline.first.run!.averageIncline!.toStringAsFixed(1))
        .take(2)
        .toList();
    return ProgressPanel('러닝 분석', [
      Wrap(spacing: 6, children: [
        for (final k in [null, RunKind.outdoor, RunKind.treadmill])
          ChoiceChip(
              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 6),
              label: Text(k?.label ?? '전체 러닝'),
              selected: kind == k,
              onSelected: (_) => setState(() => kind = k))
      ]),
      const SizedBox(height: 10),
      Wrap(
          spacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DropdownButton<bool>(
              value: widget.allWeeks,
              items: [
                DropdownMenuItem(
                    value: false,
                    child: Text(weeks.last.isCurrent ? '이번 주' : '선택한 주')),
                if (weeks.length > 1)
                  DropdownMenuItem(
                      value: true, child: Text('최근 ${weeks.length}주')),
              ],
              onChanged: (v) => widget.onPeriod(v == true),
            ),
            Text('${progressDay(start)} – ${progressDay(widget.end)}',
                style: Theme.of(context).textTheme.labelSmall),
          ]),
      const SizedBox(height: 10),
      Text(
          week.isEmpty
              ? '이 기간에 러닝 기록이 없어요.'
              : '${week.length}회 · ${week.any((r) => r.minutes != null) ? activityDuration(duration) : "시간 미기록"}',
          style: Theme.of(context).textTheme.titleMedium),
      if (km > 0)
        Text(
            '${km.toStringAsFixed(2)} km${timedKm > 0 ? " · 평균 ${runTime((timedMinutes * 60 / timedKm).round())} /km" : ""}'),
      if (week.length != timed.length)
        Text('거리 또는 시간 미기록 ${week.length - timed.length}회는 평균 페이스에서 제외'),
      if (week.isNotEmpty) _RunEnergy(week),
      if (speed.length > 1) ...[
        const Divider(),
        Text('최근 ${speed.length}회 평균 속도 (km/h)'),
        RoutineChart([
          for (final r in speed) progressDay(r.date)
        ], [
          [for (final r in speed) r.averageSpeed!]
        ], 'km/h'),
        Text(
            '${progressDay(speed.first.date)} → ${progressDay(speed.last.date)} · 페이스 ${runTime((3600 / speed.first.averageSpeed!).round())} → ${runTime((3600 / speed.last.averageSpeed!).round())} /km'),
      ],
      if (atGrade.length == 2)
        Text(
            '평균 경사 ${progressNumber(atGrade.first.run!.averageIncline!)}% · ${progressNumber(atGrade.last.run!.averageSpeed!)} → ${progressNumber(atGrade.first.run!.averageSpeed!)} km/h'),
      if (five.isNotEmpty) ...[
        const Divider(),
        Text('최근 12주 5 km 최고 기록 · ${runTime(five.first)}'),
      ],
    ]);
  }
}

class _RunEnergy extends StatelessWidget {
  const _RunEnergy(this.records);
  final List<CardioMeasurement> records;

  @override
  Widget build(BuildContext context) {
    Widget total(WidgetRef? ref) {
      final values = <double>[];
      for (final record in records) {
        final id = record.localId;
        final estimate = id == null
            ? null
            : ref!
                .watch(recordedActivityEnergyProvider(record.date))
                .asData
                ?.value
                .app
                .cardioKcalById[id];
        final kcal = estimate ?? record.calories;
        if (kcal != null) values.add(kcal);
      }
      if (values.isEmpty) return const SizedBox.shrink();
      return Text(
          '소모량 ${values.reduce((a, b) => a + b).round()} kcal · ${values.length}/${records.length}회 반영');
    }

    return records.any((r) => r.localId != null)
        ? Consumer(builder: (_, ref, __) => total(ref))
        : total(null);
  }
}
