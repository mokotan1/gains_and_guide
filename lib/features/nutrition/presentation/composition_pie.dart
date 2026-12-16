import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

typedef CompositionSlice = ({double value, Color color, IconData? icon});

/// A filled pie for parts of a whole. The legend also conveys the data to
/// assistive technology and stays visible when there is no meaningful ratio.
class CompositionPie extends StatelessWidget {
  const CompositionPie(
      {super.key, required this.sections, required this.legend});
  final List<CompositionSlice> sections;
  final Widget legend;

  @override
  Widget build(BuildContext context) {
    final slices =
        sections.where((s) => s.value.isFinite && s.value > 0).toList();
    if (slices.isEmpty) return legend;
    return LayoutBuilder(builder: (context, constraints) {
      final stacked =
          constraints.maxWidth < MediaQuery.textScalerOf(context).scale(292);
      final size =
          stacked ? 112.0 : (constraints.maxWidth * .32).clamp(92.0, 132.0);
      final pie = ExcludeSemantics(
        child: SizedBox.square(
          dimension: size,
          child: Stack(
              alignment: Alignment.center,
              fit: StackFit.expand,
              children: [
                PieChart(
                  PieChartData(
                    pieTouchData: PieTouchData(enabled: false),
                    centerSpaceRadius: 0,
                    sectionsSpace: 0,
                    startDegreeOffset: -90,
                    sections: [
                      for (final p in slices)
                        PieChartSectionData(
                          value: p.value,
                          radius: size / 2,
                          color: p.color,
                          showTitle: false,
                          borderSide: slices.length == 1
                              ? BorderSide.none
                              : BorderSide(
                                  color: Theme.of(context).colorScheme.surface,
                                  width: 1.5),
                        ),
                    ],
                  ),
                  swapAnimationDuration: Duration.zero,
                ),
                if (slices.length == 1 && slices.single.icon != null)
                  Icon(slices.single.icon,
                      size: size * .38,
                      color: Theme.of(context).colorScheme.surface),
              ]),
        ),
      );
      if (stacked) {
        return Column(children: [pie, const SizedBox(height: 8), legend]);
      }
      return Row(
          children: [pie, const SizedBox(width: 18), Expanded(child: legend)]);
    });
  }
}
