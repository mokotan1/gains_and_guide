import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/presentation/app_card.dart';
import '../../../core/providers/repository_providers.dart';
import '../../../core/workout_provider.dart';
import '../../calendar_import/presentation/calendar_exercise_labels.dart';
import '../data/routine_repository.dart';
import '../domain/exercise.dart';

final calendarRoutinePlanProvider = FutureProvider.autoDispose
    .family<List<Exercise>, String>((ref, date) async {
  final uid = ref.watch(userIdentityProvider).userId;
  final repo = ref.watch(routineRepositoryProvider);
  final current = ref.watch(workoutProvider);
  final active = ref.read(workoutProvider.notifier);
  if (date == active.sessionDate && active.cardioDeferred) return current;
  return active.previewPlan(
      date, await repo.loadDayPlan(uid, date) ?? const []);
});

/// Show the date-specific prescription without flattening it into a weekly
/// template. The workout screen uses these same saved plans.
class CalendarRoutineCard extends ConsumerStatefulWidget {
  const CalendarRoutineCard({super.key, required this.dates})
      : assert(dates.length > 0);
  final List<String> dates;

  @override
  ConsumerState<CalendarRoutineCard> createState() =>
      _CalendarRoutineCardState();
}

class _CalendarRoutineCardState extends ConsumerState<CalendarRoutineCard> {
  String? selected;

  Future<void> _choose(String current) async {
    final dates = widget.dates;
    final chosen = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(current),
      firstDate: DateTime.parse(dates.first),
      lastDate: DateTime.parse(dates.last),
      selectableDayPredicate: (day) =>
          dates.contains(day.toIso8601String().substring(0, 10)),
      helpText: '운동 날짜 선택',
      cancelText: '취소',
      confirmText: '선택',
    );
    if (chosen != null && mounted) {
      setState(() => selected = chosen.toIso8601String().substring(0, 10));
    }
  }

  @override
  Widget build(BuildContext context) {
    final dates = widget.dates;
    final current = dates.contains(selected) ? selected! : dates.first;
    final index = dates.indexOf(current);
    final date = DateTime.parse(current);
    final plan = calendarRoutinePlanProvider(current);
    final text = Theme.of(context).textTheme;
    return AppCard(
      title: '캘린더 루틴',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          IconButton(
            tooltip: '이전 운동일',
            onPressed: index > 0
                ? () => setState(() => selected = dates[index - 1])
                : null,
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
              child: TextButton(
            onPressed: () => _choose(current),
            child: Text(
                '${date.year}. ${date.month}. ${date.day}. (${'월화수목금토일'[date.weekday - 1]})',
                textAlign: TextAlign.center),
          )),
          IconButton(
            tooltip: '다음 운동일',
            onPressed: index + 1 < dates.length
                ? () => setState(() => selected = dates[index + 1])
                : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ]),
        ref.watch(plan).when(
              loading: () => const LinearProgressIndicator(),
              error: (_, __) => TextButton(
                  onPressed: () => ref.invalidate(plan),
                  child: const Text('운동 계획 다시 불러오기')),
              data: (items) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (items.isEmpty) const Text('예정된 운동이 없어요.'),
                  if (items
                      .any((e) => e.calendarDetails?.isScheduledDeload == true))
                    const Align(
                        alignment: Alignment.centerLeft,
                        child: AppStatusChip('디로드')),
                  for (final item in items) ...[
                    const Divider(height: 20),
                    Text(item.name, style: text.titleSmall),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final target in _prescription(item))
                          Text(target, style: text.bodyMedium),
                      ],
                    ),
                  ],
                ],
              ),
            ),
      ]),
    );
  }
}

List<String> _prescription(Exercise exercise) {
  final details = exercise.calendarDetails;
  final targets = <String>[];
  for (var i = 0; i < exercise.sets; i++) {
    final min = details != null && i < details.minWeights.length
        ? details.minWeights[i]
        : null;
    final max = details != null && i < details.maxWeights.length
        ? details.maxWeights[i]
        : null;
    final weight = exercise.setWeights[i];
    final load = switch ((min, max)) {
      (final double low, final double high) when low < high =>
        '${low == 0 ? '맨몸' : calendarNumber(low)}–${calendarNumber(high)}kg',
      _ when weight > 0 => '${calendarNumber(weight)}kg',
      _ => exercise.isBodyweight ? '맨몸' : '중량 직접 설정',
    };
    final reps = '${exercise.targetRepsLabel(i)}${calendarSetUnit(exercise)}';
    targets.add(exercise.isCardio
        ? reps
        : '${details?.perHand == true ? '한 손 ' : ''}$load × $reps');
  }
  if (targets.length > 1 && targets.toSet().length == 1) {
    return ['${targets.first} · ${targets.length}세트'];
  }
  return targets;
}
