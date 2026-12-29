import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/constants/report_constants.dart';
import '../../domain/cardio_load_chart.dart';
import 'progress_charts.dart';

class CardioLoadPanel extends StatelessWidget {
  const CardioLoadPanel(
      {super.key, required this.chart, this.restLine, this.onSaveLine});
  final CardioLoadChart chart;
  final double? restLine;
  final Future<void> Function(double?)? onSaveLine;

  Future<void> _configure(BuildContext context) async {
    final result = await showDialog<({double? line})>(
      context: context,
      builder: (_) =>
          _LineDialog(automatic: chart.automaticLine, manual: restLine),
    );
    if (result == null || !context.mounted) return;
    try {
      await onSaveLine!(result.line);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('휴식 기준선을 저장하지 못했어요.')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final line = restLine ?? chart.automaticLine;
    final current = chart.weeks.last;
    final coverage = '${current.scored}/${current.sessions}회 반영';
    final label =
        line == null ? '휴식 기준선 설정' : '휴식 기준선  ${progressNumber(line)}';
    return ProgressPanel('주간 유산소 부하', [
      Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            Text(current.load == null ? '—' : progressNumber(current.load!),
                style: theme.textTheme.headlineMedium?.copyWith(
                    color: colors.secondary, fontWeight: FontWeight.bold)),
            if (current.sessions > 0)
              Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                        value: current.scored / current.sessions,
                        strokeWidth: 4,
                        color: colors.secondary,
                        backgroundColor: colors.outlineVariant)),
                const SizedBox(width: 9),
                Flexible(
                    child: Text(coverage, style: theme.textTheme.bodySmall)),
              ])
            else
              Text('기록 없음', style: theme.textTheme.bodySmall),
          ]),
      const SizedBox(height: 8),
      Semantics(
        image: true,
        excludeSemantics: true,
        label: [
          for (final w in chart.weeks)
            '${w.monday.month}월 ${w.monday.day}일 주간 ${w.load == null ? "미집계" : progressNumber(w.load!)}${w.partial ? " 일부 기록" : ""}',
        ].join(', '),
        child: Column(children: [
          SizedBox(
              height: 130,
              width: double.infinity,
              child:
                  CustomPaint(painter: _LoadBars(chart.weeks, line, colors))),
          const SizedBox(height: 6),
          Row(children: [
            for (final w in chart.weeks)
              Expanded(
                  child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(children: [
                            Text(w.load == null ? '—' : progressNumber(w.load!),
                                style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: w == current
                                        ? colors.secondary
                                        : colors.onSurface)),
                            Text('${w.monday.month}/${w.monday.day}',
                                style: theme.textTheme.labelSmall),
                          ])))),
          ]),
        ]),
      ),
      const SizedBox(height: 10),
      if (chart.reachedRestLine(restLine))
        Row(children: [
          Icon(Icons.pause_circle_outline, color: colors.copper, size: 19),
          const SizedBox(width: 6),
          Flexible(
              child: Text('휴식 기준선 도달',
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: colors.copper))),
        ]),
      if (chart.weeks.any((w) => w.partial && w.scored > 0))
        Row(children: [
          Icon(Icons.texture_rounded, color: colors.onSurfaceVariant, size: 17),
          const SizedBox(width: 5),
          Flexible(
              child: Text('시간과 체감 강도가 있는 기록만 반영',
                  style: theme.textTheme.labelSmall)),
        ]),
      InkWell(
        onTap: onSaveLine == null ? null : () => _configure(context),
        borderRadius: BorderRadius.circular(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(children: [
            SizedBox(
                width: 25,
                child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List.generate(
                        3,
                        (_) => Container(
                            width: 6, height: 2, color: colors.copper)))),
            const SizedBox(width: 8),
            Expanded(
                child: Text(label,
                    style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.bold, color: colors.copper))),
            if (onSaveLine != null)
              Icon(Icons.tune_rounded, color: colors.primary, size: 21),
          ]),
        ),
      ),
    ]);
  }
}

class _LoadBars extends CustomPainter {
  const _LoadBars(this.weeks, this.line, this.colors);
  final List<CardioLoadWeek> weeks;
  final double? line;
  final ColorScheme colors;
  @override
  void paint(Canvas canvas, Size size) {
    final maximum =
        weeks.fold(line ?? 0.0, (v, w) => math.max(v, w.load ?? 0.0));
    final scale = (size.height - 10) / (maximum == 0 ? 1 : maximum);
    final step = size.width / weeks.length;
    final width = math.min(38.0, step * .55);
    final paint = Paint()..color = colors.outlineVariant;
    for (var i = 1; i <= 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
    for (final (i, week) in weeks.indexed) {
      final x = (i + .5) * step;
      final h = week.load == null ? 0.0 : math.max(2.0, week.load! * scale);
      final rect = Rect.fromLTWH(x - width / 2, size.height - h, width, h);
      final bar = RRect.fromRectAndCorners(rect,
          topLeft: const Radius.circular(6),
          topRight: const Radius.circular(6));
      paint.color = i == weeks.length - 1
          ? colors.secondary
          : colors.secondary.withValues(alpha: .48);
      canvas.drawRRect(bar, paint);
      if (week.partial && h > 0) {
        canvas.save();
        canvas.clipRRect(bar);
        paint
          ..color = colors.surface.withValues(alpha: .6)
          ..strokeWidth = 2;
        for (var d = 0.0; d < width + h; d += 7) {
          canvas.drawLine(Offset(rect.left + d, rect.top),
              Offset(rect.left + d - h, rect.bottom), paint);
        }
        canvas.restore();
      }
    }
    if (line != null) {
      final y = size.height - line! * scale;
      for (final (color, stroke) in [
        (colors.surface, 4.0),
        (colors.copper, 2.0)
      ]) {
        paint
          ..color = color
          ..strokeWidth = stroke;
        for (var x = 0.0; x < size.width; x += 10) {
          canvas.drawLine(
              Offset(x, y), Offset(math.min(x + 6, size.width), y), paint);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_LoadBars old) =>
      old.weeks != weeks || old.line != line || old.colors != colors;
}

class _LineDialog extends StatefulWidget {
  const _LineDialog({required this.automatic, required this.manual});
  final double? automatic, manual;
  @override
  State<_LineDialog> createState() => _LineDialogState();
}

class _LineDialogState extends State<_LineDialog> {
  final form = GlobalKey<FormState>();
  late double? line = widget.manual;

  @override
  Widget build(BuildContext context) {
    final auto = widget.automatic;
    return AlertDialog(
      title: const Text('휴식 기준선'),
      scrollable: true,
      content: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('자동 기준  ${auto == null ? "기록 부족" : progressNumber(auto)}',
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              Text(
                  '기준선에 도달하면 이번 주에 아직 시작하지 않은 루틴에서 유산소를 자동으로 빼요. 월요일에 새로 계산해요.\n\n운동 시간(분) × 체감 강도를 합산해요. 직전 ${ReportConstants.chronicWindowWeeks}주 기록이 모두 있으면 주간 평균의 ${ReportConstants.cardioAcwrSweetSpotMax}배가 자동 기준이에요. 실제 회복 상태와는 다를 수 있어요.',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 16),
              TextFormField(
                initialValue: widget.manual?.toString() ?? '',
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: '직접 설정', hintText: '비워 두면 자동'),
                validator: (raw) {
                  final text = raw?.trim() ?? '';
                  if (text.isEmpty) {
                    line = null;
                    return null;
                  }
                  line = double.tryParse(text.replaceAll(',', '.'));
                  return line != null && line!.isFinite && line! > 0
                      ? null
                      : '양수를 입력하세요.';
                },
              ),
            ],
          )),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(context, (line: line));
              }
            },
            child: const Text('저장')),
      ],
    );
  }
}
