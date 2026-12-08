import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

String progressNumber(num value) =>
    NumberFormat('#,##0.##', 'ko_KR').format(value);
String progressSigned(num value) =>
    '${value > 0 ? '+' : ''}${progressNumber(value)}';
String progressDay(String date) =>
    DateFormat('M/d').format(DateTime.parse(date));

const progressChartColors = [
  Color(0xff315cbb),
  Color(0xff237894),
  Color(0xff288472),
  Color(0xff7955aa),
  Color(0xffb65b2f),
  Color(0xff597338),
  Color(0xffa04778),
];

class ProgressPanel extends StatelessWidget {
  const ProgressPanel(this.title, this.children, {super.key});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              ...children,
            ],
          ),
        ),
      );
}

class ReportLineChart extends StatelessWidget {
  const ReportLineChart({
    super.key,
    required this.values,
    required this.dates,
    required this.unit,
    required this.seriesName,
  });

  final List<double> values;
  final List<String> dates;
  final String unit, seriesName;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final minValue = values.reduce(math.min);
    final maxValue = values.reduce(math.max);
    final labels = values.length == 1 ? [maxValue] : [maxValue, minValue];
    return Semantics(
      image: true,
      label:
          '$seriesName. ${List.generate(values.length, (i) => '${progressDay(dates[i])} ${progressNumber(values[i])} $unit').join(', ')}',
      child: ExcludeSemantics(
        child: Row(children: [
          SizedBox(
            height: 112,
            child: Column(
              mainAxisAlignment: labels.length == 1
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final value in labels)
                  Text(progressNumber(value),
                      style: Theme.of(context).textTheme.labelSmall),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: CustomPaint(
              size: const Size.fromHeight(128),
              painter: _LinePainter(values, minValue, maxValue, colors),
            ),
          ),
        ]),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  const _LinePainter(this.values, this.min, this.max, this.colors);

  final List<double> values;
  final double min, max;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size size) {
    const margin = 8.0;
    final width = size.width - 2 * margin;
    final height = size.height - 2 * margin;
    if (width <= 0 || height <= 0) return;
    final grid = Paint()..color = colors.outlineVariant;
    for (var index = 0; index < 3; index++) {
      final y = margin + height * index / 2;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final points = [
      for (var i = 0; i < values.length; i++)
        Offset(
          values.length == 1
              ? size.width / 2
              : margin + width * i / (values.length - 1),
          max == min
              ? size.height / 2
              : margin + height * (max - values[i]) / (max - min),
        ),
    ];
    final stroke = Paint()
      ..color = colors.primary
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 1; i < points.length; i++) {
      canvas.drawLine(points[i - 1], points[i], stroke);
    }
    final dot = Paint()..color = colors.primary;
    for (final point in points) {
      canvas.drawCircle(point, 4, dot);
    }
  }

  @override
  bool shouldRepaint(covariant _LinePainter oldDelegate) => true;
}

class VolumePie extends StatelessWidget {
  const VolumePie({super.key, required this.fractions});

  final List<double> fractions;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: Center(
          child: CustomPaint(
            size: const Size.square(136),
            painter: _PiePainter(fractions),
          ),
        ),
      );
}

class _PiePainter extends CustomPainter {
  const _PiePainter(this.fractions);

  final List<double> fractions;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    var start = -math.pi / 2;
    for (var i = 0; i < fractions.length; i++) {
      final sweep = fractions[i] * 2 * math.pi;
      canvas.drawArc(rect, start, sweep, true,
          Paint()..color = progressChartColors[i % progressChartColors.length]);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _PiePainter oldDelegate) => true;
}
