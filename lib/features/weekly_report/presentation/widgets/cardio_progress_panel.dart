import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../application/workout_progress_providers.dart';
import '../../domain/cardio_progress.dart';
import 'progress_charts.dart';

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
        _CardioLoad(data: widget.data, end: widget.end),
        _ActivityWeeks(widget.data.weeks),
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
        if (series.isNotEmpty) ...[
          const SizedBox(height: 12),
          ReportLineChart(
            values: series.map(comparison.value).toList(),
            dates: series.map((item) => item.date).toList(),
            unit: unit,
            seriesName:
                '${selected.activity} ${comparesDistance ? '거리' : '시간'}',
          ),
        ],
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: Text(series.length > 1 ? '같은 조건의 기록' : '선택한 기록 상세'),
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
                  for (final item in series.isEmpty ? [selected] : series)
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
    final time = data.weeks.last.minutes;
    return ProgressPanel('주간 유산소 부하', [
      Text(
          scored.isEmpty
              ? '강도가 입력된 구간이 없어요.'
              : '${progressNumber(load)} · 실제 시간(분) × 강도',
          style: Theme.of(context).textTheme.titleMedium),
      Text(
          '기록 시간 ${_value(time, '분')} · ${week.length}구간 중 ${scored.length}구간 계산'),
    ]);
  }
}

class _ActivityWeeks extends StatelessWidget {
  const _ActivityWeeks(this.weeks);

  final List<WorkoutActivityWeek> weeks;

  @override
  Widget build(BuildContext context) {
    final longest = weeks.fold<double>(
        1, (max, week) => (week.minutes ?? 0) > max ? week.minutes! : max);
    final colors = Theme.of(context).colorScheme;
    return ProgressPanel('주간 운동 실천', [
      for (final week in weeks)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  '${DateFormat('M/d').format(week.start)} 주 · ${_value(week.minutes, '분')} · ${week.days}일'),
              const SizedBox(height: 4),
              if (week.minutes != null)
                ExcludeSemantics(
                    child: LinearProgressIndicator(
                        value: week.minutes! / longest)),
              const SizedBox(height: 3),
              ExcludeSemantics(
                  child: LinearProgressIndicator(
                value: week.days / 7,
                color: colors.tertiary,
              )),
            ],
          ),
        ),
    ]);
  }
}
