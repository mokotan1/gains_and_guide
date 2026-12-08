import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/domain/health/workout_timing.dart';

class WorkoutTimerControls extends StatefulWidget {
  const WorkoutTimerControls({
    super.key,
    required this.timer,
    required this.onCheckpoint,
    required this.onToggle,
    required this.onReset,
  });

  final WorkoutTimer? timer;
  final Future<void> Function() onCheckpoint;
  final VoidCallback? onToggle;
  final VoidCallback? onReset;

  @override
  State<WorkoutTimerControls> createState() => _WorkoutTimerControlsState();
}

class _WorkoutTimerControlsState extends State<WorkoutTimerControls> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(WorkoutTimerControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  void _syncTicker() {
    if (widget.timer?.isRunning == true) {
      _ticker ??= Timer.periodic(const Duration(seconds: 1), (ticker) {
        if (ticker.tick % 15 == 0) unawaited(widget.onCheckpoint());
        setState(() {});
      });
    } else {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  String _elapsed(WorkoutTimer timer) {
    final duration = timer.elapsedAt(DateTime.now());
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return duration.inHours > 0
        ? '${duration.inHours}:$minutes:$seconds'
        : '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final timer = widget.timer;
    final running = timer?.isRunning == true;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      children: [
        if (timer != null)
          Text('운동 시간 ${_elapsed(timer)}',
              style: Theme.of(context).textTheme.titleMedium),
        OutlinedButton.icon(
          onPressed: widget.onToggle,
          icon: Icon(running ? Icons.pause : Icons.play_arrow),
          label: Text(timer == null
              ? '운동 시작'
              : running
                  ? '일시정지'
                  : '운동 계속'),
        ),
        if (timer != null && !running)
          IconButton(
            tooltip: '타이머 초기화',
            icon: const Icon(Icons.restart_alt),
            onPressed: widget.onReset,
          ),
      ],
    );
  }
}
