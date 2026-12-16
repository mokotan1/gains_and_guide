part of 'indoor_screen.dart';

class _LiveIndoor extends StatefulWidget {
  const _LiveIndoor({
    required this.kind,
    required this.rows,
    required this.metrics,
    required this.now,
  });

  final RunKind kind;
  final List<_Draft> rows;
  final List<_Metric> metrics;
  final DateTime Function() now;

  @override
  State<_LiveIndoor> createState() => _LiveIndoorState();
}

class _LiveIndoorState extends State<_LiveIndoor> {
  late WorkoutTimer _clockState;
  late final Timer _ticker;
  final _done = <RunSegment>[];
  late _Draft _current;
  int _since = 0, _planSince = 0, _index = 0;
  int? _lastChange;

  // The rower's metres and stepper's floor count are readings at the end
  // of an interval. Do not copy target readings into a measured result.
  late final _settings = widget.metrics
      .where((m) => m != _Metric.metres && m != _Metric.floors)
      .toList();

  @override
  void initState() {
    super.initState();
    _clockState = WorkoutTimer.start(widget.now());
    _current = widget.rows.first.copy();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_clockState.isRunning) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  int _elapsed(DateTime now) =>
      _clockState.elapsedAt(now).inSeconds.clamp(_since, 86400);

  RunRecord _result(DateTime now) {
    final elapsed = _elapsed(now);
    return RunRecord(
      kind: widget.kind,
      startedAt: _clockState.startedAt,
      endedAt: _clockState.isRunning ? now : _clockState.checkpoint,
      segments: [
        ..._done,
        if (elapsed > _since)
          _current.segment(_settings, elapsed: elapsed - _since),
      ],
    );
  }

  void _set(_Metric key, double value) {
    final rounded = double.parse(value.toStringAsFixed(2));
    if (rounded < key.min ||
        rounded > key.max ||
        _current.value(key) == rounded) {
      return;
    }
    final at = _elapsed(widget.now());
    setState(() {
      // The first tap ends the old segment. Further taps within two
      // active seconds adjust this new segment instead of creating slivers.
      if (_lastChange == null || at - _lastChange! > 2) _split(at);
      _lastChange = at;
      _current.fields[key] = _number(rounded);
    });
  }

  void _split(int at) {
    if (at <= _since) return;
    _done.add(_current.segment(_settings, elapsed: at - _since));
    _since = at;
  }

  void _advance() {
    final at = _elapsed(widget.now());
    setState(() {
      _split(at);
      _planSince = at;
      if (_index + 1 < widget.rows.length) {
        _current = widget.rows[++_index].copy();
      }
      _lastChange = at;
    });
  }

  String _describe(_Draft row) => [
        for (final key in widget.metrics)
          if (row.value(key) case final value?)
            switch (key) {
              _Metric.speed => '${_number(value)} km/h',
              _Metric.incline => '경사 ${_number(value)}%',
              _Metric.watts => '${_number(value)} W',
              _Metric.rpm => '${_number(value)} RPM',
              _Metric.metres => '${_number(value)} m',
              _Metric.floors => '${_number(value)}층',
              _ => '${key.label} ${_number(value)}',
            }
      ].join(' · ');

  Widget _control(_Metric key) {
    final value = _current.value(key);
    final step = switch (key) {
      _Metric.speed => 0.1,
      _Metric.incline => 0.5,
      _Metric.watts || _Metric.rpm => 5.0,
      _ => 1.0,
    };
    return Column(children: [
      Text(key.label, style: Theme.of(context).textTheme.bodySmall),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        IconButton.filledTonal(
          tooltip: '${key.label} 내리기',
          onPressed: (value ?? 0) - step < key.min
              ? null
              : () => _set(key, (value ?? 0) - step),
          icon: const Icon(Icons.remove),
        ),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(value == null ? '—' : _number(value),
                style: Theme.of(context).textTheme.headlineSmall),
          ),
        ),
        IconButton.filledTonal(
          tooltip: '${key.label} 올리기',
          onPressed: (value ?? 0) + step > key.max
              ? null
              : () => _set(key, (value ?? 0) + step),
          icon: const Icon(Icons.add),
        ),
      ]),
      if (key == _Metric.speed)
        Wrap(spacing: 6, children: [
          for (final s in [5, 7, 9, 11, 13])
            ActionChip(
              label: Text('$s'),
              tooltip: '속도 $s km/h',
              onPressed: () => _set(key, s.toDouble()),
            ),
        ]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now();
    final elapsed = _elapsed(now);
    final running = _clockState.isRunning;
    final currentTarget = widget.rows[_index];
    final remaining = currentTarget.seconds - (elapsed - _planSince);
    final hasNext = _index + 1 < widget.rows.length;
    final next = hasNext ? widget.rows[_index + 1] : null;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final discard = await showDialog<bool>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: const Text('측정한 기록을 버릴까요?'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(dialog),
                  child: const Text('돌아가기')),
              TextButton(
                  onPressed: () => Navigator.pop(dialog, true),
                  child: const Text('버리기')),
            ],
          ),
        );
        if (context.mounted && discard == true) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(widget.kind.label)),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(14),
            children: [
              _Summary(
                label: running ? '실시간 측정 중' : '일시정지',
                seconds: elapsed,
                record: elapsed > 0 ? _result(now) : null,
              ),
              const SizedBox(height: 12),
              AppCard(
                title: '${_done.length + 1}구간  ·  ${runTime(elapsed - _since)}',
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (currentTarget.seconds > 0)
                        Text(
                            remaining > 0
                                ? '목표까지 ${runTime(remaining)}'
                                : '목표 시간 달성',
                            style: TextStyle(
                                color:
                                    Theme.of(context).colorScheme.secondary)),
                      for (final metric in _settings)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: _control(metric),
                        ),
                      if (_settings.length != widget.metrics.length)
                        Text(
                            '${widget.metrics.last.label} 기록은 운동 종료 후 입력할 수 있어요.'),
                      if (next != null)
                        Text('다음  ${runTime(next.seconds)}  ${_describe(next)}',
                            style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: elapsed > _since ? _advance : null,
                        child: Text(hasNext ? '다음 설정 적용' : '구간 나누기'),
                      ),
                    ]),
              ),
              for (final (i, segment) in _done.indexed.toList().reversed)
                ListTile(
                  title: Text('${i + 1}구간  ·  ${runTime(segment.seconds)}'),
                  subtitle: Text(_describe(_Draft(segment))),
                ),
            ],
          ),
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Row(children: [
            Expanded(
                child: FilledButton(
              onPressed: () => setState(() {
                _clockState = _clockState.toggleAt(widget.now());
              }),
              child: Text(running ? '일시정지' : '계속하기'),
            )),
            const SizedBox(width: 8),
            Expanded(
                child: OutlinedButton(
              onPressed: elapsed > 0
                  ? () => Navigator.pop(context, _result(widget.now()))
                  : null,
              child: const Text('운동 종료'),
            )),
          ]),
        ),
      ),
    );
  }
}
