import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/domain/health/workout_timing.dart';
import 'perceived_effort_picker.dart';

class CardioRecord {
  const CardioRecord(this.minutes, this.rpe, {this.interval});
  final int minutes;
  final int? rpe;
  final WorkoutInterval? interval;
}

/// The timer is a guide. Only the duration confirmed by the user is recorded.
class CardioRecordDialog extends StatefulWidget {
  const CardioRecordDialog({
    super.key,
    required this.name,
    required this.plannedMinutes,
    this.now = DateTime.now,
  });

  final String name;
  final int plannedMinutes;
  final DateTime Function() now;

  @override
  State<CardioRecordDialog> createState() => _CardioRecordDialogState();
}

class _CardioRecordDialogState extends State<CardioRecordDialog> {
  final _form = GlobalKey<FormState>();
  final _minutes = TextEditingController();
  late final DateTime _started;
  DateTime? _stopped;
  Timer? _timer;
  bool _confirming = false;
  int? _rpe;

  int get _elapsedSeconds =>
      (_stopped ?? widget.now()).difference(_started).inSeconds.clamp(0, 86400);
  int get _remaining =>
      (widget.plannedMinutes * 60 - _elapsedSeconds).clamp(0, 86400);

  @override
  void initState() {
    super.initState();
    _started = widget.now();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_remaining == 0) {
        _stop();
      } else {
        setState(() {});
      }
    });
  }

  void _stop() {
    _timer?.cancel();
    _stopped = widget.now();
    _minutes.text = '${_elapsedSeconds ~/ 60}';
    setState(() => _confirming = true);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _minutes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(_confirming ? '실제 유산소 기록' : '${widget.name} 중...'),
      content: SingleChildScrollView(
        child: _confirming
            ? Form(
                key: _form,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(
                      '계획 ${widget.plannedMinutes}분 · 타이머 ${_elapsedSeconds ~/ 60}분 ${_elapsedSeconds % 60}초'),
                  const Text('실제로 운동한 시간을 확인해 주세요. 기록은 분 단위로 저장합니다.'),
                  TextFormField(
                    controller: _minutes,
                    decoration:
                        const InputDecoration(labelText: '실제 운동 시간 (분)'),
                    keyboardType: TextInputType.number,
                    validator: (value) {
                      final minutes = int.tryParse(value ?? '');
                      return minutes == null || minutes < 1 || minutes > 1440
                          ? '1~1440분을 입력해 주세요.'
                          : null;
                    },
                  ),
                  const SizedBox(height: 14),
                  PerceivedEffortPicker(
                    prompt: EffortPrompt.cardio,
                    selected: _rpe,
                    onSelected: (value) =>
                        setState(() => _rpe = _rpe == value ? null : value),
                  ),
                  if (_rpe == null)
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text('잘 모르겠으면 시간만 기록해도 돼요.'),
                    ),
                ]),
              )
            : Column(mainAxisSize: MainAxisSize.min, children: [
                Text(
                    '${_remaining ~/ 60}:${(_remaining % 60).toString().padLeft(2, '0')}',
                    style: Theme.of(context).textTheme.displayMedium),
                Text('계획 ${widget.plannedMinutes}분'),
              ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('기록하지 않고 취소')),
        if (_confirming)
          FilledButton(
              onPressed: () {
                if (_form.currentState!.validate()) {
                  final minutes = int.parse(_minutes.text);
                  final stopped = _stopped!;
                  final interval =
                      stopped.difference(_started).inMinutes == minutes
                          ? WorkoutInterval(_started, stopped)
                          : null;
                  Navigator.pop(
                      context, CardioRecord(minutes, _rpe, interval: interval));
                }
              },
              child: const Text('확인하고 기록'))
        else
          FilledButton(onPressed: _stop, child: const Text('운동 종료')),
      ],
    );
  }
}
