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
    final clock = Text(
      timer == null ? '운동 타이머' : '운동 시간 ${_elapsed(timer)}',
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
          color: Colors.white,
          fontFeatures: const [FontFeature.tabularFigures()]),
    );
    final toggle = FilledButton.icon(
      onPressed: widget.onToggle,
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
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
    );
    final reset = timer != null && !running;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.navy,
        borderRadius: BorderRadius.circular(12),
      ),
      child: LayoutBuilder(builder: (context, bounds) {
        final scaler = MediaQuery.textScalerOf(context);
        final compact = bounds.maxWidth >= scaler.scale(300) &&
            (timer == null || timer.elapsedAt(DateTime.now()).inHours < 1);
        if (compact && !reset) {
          return Row(children: [
            Expanded(child: clock),
            const SizedBox(width: 8),
            toggle
          ]);
        }
        final stackReset = reset && bounds.maxWidth < scaler.scale(96) + 112;
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              clock,
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: toggle),
                if (reset && !stackReset) ...[
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: '타이머 초기화',
                    icon: const Icon(Icons.restart_alt),
                    color: Colors.white,
                    onPressed: widget.onReset,
                  ),
                ],
              ]),
              if (stackReset)
                TextButton.icon(
                  onPressed: widget.onReset,
                  style: TextButton.styleFrom(foregroundColor: Colors.white),
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('타이머 초기화'),
                ),
            ]);
      }),
    );
  }
}
