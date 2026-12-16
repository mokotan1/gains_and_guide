import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'progress_charts.dart';

const phaseColors = [Color(0xff7050a6), Color(0xff117665), Color(0xffb43d1a)];

class RoutineChart extends StatelessWidget {
  const RoutineChart(this.labels, this.series, this.unit,
      {this.selection = 0,
      this.steps = false,
      this.bars = false,
      this.recovery = false,
      this.minimum = const [],
      super.key});
  final List<String> labels;
  final List<List<double?>> series;
  final String unit;
  final int selection;
  final bool steps, bars, recovery;
  final List<double?> minimum;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final values = series.expand((a) => a).nonNulls;
    if (values.isEmpty) {
      return const Padding(
          padding: EdgeInsets.symmetric(vertical: 20),
          child: Text('비교할 기록을 기다리고 있어요.'));
    }
    final ink = colors.onSurface;
    final palette = series.length == 1
        ? [colors.secondary]
        : colors.brightness == Brightness.light
            ? phaseColors
            : const [Color(0xffd7baff), Color(0xff93dbc6), Color(0xffffb693)];
    return Semantics(
        image: true,
        label: [
          for (final (i, line) in series.indexed)
            '${series.length == 3 ? ["5+", "3+", "1+"][i] : ""} ${[
              for (final (j, v) in line.indexed)
                "${labels[j]} ${v == null ? "미기록" : "${progressNumber(v)} $unit"}"
            ].join(", ")}'
        ].join('. '),
        child: Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 8),
            child: CustomPaint(
                size: const Size.fromHeight(182),
                painter: _Plot(this, ink, palette,
                    Theme.of(context).textTheme.bodySmall?.fontFamily))));
  }
}

class _Plot extends CustomPainter {
  final RoutineChart chart;
  final Color ink;
  final String? family;
  final List<Color> colors;
  _Plot(this.chart, this.ink, this.colors, this.family);
  @override
  void paint(Canvas canvas, Size size) {
    final bars = chart.bars, n = chart.labels.length;
    final values = [
      ...chart.series.expand((a) => a).nonNulls,
      ...chart.minimum.nonNulls
    ];
    final low = values.reduce(math.min), high = values.reduce(math.max);
    final pad = high == low ? math.max(.5, high * .04) : 0.0;
    final bottom = bars ? 0.0 : math.max(0.0, low - pad);
    final top = math.max(high + pad, bottom + .01);
    const base = 148.0;
    const leftGap = 47.0;
    final dx = bars
        ? size.width / n
        : (size.width - leftGap - 24) / math.max(1, n - 1);
    double x(int i) => n == 1
        ? size.width / 2
        : bars
            ? (i + .5) * dx
            : leftGap + i * dx;
    double y(double v) => base - 119 * (v - bottom) / (top - bottom);
    final pen = Paint()..strokeCap = StrokeCap.round;
    void text(String s, double x, double y, Color c,
        {bool bold = false, double? limit}) {
      final p = TextPainter(
          text: TextSpan(
              text: s,
              style: TextStyle(
                  fontFamily: family,
                  color: c,
                  fontSize: 13,
                  fontWeight: bold ? FontWeight.w700 : FontWeight.w500)),
          textDirection: TextDirection.ltr)
        ..layout();
      final scale = math.min(1.0, (limit ?? size.width) / math.max(1, p.width));
      canvas.save();
      canvas.translate(
          (x - p.width * scale / 2).clamp(0.0, size.width - p.width * scale),
          y - p.height * scale / 2);
      canvas.scale(scale);
      p.paint(canvas, Offset.zero);
      canvas.restore();
      p.dispose();
    }

    for (int k = 0; k <= 3; k++) {
      final v = bottom + (top - bottom) * k / 3;
      final py = y(v);
      pen
        ..color = ink.withValues(alpha: .14)
        ..strokeWidth = 1;
      for (double i = bars ? 0 : 41; i < size.width; i += 7) {
        canvas.drawLine(Offset(i, py), Offset(i + 3, py), pen);
      }
      if (!bars && (k == 0 || k == 3)) {
        text(progressNumber(v), 16, py, ink, limit: 34);
      }
    }
    for (int j = 0; j < n; j++) {
      text(chart.labels[j], x(j), 173, ink,
          bold: j == n - 1, limit: n == 1 ? size.width : dx - 2);
    }
    for (final i in [
      ...List.generate(chart.series.length, (i) => i)
          .where((i) => i != chart.selection),
      chart.selection
    ]) {
      final color = colors[i], active = i == chart.selection;
      Offset? last;
      for (final (j, v) in chart.series[i].indexed) {
        if (v == null) {
          last = null;
          continue;
        }
        final point = Offset(x(j), y(v));
        if (bars) {
          final w = math.min(50.0, dx * .58);
          final rect = Rect.fromLTRB(x(j) - w / 2, y(v), x(j) + w / 2, base);
          final r = RRect.fromRectAndRadius(rect, const Radius.circular(5));
          final rest = chart.recovery && j == 3;
          canvas.drawRRect(
              r, pen..color = color.withValues(alpha: rest ? .23 : .85));
          if (rest) {
            canvas.save();
            canvas.clipRRect(r);
            pen
              ..color = color.withValues(alpha: .45)
              ..strokeWidth = 3;
            for (var k = rect.left; k < rect.right + rect.height; k += 9) {
              canvas.drawLine(
                  Offset(k, rect.top), Offset(k - rect.height, base), pen);
            }
            canvas.restore();
          }
          final planned = chart.minimum.elementAtOrNull(j);
          if (planned != null) {
            pen
              ..color = ink
              ..strokeWidth = 2;
            for (var k = rect.left; k < rect.right; k += 7) {
              canvas.drawLine(
                  Offset(k, y(planned)), Offset(k + 4, y(planned)), pen);
            }
          }
          text(progressNumber(v), x(j), y(v) - 13, ink,
              bold: true, limit: dx - 3);
          continue;
        }
        pen
          ..color = color
          ..strokeWidth = active ? 3.2 : 2;
        if (last != null) {
          final mid = chart.steps ? Offset(point.dx, last.dy) : last;
          if (chart.steps) canvas.drawLine(last, mid, pen);
          canvas.drawLine(mid, point, pen);
        }
        if (active && j == n - 1) {
          canvas.drawCircle(
              point, 10, pen..color = color.withValues(alpha: .16));
        }
        canvas.drawCircle(point, active ? 5 : 4, pen..color = color);
        last = point;
      }
    }
    if (!bars) {
      for (final (j, v) in chart.series[chart.selection].indexed) {
        if (v == null) continue;
        final above = chart.series
            .where((a) => a[j] != null && a[j]! > v)
            .any((a) => y(v) - y(a[j]!) < 27);
        final py = above ? y(v) + 15 : y(v) - 16;
        if (py < 161 &&
            !chart.series
                .where((a) => a[j] != null)
                .any((a) => (y(a[j]!) - py).abs() < 11)) {
          text(progressNumber(v), x(j), py, colors[chart.selection],
              bold: true, limit: n == 1 ? size.width : dx - 4);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_Plot old) => old.chart != chart || old.ink != ink;
}
