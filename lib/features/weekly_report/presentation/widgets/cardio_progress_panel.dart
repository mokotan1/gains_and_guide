import 'package:flutter/material.dart';

import '../../application/workout_progress_providers.dart';
import '../../domain/cardio_progress.dart';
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
  });

  final CardioReportData data;
  final String end;
  final Future<void> Function(CardioMeasurement) onEdit;

  @override
  State<CardioProgressPanel> createState() => _CardioProgressPanelState();
}

class _CardioProgressPanelState extends State<CardioProgressPanel> {
  String? _selection;

  @override
  Widget build(BuildContext context) {
    final measurements = widget.data.measurements;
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
            DropdownButtonFormField<String>(
              key: ValueKey(selected.key),
              initialValue: selected.key,
              isExpanded: true,
              decoration: const InputDecoration(labelText: '유산소 회차'),
              selectedItemBuilder: (context) => [
                for (final item in measurements.take(30))
                  Text('${progressDay(item.date)} · ${item.activity}',
                      overflow: TextOverflow.ellipsis),
              ],
              items: [
                for (final item in measurements.take(30))
                  DropdownMenuItem(
                    value: item.key,
                    child: Text(
                      '${progressDay(item.date)} · ${item.activity} · ${_value(item.minutes, '분')}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (key) => setState(() => _selection = key),
            ),
            const SizedBox(height: 12),
            if (selected.run case final run?) ...[
              RunSummary(run: run),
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
            _CardioComparison(selected: selected, history: measurements),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => widget.onEdit(selected),
                label: const Text('비교 조건 수정'),
                icon: const Icon(Icons.edit_outlined),
              ),
            ),
          ],
        ]),
        if (widget.data.weeks.isNotEmpty &&
            measurements.any((m) => m.run?.kind.running == true))
          _RunTrends(data: widget.data, end: widget.end),
        if (widget.data.weeks.isNotEmpty)
          _CardioLoad(data: widget.data, end: widget.end),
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
    final value = comparesDistance ? selected.distance : selected.minutes;
    final prior = series.length > 1 ? series[series.length - 2] : null;
    final delta = prior == null
        ? null
        : comparison.value(selected) - comparison.value(prior);
    final summary = comparesDistance
        ? '${selected.activity} · ${selected.course ?? '코스 미기록'} · ${_value(selected.minutes, '분')}'
        : '${selected.activity} · ${selected.course!} · ${_value(selected.distance, 'km')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(summary),
        if (value != null)
          Text(_value(value, unit),
              style: Theme.of(context).textTheme.headlineMedium),
        Text(
            '체감 강도 ${_value(selected.rpe, '')} · 평균 심박 ${_value(selected.heartRate, 'bpm')}'),
        const SizedBox(height: 8),
        if (selected.missingCondition case final String reason)
          Text('비교 대기 · $reason')
        else if (prior == null)
          const Text('같은 코스나 기구에서 비슷한 강도로 기록하면 이전 회차와 비교해요.')
        else
          Text(delta == 0
              ? '직전 같은 조건의 기록과 같아요.'
              : '직전 같은 조건 대비 ${progressSigned(delta!)} $unit'),
        if (series.length > 1) ...[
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
            title: Text('같은 조건의 기록',
                style: Theme.of(context).textTheme.titleMedium),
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
      ],
    );
  }
}

class _RunTrends extends StatefulWidget {
  const _RunTrends({required this.data, required this.end});
  final CardioReportData data;
  final String end;
  @override
  State<_RunTrends> createState() => _RunTrendsState();
}

class _RunTrendsState extends State<_RunTrends> {
  RunKind? kind;
  @override
  Widget build(BuildContext context) {
    final start = progressDate(widget.data.weeks.last.start);
    final records = widget.data.measurements
        .where((r) =>
            r.run?.kind.running == true &&
            (kind == null || r.run!.kind == kind))
        .toList();
    final week = records
        .where((r) =>
            r.date.compareTo(start) >= 0 && r.date.compareTo(widget.end) <= 0)
        .toList();
    final timed = week.where((r) => r.distance != null && r.minutes != null);
    final km = timed.fold(0.0, (s, r) => s + r.distance!);
    final duration = week.fold(0.0, (s, r) => s + (r.minutes ?? 0));
    final kcal = week.map((m) => m.calories).nonNulls;
    final speed = records
        .where((r) => r.run!.averageSpeed != null)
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
    final incline = records
        .where((r) =>
            r.run!.kind == RunKind.treadmill &&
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
              label: Text(k?.label ?? '전체'),
              selected: kind == k,
              onSelected: (_) => setState(() => kind = k))
      ]),
      const SizedBox(height: 10),
      Text('이번 주 · ${week.length}회 · ${runTime((duration * 60).round())}',
          style: Theme.of(context).textTheme.titleMedium),
      if (km > 0)
        Text(
            '${km.toStringAsFixed(2)} km · 평균 ${runTime((timed.fold(0.0, (s, r) => s + r.minutes!) * 60 / km).round())} /km'),
      if (week.length != timed.length)
        Text('거리 미기록 ${week.length - timed.length}회는 평균 페이스에서 제외'),
      if (kcal.isNotEmpty)
        Text(
            '순 소모량 추정 ${kcal.reduce((a, b) => a + b).round()} kcal · ${kcal.length}회'),
      if (five.isNotEmpty) Text('최근 12주 5 km 최고 기록 · ${runTime(five.first)}'),
      if (speed.length > 1) ...[
        const Divider(),
        Text('최근 ${speed.length}회 평균 속도 (km/h)'),
        RoutineChart([
          for (final r in speed) progressDay(r.date)
        ], [
          [for (final r in speed) r.run!.averageSpeed!]
        ], 'km/h'),
        Text(
            '${progressDay(speed.first.date)} → ${progressDay(speed.last.date)} · 페이스 ${runTime((3600 / speed.first.run!.averageSpeed!).round())} → ${runTime((3600 / speed.last.run!.averageSpeed!).round())} /km'),
      ],
      if (atGrade.length == 2)
        Text(
            '평균 경사 ${progressNumber(atGrade.first.run!.averageIncline!)}% · ${progressNumber(atGrade.last.run!.averageSpeed!)} → ${progressNumber(atGrade.first.run!.averageSpeed!)} km/h'),
    ]);
  }
}

class _CardioLoad extends StatelessWidget {
  const _CardioLoad({required this.data, required this.end});
  final CardioReportData data;
  final String end;

  @override
  Widget build(BuildContext context) {
    final weekStart = progressDate(data.weeks.last.start);
    final week = data.measurements.where((item) =>
        item.date.compareTo(weekStart) >= 0 && item.date.compareTo(end) <= 0);
    final scored =
        week.where((item) => item.minutes != null && item.rpe != null);
    final load =
        scored.fold<double>(0, (sum, item) => sum + item.minutes! * item.rpe!);
    return ProgressPanel('주간 유산소 부하', [
      Text(
          scored.isEmpty
              ? '체감 강도를 기록한 운동이 없어요.'
              : '${progressNumber(load)} · 실제 시간(분) × 강도',
          style: Theme.of(context).textTheme.titleMedium),
      Text('유산소 ${week.length}회 중 ${scored.length}회 계산'),
    ]);
  }
}
