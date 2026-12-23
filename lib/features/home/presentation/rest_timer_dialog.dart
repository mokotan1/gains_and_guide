import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class RestTimerDialog extends StatefulWidget {
  const RestTimerDialog({
    super.key,
    required this.owner,
    required this.isCurrent,
  });

  final String owner;
  final bool Function() isCurrent;

  @override
  State<RestTimerDialog> createState() => _RestTimerDialogState();
}

class _RestTimerDialogState extends State<RestTimerDialog> {
  static const _presets = [120, 180, 300];
  final _minutes = TextEditingController();
  final _seconds = TextEditingController();
  Timer? _ticker;
  int _selected = 180;
  int _remaining = 180;
  bool _editing = false;
  bool _interacted = false;
  String? _error;

  String get _key => 'rest_timer_seconds_${widget.owner}';

  @override
  void initState() {
    super.initState();
    _startTicker();
    unawaited(_restore());
  }

  Future<void> _restore() async {
    try {
      final value = (await SharedPreferences.getInstance()).getInt(_key);
      if (!mounted ||
          _interacted ||
          value == null ||
          value < 1 ||
          value > 5999) {
        return;
      }
      setState(() => _selected = _remaining = value);
      _startTicker();
    } catch (_) {
      // The countdown works even when local preferences are unavailable.
    }
  }

  Future<void> _remember(int value) async {
    final key = _key;
    try {
      await (await SharedPreferences.getInstance()).setInt(key, value);
    } catch (_) {
      // Keep the selected duration for the current rest.
    }
  }

  void _startTicker() {
    _ticker?.cancel();
    var lastTick = 0;
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!widget.isCurrent()) {
        _close();
        return;
      }
      // Check the workout even while the editor has paused the countdown.
      if (_editing) return;
      final elapsed = timer.tick - lastTick;
      lastTick = timer.tick;
      if (elapsed >= _remaining) {
        _close();
      } else {
        setState(() => _remaining -= elapsed);
      }
    });
  }

  void _close() {
    _ticker?.cancel();
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return;
    if (route.isCurrent) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).removeRoute(route);
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _minutes.dispose();
    _seconds.dispose();
    super.dispose();
  }

  void _edit() {
    _minutes.clear();
    _seconds.clear();
    setState(() {
      _interacted = true;
      _error = null;
      _editing = true;
    });
  }

  void _apply() {
    final minutes = _minutes.text.trim();
    final seconds = _seconds.text.trim();
    if (!RegExp(r'^[0-9]{0,2}$').hasMatch(minutes) ||
        !RegExp(r'^[0-9]{0,2}$').hasMatch(seconds) ||
        (int.tryParse(seconds) ?? 0) >= 60) {
      setState(() => _error = '분은 0~99, 초는 0~59 사이의 숫자를 입력하세요.');
      return;
    }
    final total =
        (int.tryParse(minutes) ?? 0) * 60 + (int.tryParse(seconds) ?? 0);
    if (total == 0) {
      setState(() => _error = '1초 이상 입력하세요.');
      return;
    }
    _select(total);
  }

  void _select(int duration) {
    if (!widget.isCurrent()) {
      _close();
      return;
    }
    setState(() {
      _interacted = true;
      _editing = false;
      _selected = _remaining = duration;
    });
    _startTicker();
    unawaited(_remember(duration));
  }

  Widget _field(TextEditingController controller, String unit,
      {bool first = false}) {
    return Expanded(
      child: TextField(
        controller: controller,
        autofocus: first,
        keyboardType: TextInputType.number,
        textInputAction: first ? TextInputAction.next : TextInputAction.done,
        onSubmitted: first ? null : (_) => _apply(),
        onChanged: (_) {
          if (_error != null) setState(() => _error = null);
        },
        textAlign: TextAlign.center,
        decoration: InputDecoration(
          border: const OutlineInputBorder(),
          suffixIcon: Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Text(unit, style: Theme.of(context).textTheme.bodyMedium),
          ),
          suffixIconConstraints: const BoxConstraints(),
          hintText: '0',
          contentPadding:
              const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      title: const Center(child: Text('휴식 타이머')),
      content: SizedBox(
        width: 280,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_editing) ...[
              Row(children: [
                _field(_minutes, '분', first: true),
                const SizedBox(width: 12),
                _field(_seconds, '초'),
              ]),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!,
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
            ] else ...[
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${_remaining ~/ 60}:${(_remaining % 60).toString().padLeft(2, '0')}',
                  style: TextStyle(
                    fontSize: 60,
                    fontWeight: FontWeight.bold,
                    color: Theme.of(context).colorScheme.primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: [
                  for (final duration in _presets)
                    ChoiceChip(
                      label: Text('${duration ~/ 60}분'),
                      selected: _selected == duration,
                      showCheckmark: false,
                      onSelected: (_) => _select(duration),
                    ),
                ],
              ),
              TextButton.icon(
                onPressed: _edit,
                icon: const Icon(Icons.edit_outlined, size: 20),
                label: const Text('직접 입력'),
              ),
            ],
          ],
        ),
      ),
      actions: _editing
          ? [
              TextButton(
                onPressed: () {
                  setState(() => _editing = false);
                  _startTicker();
                },
                child: const Text('취소'),
              ),
              FilledButton(onPressed: _apply, child: const Text('적용')),
            ]
          : [
              Center(
                  child:
                      TextButton(onPressed: _close, child: const Text('건너뛰기')))
            ],
    );
  }
}
