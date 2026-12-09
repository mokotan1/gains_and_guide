import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/domain/health/workout_timing.dart';
import '../../../core/theme/app_theme.dart';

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
    return SizedBox(
        width: double.infinity,
        child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppTheme.navy,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (timer != null)
                      Text('운동 시간 ${_elapsed(timer)}',
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(color: Colors.white))
                    else
                      const Text('운동 타이머',
                          style: TextStyle(color: Colors.white)),
                    FilledButton.icon(
                      onPressed: widget.onToggle,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.accent,
                        foregroundColor: AppTheme.navy,
                        disabledBackgroundColor: const Color(0xFF2C4847),
                        disabledForegroundColor: const Color(0xFFBBC9C4),
                      ),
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
                        color: Colors.white,
                        onPressed: widget.onReset,
                      ),
                  ],
                ))));
  }
}
