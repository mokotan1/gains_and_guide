import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../nutrition/application/nutrition_providers.dart';
import '../domain/exercise.dart';
import '../domain/routine.dart';

final upcomingWeekProvider = Provider.autoDispose<List<DateTime>>((ref) {
  final now = ref.watch(diaryClockProvider)();
  DateTime day(int offset) => DateTime(now.year, now.month, now.day + offset);
  final timer = Timer(day(1).difference(now), ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return List.generate(7, day);
});

String shortDate(DateTime day) => '${day.month}/${day.day}';

class WeeklySchedule extends StatefulWidget {
  const WeeklySchedule(
      {super.key, required this.dates, required this.sessions});
  final List<DateTime> dates;
  final Map<int, List<Exercise>> sessions;

  @override
  State<WeeklySchedule> createState() => _WeeklyScheduleState();
}

class _WeeklyScheduleState extends State<WeeklySchedule> {
  DateTime? selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dates = widget.dates;
    bool training(DateTime day) =>
        widget.sessions[day.weekday]?.isNotEmpty == true;
    final current = dates.contains(selected)
        ? selected!
        : dates.firstWhere(training, orElse: () => dates.first);
    final moves = widget.sessions[current.weekday] ?? const <Exercise>[];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      LayoutBuilder(builder: (context, box) {
        final scaler = MediaQuery.textScalerOf(context);
        final columns = box.maxWidth >= scaler.scale(288)
            ? 7
            : box.maxWidth >= scaler.scale(180)
                ? 4
                : 2;
        final width = (box.maxWidth - (columns - 1) * 4) / columns;
        return Wrap(spacing: 4, runSpacing: 4, children: [
          for (final day in dates)
            Builder(builder: (context) {
              final active = current == day;
              final workout = training(day);
              final fg = active
                  ? (workout ? colors.onSecondary : colors.surface)
                  : workout
                      ? colors.secondary
                      : colors.onSurfaceVariant;
              final status = workout ? '운동' : '휴식';
              final weekday = Routine.weekdayLabel(day.weekday);
              void select() => setState(() => selected = day);
              return Semantics(
                  button: true,
                  selected: active,
                  excludeSemantics: true,
                  label: '${shortDate(day)} $weekday요일 $status',
                  onTap: select,
                  child: Material(
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(
                              color: active
                                  ? (workout
                                      ? colors.secondary
                                      : colors.onSurfaceVariant)
                                  : workout
                                      ? colors.secondaryContainer
                                      : colors.outlineVariant)),
                      color: active
                          ? (workout
                              ? colors.secondary
                              : colors.onSurfaceVariant)
                          : workout
                              ? colors.secondaryContainer
                              : colors.surface,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                          onTap: select,
                          child: SizedBox(
                              width: width,
                              child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 7),
                                  child: DefaultTextStyle(
                                      style: theme.textTheme.labelSmall!
                                          .copyWith(
                                              color: fg,
                                              fontWeight: FontWeight.w600),
                                      child: Column(children: [
                                        Text(weekday),
                                        Text(shortDate(day),
                                            style:
                                                const TextStyle(fontSize: 12)),
                                        const SizedBox(height: 4),
                                        Text(status),
                                      ])))))));
            }),
        ]);
      }),
      const SizedBox(height: 10),
      Text(
          '${current == dates.first ? "오늘 · " : ""}${shortDate(current)} ${Routine.weekdayLabel(current.weekday)}요일 · ${moves.isEmpty ? "휴식일" : "운동 ${moves.length}종목"}',
          style: theme.textTheme.labelMedium
              ?.copyWith(color: colors.onSurface, fontWeight: FontWeight.w700)),
      if (moves.isNotEmpty) ...[
        const SizedBox(height: 4),
        for (final move in moves) SessionExercise(move),
      ],
    ]);
  }
}

class SessionExercise extends StatelessWidget {
  const SessionExercise(this.move, {super.key});
  final Exercise move;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final weight =
        !move.isBodyweight && move.weight > 0 ? ' · ${move.weight}kg' : '';
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child:
            Wrap(alignment: WrapAlignment.spaceBetween, spacing: 8, children: [
          Text(move.name,
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurface)),
          Text(
              move.isCardio
                  ? '${move.reps}분'
                  : '${move.sets}세트 × ${move.reps}회$weight',
              style: theme.textTheme.bodySmall),
        ]));
  }
}
