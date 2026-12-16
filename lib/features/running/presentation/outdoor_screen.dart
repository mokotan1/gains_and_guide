import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/presentation/app_card.dart';
import '../../../core/theme/app_theme.dart';
import '../../home/presentation/perceived_effort_picker.dart';
import '../domain/run_record.dart';
import 'route_map.dart';

class OutdoorScreen extends StatefulWidget {
  const OutdoorScreen({super.key, required this.id, this.weightKg});

  /// Account-scoped id, retained until the caller durably saves the record.
  final String id;
  final double? weightKg;
  static const _gps = MethodChannel('gains_guide/run_gps');

  static Future<String?> pendingId() async {
    try {
      final status = await _gps
          .invokeMapMethod<String, dynamic>('status', {'metadataOnly': true});
      return status?['id'] as String?;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<void> clear(String id) async {
    try {
      await _gps.invokeMethod<void>('clear', {'id': id});
    } on MissingPluginException {
      // Manual input on platforms without a native recorder.
    }
  }

  @override
  State<OutdoorScreen> createState() => _OutdoorScreenState();
}

class _OutdoorScreenState extends State<OutdoorScreen>
    with WidgetsBindingObserver {
  Timer? _poll;
  bool _busy = true, _reading = false, _autoPause = false, _manual = false;
  int _request = 0;
  String? _error;
  Map<String, dynamic>? _session;
  List<Map<String, dynamic>> _points = const [];
  final _course = TextEditingController();
  final _minutes = TextEditingController();
  final _seconds = TextEditingController();
  final _km = TextEditingController();
  final _form = GlobalKey<FormState>();
  int? _rpe;

  String? get _state => _session?['state'] as String?;
  bool get _finished => _state == 'finished';
  bool get _live => _session != null && !_finished;
  bool get _paused => _state == 'paused' || _state == 'interrupted';
  int get _elapsed => (_session?['seconds'] as num?)?.toInt() ?? 0;
  double get _metres => (_session?['distance'] as num?)?.toDouble() ?? 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sync('status');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_live && !_busy) _sync('status');
    } else {
      _poll?.cancel();
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    for (final c in [_course, _minutes, _seconds, _km]) {
      c.dispose();
    }
    super.dispose();
  }

  // Native state is authoritative. A control action supersedes an in-flight
  // poll, and a late reply must never roll the UI back to a prior state.
  Future<void> _sync(String action) async {
    final polling = action == 'status';
    if (polling && _reading) return;
    final token = ++_request;
    _reading = polling;
    _poll?.cancel();
    if (!polling) setState(() => _busy = true);
    try {
      final next = await OutdoorScreen._gps.invokeMapMethod<String, dynamic>(
        action,
        {'id': widget.id, if (action == 'start') 'autoPause': _autoPause},
      );
      if (!mounted || token != _request) return;
      if (action == 'clear') {
        _session = null;
        Navigator.pop(context);
        return;
      }
      if (next != null && next['id'] != widget.id) {
        _session = null;
        _points = const [];
        _error = '다른 러닝이 남아 있어요. 기존 러닝을 먼저 마쳐 주세요.';
        return;
      }
      if (next == null && (_live || !polling)) {
        _error = 'GPS 연결이 끊어졌어요. 마지막 측정값을 확인해 주세요.';
        if (_live) _session = {...?_session, 'state': 'finished'};
        return;
      }
      _error = null;
      _session = next;
      _points = [
        for (final point in (next?['points'] as List?) ?? const [])
          if (point is Map) Map<String, dynamic>.from(point),
      ];
    } on MissingPluginException {
      if (token == _request) {
        _error = '이 기기에서는 GPS를 사용할 수 없어요. 시간과 거리를 직접 입력해 주세요.';
      }
    } on PlatformException catch (e) {
      if (token == _request) {
        _error = e.message ?? '위치 권한과 GPS 설정을 확인해 주세요.';
      }
    } finally {
      if (mounted && token == _request) {
        _reading = false;
        setState(() => _busy = false);
        if (_live &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          _poll = Timer(const Duration(seconds: 2), () => _sync('status'));
        }
      }
    }
  }

  Future<bool> _confirm(String title, String detail, String label) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(title),
            content: Text(detail),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('취소')),
              FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(label)),
            ],
          ),
        ) ==
        true;
  }

  Future<void> _discard() async {
    if (await _confirm('러닝 기록을 버릴까요?', '측정한 시간과 이동 경로가 삭제됩니다.', '버리기') &&
        mounted) {
      await _sync('clear');
    }
  }

  Future<void> _leave() async {
    if (_busy) return;
    if (_manual) {
      setState(() => _manual = false);
      return;
    }
    if (await _confirm(
            '나중에 이어서 볼까요?',
            _live && !_paused
                ? '화면을 나가도 GPS 측정이 계속됩니다.'
                : '이 기록은 저장하기 전까지 기기에 임시 보관됩니다.',
            '화면 닫기') &&
        mounted) {
      Navigator.pop(context);
    }
  }

  Future<void> _finish() async {
    if (await _confirm('러닝을 마칠까요?', 'GPS 측정을 종료하고 결과를 확인합니다.', '측정 종료') &&
        mounted) {
      await _sync('finish');
    }
  }

  String? get _courseName =>
      _course.text.trim().isEmpty ? null : _course.text.trim();

  RunRecord _record() {
    final start = _session?['startedAt'] as int?,
        end = _session?['endedAt'] as int?;
    return RunRecord(
      kind: RunKind.outdoor,
      segments: [
        RunSegment(seconds: _elapsed, metres: _metres > 0 ? _metres : null)
      ],
      points: _points,
      startedAt:
          start == null ? null : DateTime.fromMillisecondsSinceEpoch(start),
      endedAt: end == null ? null : DateTime.fromMillisecondsSinceEpoch(end),
      course: _courseName,
      rpe: _rpe,
    );
  }

  void _save() {
    if (!_manual) {
      Navigator.pop(context, _record());
      return;
    }
    if (!_form.currentState!.validate()) return;
    final km = double.tryParse(_km.text.trim().replaceAll(',', '.'));
    final duration =
        int.parse(_minutes.text) * 60 + (int.tryParse(_seconds.text) ?? 0);
    Navigator.pop(
        context,
        RunRecord(
          kind: RunKind.outdoor,
          segments: [
            RunSegment(seconds: duration, metres: km == null ? null : km * 1000)
          ],
          course: _courseName,
          rpe: _rpe,
        ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final recording = _session != null;
    return PopScope<RunRecord>(
      canPop: !recording && !_manual && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_finished ? '러닝 결과' : '실외 러닝'),
          actions: [
            if (recording)
              IconButton(
                  onPressed: _busy ? null : _discard,
                  tooltip: '러닝 기록 버리기',
                  icon: const Icon(Icons.delete_outline)),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Column(children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_error != null && !_manual) ...[
                            Text(_error!,
                                style: theme.textTheme.bodySmall
                                    ?.copyWith(color: theme.colorScheme.error)),
                            const SizedBox(height: 12),
                          ],
                          if (_manual)
                            _manualFields()
                          else if (!recording)
                            _setup()
                          else
                            ..._livePanels(theme),
                          if (_manual || _finished) ...[
                            const SizedBox(height: 12),
                            AppCard(
                                child: Column(children: [
                              TextField(
                                controller: _course,
                                maxLength: 100,
                                decoration: const InputDecoration(
                                    labelText: '코스 이름 (선택)',
                                    hintText: '예) 한강 공원'),
                              ),
                              const SizedBox(height: 8),
                              PerceivedEffortPicker(
                                prompt: EffortPrompt.cardio,
                                selected: _rpe,
                                onSelected: (value) => setState(
                                    () => _rpe = _rpe == value ? null : value),
                              ),
                            ])),
                          ],
                        ]),
                  ),
                ),
                Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                    child: SizedBox(width: double.infinity, child: _actions())),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  Widget _setup() {
    return AppCard(
      title: 'GPS로 달리기',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('정확한 위치를 허용하면 거리와 페이스, 1km 구간을 자동으로 기록해요.'),
          const SizedBox(height: 12),
          Text('화면이 꺼져도 측정은 계속돼요. 이동 경로는 이 기기에만 저장해요.',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 16),
          const Divider(),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title:
                Text('자동 일시정지', style: Theme.of(context).textTheme.titleSmall),
            subtitle: Text('멈춰 있는 시간을 제외해요.',
                style: Theme.of(context).textTheme.bodySmall),
            value: _autoPause,
            onChanged:
                _busy ? null : (value) => setState(() => _autoPause = value),
          ),
        ],
      ),
    );
  }

  Widget _manualFields() {
    return AppCard(
      title: '러닝 직접 입력',
      child: Form(
        key: _form,
        child: Column(children: [
          TextFormField(
            controller: _minutes,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '운동 시간 (분)'),
            validator: (value) {
              final m = int.tryParse(value ?? '');
              final s = int.tryParse(_seconds.text) ?? 0;
              if (m == null ||
                  m < 0 ||
                  m > 1440 ||
                  m * 60 + s <= 0 ||
                  m * 60 + s > 86400) {
                return '1초~24시간을 입력해 주세요.';
              }
              return null;
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _seconds,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: '추가 시간 (초, 선택)'),
            validator: (value) {
              if (value == null || value.isEmpty) return null;
              final s = int.tryParse(value);
              return s == null || s < 0 || s > 59 ? '0~59초를 입력해 주세요.' : null;
            },
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _km,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: '거리 (km, 선택)'),
            validator: (value) {
              if (value == null || value.trim().isEmpty) return null;
              final km = double.tryParse(value.trim().replaceAll(',', '.'));
              return km == null || !km.isFinite || km <= 0 || km > 1000
                  ? '거리를 확인해 주세요.'
                  : null;
            },
          ),
        ]),
      ),
    );
  }

  Widget _actions() {
    if (_manual || _finished) {
      return FilledButton(
        onPressed: _busy || (_finished && _elapsed == 0) ? null : _save,
        child: const Text('기록 확인'),
      );
    }
    if (!_live) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextButton(
          onPressed: _busy ? null : () => setState(() => _manual = true),
          child: const Text('시간과 거리 직접 입력'),
        ),
        FilledButton.icon(
          onPressed: _busy ? null : () => _sync('start'),
          icon: const Icon(Icons.play_arrow_rounded),
          label: const Text('GPS 러닝 시작'),
        ),
      ]);
    }
    return Row(children: [
      Expanded(
          child: FilledButton(
        onPressed: _busy ? null : () => _sync(_paused ? 'resume' : 'pause'),
        child: Text(_paused ? '다시 시작' : '일시정지', textAlign: TextAlign.center),
      )),
      const SizedBox(width: 8),
      Expanded(
          child: OutlinedButton(
        onPressed: _busy || _elapsed == 0 ? null : _finish,
        child: const Text('러닝 종료', textAlign: TextAlign.center),
      )),
    ]);
  }

  List<Widget> _livePanels(ThemeData theme) {
    final accuracy = _session?['accuracy'] as num?;
    final speed = _session?['speed'] as num?;
    final state = switch (_state) {
      'interrupted' => '중단된 기록을 복구했어요',
      'paused' => '일시정지',
      'autoPaused' => '자동 일시정지',
      'finished' => '측정 완료',
      _ when accuracy == null => 'GPS 수신 대기',
      _ => 'GPS 오차 약 ${accuracy.round()}m',
    };
    final record = _elapsed > 0 ? _record() : null;
    final kcal = record?.estimatedKcal(widget.weightKg);
    final splits = record?.splits ?? const <RunSegment>[];
    return [
      DecoratedBox(
        decoration: BoxDecoration(
            color: AppTheme.navy, borderRadius: BorderRadius.circular(18)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
          child: Column(children: [
            Text(state,
                style:
                    theme.textTheme.bodySmall?.copyWith(color: Colors.white)),
            const SizedBox(height: 8),
            Text('${(_metres / 1000).toStringAsFixed(2)} km',
                style: theme.textTheme.headlineMedium
                    ?.copyWith(color: AppTheme.accent, fontSize: 38)),
            const SizedBox(height: 16),
            Row(children: [
              _metric('운동 시간', runTime(_elapsed)),
              _metric(
                  '평균 /km',
                  _metres > 0 && record != null
                      ? record.segments.first.pace
                      : '—'),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              _metric(
                  _finished ? '평균 km/h' : '현재 km/h',
                  (_finished
                              ? record?.averageSpeed
                              : _state == 'running'
                                  ? speed
                                  : 0)
                          ?.toStringAsFixed(1) ??
                      '—'),
              if (kcal != null)
                _metric('추정 kcal', '${kcal.round()}')
              else
                _metric(
                    '누적 상승',
                    record?.ascent == null
                        ? '—'
                        : '${record!.ascent!.round()} m'),
            ]),
          ]),
        ),
      ),
      if (_finished && _elapsed == 0)
        const Text('운동 시간이 없어요. 상단의 휴지통으로 빈 기록을 지워 주세요.')
      else if (_finished && _metres == 0)
        const Text('측정된 거리가 없어 시간만 기록됩니다.'),
      if (_points.isNotEmpty) ...[
        const SizedBox(height: 12),
        AppCard(child: RouteMap(points: _points)),
      ],
      if (splits.isNotEmpty) ...[
        const SizedBox(height: 12),
        AppCard(
          title: '구간별 페이스',
          child: Column(children: [
            const Row(children: [
              Expanded(child: Text('구간')),
              Expanded(child: Text('시간', textAlign: TextAlign.end)),
              Expanded(child: Text('분/km', textAlign: TextAlign.end)),
            ]),
            for (var i = 0; i < splits.length; i++) ...[
              const Divider(height: 16),
              Row(children: [
                Expanded(
                    child: Text((splits[i].metres ?? 0) < 1000
                        ? '${splits[i].metres?.round()} m'
                        : '${i + 1} km')),
                Expanded(
                    child: Text(runTime(splits[i].seconds),
                        textAlign: TextAlign.end)),
                Expanded(child: Text(splits[i].pace, textAlign: TextAlign.end)),
              ]),
            ],
          ]),
        ),
      ],
    ];
  }

  Widget _metric(String label, String value) => Expanded(
        child: Column(children: [
          Text(label,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: const Color(0xFFC8DFDA))),
          FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(value,
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(color: Colors.white))),
        ]),
      );
}
