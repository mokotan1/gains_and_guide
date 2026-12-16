import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/domain/health/workout_timing.dart';
import '../../../core/presentation/app_card.dart';
import '../../../core/theme/app_theme.dart';
import '../../home/presentation/perceived_effort_picker.dart';
import '../domain/run_record.dart';

part 'indoor_live.dart';

enum _Metric {
  minutes('분', 0, 1440, integer: true),
  seconds('초', 0, 59, integer: true),
  speed('속도 km/h', 0.1, 100),
  incline('경사 %', -50, 100),
  inclineLevel('경사 레벨', 0, 100),
  level('레벨', 0, 100),
  resistance('저항', 0, 100),
  rpm('RPM', 0, 500),
  watts('출력 W', 0, 5000),
  floors('층수', 0, 10000),
  metres('거리 m', 0.1, 1000000),
  km('기기 표시 거리 km (선택)', .001, 1000);

  const _Metric(this.label, this.min, this.max, {this.integer = false});
  final String label;
  final num min, max;
  final bool integer;

  double? parse(String? raw) {
    final s = (raw ?? '').trim().replaceAll(',', '.');
    final value = integer ? int.tryParse(s)?.toDouble() : double.tryParse(s);
    if (value == null || !value.isFinite || value < min || value > max) {
      return null;
    }
    return value;
  }
}

List<_Metric> _metrics(RunKind kind, bool level) => switch (kind) {
      RunKind.treadmill => [
          _Metric.speed,
          level ? _Metric.inclineLevel : _Metric.incline
        ],
      RunKind.stairs => [_Metric.level, _Metric.floors],
      RunKind.cycle => [_Metric.resistance, _Metric.rpm, _Metric.watts],
      RunKind.elliptical => [_Metric.resistance, _Metric.incline],
      RunKind.rowing => [_Metric.metres],
      RunKind.other => [_Metric.level],
      RunKind.outdoor => throw ArgumentError('실외 운동은 GPS 화면에서 기록해 주세요.'),
    };

String _number(num value) =>
    value % 1 == 0 ? value.toInt().toString() : value.toString();

// Keep incomplete input (including a trailing decimal) while editing a row.
class _Draft {
  _Draft([RunSegment? segment]) {
    if (segment == null) return;
    for (final entry in {
      _Metric.minutes: segment.seconds ~/ 60,
      _Metric.seconds: segment.seconds % 60,
      _Metric.speed: segment.speed,
      _Metric.incline: segment.incline,
      _Metric.inclineLevel: segment.level,
      _Metric.level: segment.level,
      _Metric.resistance: segment.level,
      _Metric.rpm: segment.rpm,
      _Metric.watts: segment.watts,
      _Metric.floors: segment.floors,
      _Metric.metres: segment.metres,
    }.entries) {
      if (entry.value != null) fields[entry.key] = _number(entry.value!);
    }
  }

  final fields = <_Metric, String>{};
  _Draft copy() => _Draft()..fields.addAll(fields);
  double? value(_Metric key) => key.parse(fields[key]);
  int get seconds =>
      (value(_Metric.minutes)?.toInt() ?? 0) * 60 +
      (value(_Metric.seconds)?.toInt() ?? 0);

  RunSegment segment(List<_Metric> metrics, {int? elapsed}) {
    double? read(_Metric metric) =>
        metrics.contains(metric) ? value(metric) : null;
    return RunSegment(
      seconds: elapsed ?? seconds,
      speed: read(_Metric.speed),
      incline: read(_Metric.incline),
      level: read(_Metric.level) ??
          read(_Metric.inclineLevel) ??
          read(_Metric.resistance),
      rpm: read(_Metric.rpm),
      watts: read(_Metric.watts),
      floors: read(_Metric.floors),
      metres: read(_Metric.metres),
    );
  }
}

class IndoorScreen extends StatefulWidget {
  const IndoorScreen({
    super.key,
    required this.kind,
    this.previous,
    this.plan,
    this.planOnly = false,
    this.weightKg,
    this.now = DateTime.now,
  });

  final RunKind kind;
  final RunRecord? previous, plan;
  final double? weightKg;
  final bool planOnly;
  final DateTime Function() now;

  @override
  State<IndoorScreen> createState() => _IndoorScreenState();
}

class _IndoorScreenState extends State<IndoorScreen> {
  List<_Draft> _rows = [_Draft()];
  bool _level = false;
  int? _rpe;
  String _km = '';
  RunRecord? _measured;
  final _scroll = ScrollController();
  List<_Metric> get _visible => _metrics(widget.kind, _level);

  @override
  void initState() {
    super.initState();
    final plan = widget.plan;
    if (plan != null && plan.kind == widget.kind) _load(plan);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _load(RunRecord record) {
    if (record.segments.isEmpty) return;
    _rows = record.segments.map(_Draft.new).toList();
    _level = widget.kind == RunKind.treadmill &&
        record.segments.any((s) => s.level != null);
  }

  int get _seconds => _rows.fold(0, (n, row) => n + row.seconds);
  String? _error({bool live = false}) {
    for (final (index, row) in _rows.indexed) {
      for (final metric in [_Metric.minutes, _Metric.seconds, ..._visible]) {
        if ((row.fields[metric]?.trim().isNotEmpty ?? false) &&
            row.value(metric) == null) {
          return '${index + 1}구간 ${metric.label}에 ${metric.min}~${metric.max} 사이의 ${metric.integer ? '정수' : '숫자'}를 입력해 주세요.';
        }
      }
      if (row.seconds == 0 && (!live || _rows.length > 1)) {
        return '${index + 1}구간의 시간을 입력해 주세요.';
      }
      if (live &&
          widget.kind == RunKind.treadmill &&
          row.value(_Metric.speed) == null) {
        return '${index + 1}구간의 시작 속도를 먼저 입력해 주세요.';
      }
    }
    if (_seconds > 86400) return '전체 운동 시간은 24시간까지 기록할 수 있어요.';
    if (_km.trim().isNotEmpty && _Metric.km.parse(_km) == null) {
      return '기기 표시 거리는 0.001~1000km 범위로 입력해 주세요.';
    }
    return null;
  }

  RunRecord _record() {
    final timed = _measured?.seconds == _seconds ? _measured : null;
    return RunRecord(
      kind: widget.kind,
      segments: [for (final row in _rows) row.segment(_visible)],
      startedAt: timed?.startedAt,
      endedAt: timed?.endedAt,
      rpe: _rpe,
      machineKm: _Metric.km.parse(_km),
    );
  }

  bool _check({bool live = false}) {
    FocusScope.of(context).unfocus();
    final message = _error(live: live);
    if (message == null) return true;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
    return false;
  }

  Future<void> _start() async {
    if (!_check(live: true)) return;
    final live = await Navigator.of(context).push<RunRecord>(MaterialPageRoute(
      builder: (_) => _LiveIndoor(
        kind: widget.kind,
        rows: _rows,
        metrics: _visible,
        now: widget.now,
      ),
    ));
    if (!mounted || live == null) return;
    setState(() {
      _measured = live;
      _load(live);
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Widget _input(_Metric metric, _Draft? row) {
    final text = row == null ? _km : row.fields[metric] ?? '';
    return TextFormField(
      key: ValueKey(metric),
      initialValue: text,
      keyboardType: TextInputType.numberWithOptions(
          decimal: !metric.integer, signed: metric.min < 0),
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(
        labelText: metric.label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        hintText: metric.integer ? '0' : '—',
        errorText: text.trim().isNotEmpty && metric.parse(text) == null
            ? '${metric.min}~${metric.max}'
            : null,
      ),
      onChanged: (s) => setState(() {
        if (row == null) {
          _km = s;
        } else {
          row.fields[metric] = s;
        }
      }),
    );
  }

  Widget _editor(int index, _Draft row) {
    final metricList = [_Metric.minutes, _Metric.seconds, ..._visible];
    final metres = row.value(_Metric.metres);
    return Card(
      key: ObjectKey(row),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
                child: Text('${index + 1}구간',
                    style: Theme.of(context).textTheme.titleSmall)),
            IconButton(
              tooltip: '구간 복제',
              onPressed: () =>
                  setState(() => _rows.insert(index + 1, row.copy())),
              icon: const Icon(Icons.copy_outlined),
            ),
            if (_rows.length > 1)
              IconButton(
                tooltip: '구간 삭제',
                onPressed: () => setState(() => _rows.removeAt(index)),
                icon: const Icon(Icons.delete_outline),
              ),
          ]),
          const SizedBox(height: 6),
          LayoutBuilder(builder: (context, box) {
            final half = (box.maxWidth - 10) / 2;
            final single = half < MediaQuery.textScalerOf(context).scale(93);
            return Wrap(spacing: 10, runSpacing: 16, children: [
              for (final metric in metricList)
                SizedBox(
                  width: single ||
                          (metricList.length.isOdd && metric == metricList.last)
                      ? box.maxWidth
                      : half,
                  child: _input(metric, row),
                ),
            ]);
          }),
          if (metres != null && row.seconds > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                  '500m 페이스  ${runTime((row.seconds * 500 / metres).round())}'),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final previous = widget.previous;
    final preview = _error() == null ? _record() : null;
    final treadmill = widget.kind == RunKind.treadmill;
    final measured = _measured != null;
    return Scaffold(
      appBar: AppBar(
          title: Text('${widget.kind.label} ${widget.planOnly ? '계획' : '기록'}')),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: SingleChildScrollView(
              controller: _scroll,
              padding: const EdgeInsets.all(14),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Summary(
                      label:
                          measured ? '측정 완료 · 실제 기록 확인' : '${_rows.length}개 구간',
                      seconds: preview?.seconds ?? 0,
                      record: preview,
                      weightKg: widget.weightKg,
                    ),
                    const SizedBox(height: 12),
                    if (!widget.planOnly && !measured) ...[
                      FilledButton.tonalIcon(
                        onPressed: _start,
                        icon: const Icon(Icons.timer_outlined),
                        label: const Text('실시간 측정 시작'),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Wrap(
                        spacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                              widget.planOnly
                                  ? '목표 설정'
                                  : measured
                                      ? '구간 확인 및 수정'
                                      : '직접 입력',
                              style: Theme.of(context).textTheme.titleMedium),
                          if (!measured &&
                              previous != null &&
                              previous.kind == widget.kind &&
                              previous.segments.isNotEmpty)
                            TextButton.icon(
                              onPressed: () => setState(() => _load(previous)),
                              icon: const Icon(Icons.history),
                              label: const Text('이전 운동 불러오기'),
                            ),
                        ]),
                    if (treadmill)
                      Wrap(spacing: 8, children: [
                        for (final level in [false, true])
                          ChoiceChip(
                            label: Text(level ? '경사 레벨' : '경사율 %'),
                            selected: _level == level,
                            onSelected: (_) => setState(() => _level = level),
                          ),
                      ]),
                    const SizedBox(height: 8),
                    for (final (i, row) in _rows.indexed) _editor(i, row),
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      OutlinedButton.icon(
                        onPressed: () => setState(() => _rows.add(_Draft())),
                        icon: const Icon(Icons.add),
                        label: const Text('구간 추가'),
                      ),
                      if (_rows.length > 1)
                        TextButton.icon(
                          onPressed: () => setState(() {
                            _rows.addAll([for (final row in _rows) row.copy()]);
                          }),
                          icon: const Icon(Icons.repeat),
                          label: const Text('전체 한 번 더'),
                        ),
                    ]),
                    if (!widget.planOnly) ...[
                      const SizedBox(height: 18),
                      if (widget.kind != RunKind.stairs) ...[
                        _input(_Metric.km, null),
                        const SizedBox(height: 12),
                      ],
                      AppCard(
                        title: '체감 강도 (선택)',
                        child: PerceivedEffortPicker(
                          prompt: EffortPrompt.cardio,
                          selected: _rpe,
                          onSelected: (v) =>
                              setState(() => _rpe = _rpe == v ? null : v),
                        ),
                      ),
                    ],
                  ]),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(14, 8, 14, 8),
        child: FilledButton(
          onPressed: () {
            if (_check()) Navigator.of(context).pop(_record());
          },
          child: Text(widget.planOnly ? '계획 적용' : '확인하고 기록'),
        ),
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary(
      {required this.label, required this.seconds, this.record, this.weightKg});
  final String label;
  final int seconds;
  final RunRecord? record;
  final double? weightKg;

  @override
  Widget build(BuildContext context) {
    final km = record?.km;
    final average = record?.averageSpeed;
    final kcal = record?.estimatedKcal(weightKg);
    final details = [
      if (km != null)
        '${record?.machineKm != null ? '기기' : '거리'} ${km.toStringAsFixed(2)} km',
      if (average != null) '평균 ${average.toStringAsFixed(1)} km/h',
      if (kcal != null) '약 ${kcal.round()} kcal',
    ];
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
      decoration: BoxDecoration(
          color: AppTheme.navy, borderRadius: BorderRadius.circular(18)),
      child: Column(children: [
        Text(label, style: const TextStyle(color: Colors.white, fontSize: 16)),
        Text(runTime(seconds),
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: AppTheme.accent,
                  fontWeight: FontWeight.bold,
                )),
        if (details.isNotEmpty)
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            children: [
              for (final item in details)
                Text(item,
                    style: const TextStyle(color: Colors.white, fontSize: 16)),
            ],
          ),
      ]),
    );
  }
}
