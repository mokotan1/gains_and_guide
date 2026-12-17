import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../nutrition/application/nutrition_providers.dart';
import '../../domain/cardio_progress.dart';
import 'progress_charts.dart';

class CardioMetrics extends StatelessWidget {
  const CardioMetrics(this.record, {super.key});
  final CardioMeasurement record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final minutes = record.minutes;
    final rpe = record.rpe;
    Widget metric(
        IconData icon, String title, double? value, String unit, Color color) {
      final formatted = value == null ? '—' : '${progressNumber(value)} $unit';
      return Semantics(
        label: '$title ${value == null ? "미기록" : formatted}',
        excludeSemantics: true,
        child: Row(children: [
          Icon(icon, size: 22, color: value == null ? colors.outline : color),
          const SizedBox(width: 8),
          Expanded(child: Text(title, style: theme.textTheme.labelSmall)),
          const SizedBox(width: 4),
          Expanded(
              child: FittedBox(
                  alignment: Alignment.centerRight,
                  fit: BoxFit.scaleDown,
                  child: Text(formatted,
                      style: theme.textTheme.titleSmall?.copyWith(
                          color: value == null
                              ? colors.outline
                              : colors.onSurface)))),
        ]),
      );
    }

    final stats = Column(mainAxisSize: MainAxisSize.min, children: [
      if (record.localId case final id?)
        Consumer(builder: (context, ref, _) {
          final kcal = ref
              .watch(recordedActivityEnergyProvider(record.date))
              .asData
              ?.value
              .app
              .cardioKcalById[id];
          if (kcal == null) return const SizedBox.shrink();
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: metric(Icons.local_fire_department_rounded, '예상 소모',
                kcal.roundToDouble(), 'kcal', colors.primary),
          );
        }),
      metric(
          Icons.route_rounded, '거리', record.distance, 'km', colors.secondary),
      const SizedBox(height: 10),
      metric(Icons.favorite_rounded, '평균 심박', record.heartRate, 'bpm',
          colors.primary),
      const SizedBox(height: 10),
      metric(Icons.signal_cellular_alt_rounded, '체감 강도', rpe, '/ 10',
          colors.secondary),
      const SizedBox(height: 6),
      Row(children: [
        for (var i = 0; i < 10; i++)
          Expanded(
              child: Container(
            height: 6,
            margin: EdgeInsets.only(right: i == 9 ? 0 : 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(2),
              color: colors.outlineVariant,
            ),
            clipBehavior: Clip.antiAlias,
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: ((rpe ?? 0) - i).clamp(0, 1).toDouble(),
              child: ColoredBox(color: colors.secondary),
            ),
          ))
      ]),
    ]);
    final time = minutes == null ? '—' : '${progressNumber(minutes)} 분';
    return LayoutBuilder(builder: (context, box) {
      final stacked =
          box.maxWidth < MediaQuery.textScalerOf(context).scale(280);
      final size = stacked ? 128.0 : math.min(128.0, box.maxWidth * .38);
      final clock = Semantics(
        label: '운동 시간 ${minutes == null ? "미기록" : time}',
        excludeSemantics: true,
        child: SizedBox.square(
            dimension: size,
            child: CustomPaint(
              painter: _MinuteDial(minutes, colors),
              child: Padding(
                  padding: EdgeInsets.all(size * .18),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.timer_outlined,
                          size: 22, color: colors.secondary),
                      Text(time, style: theme.textTheme.headlineSmall),
                      Text('운동 시간', style: theme.textTheme.labelSmall),
                    ]),
                  )),
            )),
      );
      return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: stacked
              ? Column(children: [clock, const SizedBox(height: 14), stats])
              : Row(children: [
                  clock,
                  const SizedBox(width: 16),
                  Expanded(child: stats)
                ]));
    });
  }
}

class _MinuteDial extends CustomPainter {
  const _MinuteDial(this.minutes, this.colors);
  final double? minutes;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2 - 4;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..color = colors.outlineVariant;
    canvas.drawCircle(center, radius, paint);
    if (minutes != null && minutes! > 0) {
      final remainder = minutes! % 60;
      paint
        ..strokeCap = StrokeCap.round
        ..color = colors.secondary;
      canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          -math.pi / 2,
          2 * math.pi * (remainder == 0 ? 1 : remainder / 60),
          false,
          paint);
    }
    paint
      ..color = colors.outline
      ..strokeWidth = 1.2;
    for (var i = 0; i < 12; i++) {
      final angle = math.pi * i / 6;
      canvas.drawLine(center + Offset.fromDirection(angle, radius - 7),
          center + Offset.fromDirection(angle, radius - 10), paint);
    }
  }

  @override
  bool shouldRepaint(_MinuteDial old) =>
      minutes != old.minutes || colors != old.colors;
}
