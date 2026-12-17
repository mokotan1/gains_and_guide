import 'package:flutter/material.dart';

import '../../../core/domain/models/user_profile.dart';
import '../domain/program_recommendations.dart';

class ProgramFilters extends StatelessWidget {
  const ProgramFilters({
    super.key,
    required this.level,
    required this.focus,
    required this.onLevel,
    required this.onFocus,
    required this.onReset,
    required this.count,
  });

  final TrainingLevel? level;
  final ProgramFocus? focus;
  final ValueChanged<TrainingLevel?> onLevel;
  final ValueChanged<ProgramFocus?> onFocus;
  final VoidCallback? onReset;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label =
        theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w600);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text('난이도', style: theme.textTheme.titleSmall)),
        Semantics(liveRegion: true, child: Text('$count개', style: label)),
        if (onReset == null)
          const SizedBox(height: 48)
        else ...[
          const SizedBox(width: 8),
          TextButton.icon(
            onPressed: onReset,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('초기화'),
          ),
        ],
      ]),
      const SizedBox(height: 6),
      LayoutBuilder(builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context);
        final columns = box.maxWidth >= scale.scale(236) ? 4 : 2;
        return Wrap(spacing: 6, runSpacing: 6, children: [
          for (final value in <TrainingLevel?>[null, ...TrainingLevel.values])
            SizedBox(
                width: (box.maxWidth - (columns - 1) * 6) / columns,
                child: _option(
                  context,
                  key: ValueKey('level_${value?.name ?? "all"}'),
                  title: value?.shortLabel ?? '전체',
                  group: '난이도',
                  selected: level == value,
                  onPressed: () => onLevel(value),
                )),
        ]);
      }),
      const SizedBox(height: 14),
      Text('운동 방식', style: theme.textTheme.titleSmall),
      const SizedBox(height: 6),
      LayoutBuilder(builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context);
        final columns = box.maxWidth >= scale.scale(300)
            ? 3
            : box.maxWidth >= scale.scale(174)
                ? 2
                : 1;
        final width = (box.maxWidth - (columns - 1) * 6) / columns;
        return Wrap(spacing: 6, runSpacing: 6, children: [
          for (final value in <ProgramFocus?>[null, ...ProgramFocus.values])
            SizedBox(
                width: width,
                child: _option(
                  context,
                  key: ValueKey('focus_${value?.name ?? "all"}'),
                  title: value?.label ?? '전체',
                  group: '운동 방식',
                  selected: focus == value,
                  onPressed: () => onFocus(value),
                  icon: width < scale.scale(116)
                      ? null
                      : switch (value) {
                          null => Icons.grid_view_rounded,
                          ProgramFocus.machine =>
                            Icons.settings_input_component_rounded,
                          ProgramFocus.freeWeight =>
                            Icons.fitness_center_rounded,
                          ProgramFocus.bodyweight =>
                            Icons.accessibility_new_rounded,
                          ProgramFocus.mixed => Icons.shuffle_rounded,
                          ProgramFocus.cardio => Icons.directions_run_rounded,
                        },
                )),
        ]);
      }),
    ]);
  }

  Widget _option(BuildContext context,
      {required Key key,
      required String title,
      required String group,
      required bool selected,
      required VoidCallback onPressed,
      IconData? icon}) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
        selected: selected,
        label: group,
        inMutuallyExclusiveGroup: true,
        child: OutlinedButton(
          key: key,
          style: OutlinedButton.styleFrom(
            backgroundColor: selected ? colors.secondary : colors.surface,
            foregroundColor: selected ? colors.onSecondary : colors.onSurface,
            side: BorderSide(
                color: selected ? colors.secondary : colors.outlineVariant),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            textStyle: theme.textTheme.labelMedium?.copyWith(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500),
            minimumSize: const Size(0, 44),
          ),
          onPressed: onPressed,
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[
              Icon(icon, size: 18),
              const SizedBox(width: 4)
            ],
            Flexible(child: Text(title, textAlign: TextAlign.center)),
          ]),
        ));
  }
}
