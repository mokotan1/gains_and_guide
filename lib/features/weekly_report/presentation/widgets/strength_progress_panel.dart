import 'package:flutter/material.dart';

import '../../../workout_review/domain/session_volume.dart';
import 'progress_charts.dart';

class StrengthProgressPanel extends StatefulWidget {
  const StrengthProgressPanel({
    super.key,
    required this.session,
    required this.history,
  });

  final SessionVolume session;
  final List<SessionVolume> history;

  @override
  State<StrengthProgressPanel> createState() => _StrengthProgressPanelState();
}

class _StrengthProgressPanelState extends State<StrengthProgressPanel> {
  String? _selectedDate;

  @override
  void didUpdateWidget(covariant StrengthProgressPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.session.date != widget.session.date) _selectedDate = null;
  }

  @override
  Widget build(BuildContext context) {
    final anchor = widget.session;
    final history = widget.history;
    final series = anchor.comparableSeries(history);
    final index = series.indexWhere((item) => item.date == _selectedDate);
    final selected = index >= 0 ? series[index] : anchor;
    final earlier = selected.comparableSeries(history);
    final prior = earlier.length > 1 ? earlier[earlier.length - 2] : null;
    final total = selected.total;
    final configurationChanged = selected.configurationChanged(history);
    final status = [
      if (selected.partial) '일부 기록',
      if (selected.recovery) '회복 회차',
      if (configurationChanged) '구성 변경',
    ];
    final name = selected.routineName ?? '근력 루틴';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ProgressPanel('루틴 총볼륨', [
          Text('$name · ${progressDay(selected.date)} 회차'),
          const SizedBox(height: 6),
          Text(
              total > 0
                  ? '${progressNumber(total)} kg·회'
                  : '${selected.recorded}세트 · ${selected.repetitions}회',
              style: Theme.of(context).textTheme.headlineMedium),
          if (status.isNotEmpty)
            Wrap(spacing: 8, children: [
              for (final label in status) Chip(label: Text(label))
            ]),
          if (anchor.total > 0 && series.isNotEmpty) ...[
            const SizedBox(height: 16),
            ReportLineChart(
              values: series.map((item) => item.total).toList(),
              dates: series.map((item) => item.date).toList(),
              unit: 'kg·회',
              seriesName: '$name 총볼륨',
            ),
            Wrap(
              spacing: 6,
              children: [
                for (final item in series)
                  ChoiceChip(
                    label: Text(progressDay(item.date)),
                    selected: item.date == selected.date,
                    onSelected: (_) =>
                        setState(() => _selectedDate = item.date),
                  ),
              ],
            ),
          ],
          _VolumeDetails(
              key: ValueKey(selected.date), selected: selected, prior: prior),
        ]),
        ProgressPanel('직전 같은 구성 회차와 비교', [
          if (prior == null) ...[
            const Text('비교 대기', style: TextStyle(fontWeight: FontWeight.bold)),
            Text(selected.partial
                ? '모든 세트를 기록한 회차에서 비교할 수 있어요.'
                : selected.recovery
                    ? '회복 회차는 훈련량 비교에서 제외돼요.'
                    : selected.configuration == null
                        ? '루틴 구성을 확인할 수 있어야 회차를 비교할 수 있어요.'
                        : configurationChanged
                            ? '구성이 바뀐 뒤 같은 구성의 기록이 한 번 더 필요해요.'
                            : '같은 구성의 기록이 한 번 더 필요해요.'),
          ] else ...[
            Text('비교 기준 · ${progressDay(prior.date)} 회차'),
            if (total > 0 || prior.total > 0)
              Text(_change(selected, prior))
            else
              const Text('외부 중량 기록이 없어 총볼륨 변화량을 표시할 수 없어요.'),
            if (prior.fatigue != null && selected.fatigue != null)
              Text(
                  '추정 피로 점수 변화 ${progressSigned(selected.fatigue! - prior.fatigue!)}점'),
          ],
        ]),
      ],
    );
  }

  String _change(SessionVolume selected, SessionVolume prior) {
    final change = selected.total - prior.total;
    if (change == 0) return '직전 같은 루틴과 훈련량이 같아요.';
    final direction = change > 0 ? '증가' : '감소';
    final percent = prior.total > 0
        ? ' (${progressSigned(change / prior.total * 100)}%)'
        : '';
    return '직전 같은 루틴 대비 ${progressSigned(change)} kg·회$percent · 훈련량 $direction';
  }
}

class _VolumeDetails extends StatelessWidget {
  const _VolumeDetails({super.key, required this.selected, this.prior});

  final SessionVolume selected;
  final SessionVolume? prior;

  @override
  Widget build(BuildContext context) {
    final total = selected.total;
    final visible = selected.exercises.where((item) => item.recorded > 0);
    final weighted = visible.where((item) => (item.volume ?? 0) > 0).toList();
    final others = visible.where((item) => (item.volume ?? 0) <= 0).toList();
    final previous = {
      for (final item in prior?.exercises ?? <ExerciseVolume>[]) item.id: item
    };
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: EdgeInsets.zero,
      title: Text(total > 0 ? '종목별 볼륨' : '종목별 수행'),
      children: [
        if (weighted.isNotEmpty) ...[
          VolumePie(
              fractions: [for (final item in weighted) item.volume! / total]),
          const SizedBox(height: 8),
          for (var i = 0; i < weighted.length; i++)
            _ExerciseDetails(
              item: weighted[i],
              previous: previous[weighted[i].id],
              fraction: weighted[i].volume! / total,
              colorIndex: i,
            ),
        ],
        if (others.isNotEmpty && weighted.isNotEmpty) const Divider(),
        for (final item in others)
          _ExerciseDetails(item: item, previous: previous[item.id]),
      ],
    );
  }
}

class _ExerciseDetails extends StatelessWidget {
  const _ExerciseDetails({
    required this.item,
    this.previous,
    this.fraction,
    this.colorIndex,
  });

  final ExerciseVolume item;
  final ExerciseVolume? previous;
  final double? fraction;
  final int? colorIndex;

  @override
  Widget build(BuildContext context) {
    final unit =
        switch (item.unit) { 'seconds' => '초', 'minutes' => '분', _ => '회' };
    final assist = item.kind == StrengthVolumeKind.assisted;
    final priorVolume = previous?.volume;
    final summary = fraction == null
        ? '${item.recorded}세트 · ${item.actual}$unit'
        : '${progressNumber(item.volume!)} kg·회 · ${(fraction! * 100).toStringAsFixed(1)}%';
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      leading: colorIndex == null
          ? null
          : Icon(Icons.circle,
              color:
                  progressChartColors[colorIndex! % progressChartColors.length],
              size: 14),
      title: Text(item.name),
      subtitle: Text(summary),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (priorVolume != null && item.volume != null)
          Text(
              '직전 ${progressNumber(priorVolume)} kg·회 · 이번 ${progressNumber(item.volume!)} kg·회 · ${progressSigned(item.volume! - priorVolume)} kg·회'),
        if (item.sets.isEmpty) const Text('세트별 기록을 확인할 수 없어요.'),
        for (final set in item.sets)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Text(
              '${set.number}세트 · '
              '${set.weight != null && set.weight! > 0 ? '${assist ? '보조 ' : item.perHand ? '한 손 ' : ''}${progressNumber(set.weight!)} kg × ' : ''}'
              '${set.actual}$unit · 강도 ${set.intensity ?? '미기록'}',
            ),
          ),
        const SizedBox(height: 8),
      ],
    );
  }
}
