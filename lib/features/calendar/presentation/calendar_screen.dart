import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:table_calendar/table_calendar.dart';

import '../../../core/providers/repository_providers.dart';
import '../../../core/constants/health_sync_constants.dart';
import '../../../core/presentation/app_card.dart';
import '../../nutrition/application/nutrition_providers.dart';
import '../../nutrition/presentation/calorie_summary_card.dart';
import '../../nutrition/presentation/nutrition_screen.dart';
import '../../routine/presentation/program_selection_screen.dart';
import '../../routine/domain/exercise.dart';
import '../application/calendar_providers.dart';
import '../../activity_export/presentation/workout_export_screen.dart';
import '../../calendar_import/presentation/calendar_import_screen.dart';
import '../../calendar_import/presentation/calendar_exercise_labels.dart';

enum _CalendarMark {
  planned('운동 예정', Icons.circle),
  workout('운동 기록', Icons.check),
  meal('식단 기록', Icons.restaurant);

  const _CalendarMark(this.label, this.icon);
  final String label;
  final IconData icon;

  Widget marker(BuildContext context, {double size = 11}) =>
      Icon(icon, size: size, color: Theme.of(context).colorScheme.primary);
}

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen(
      {super.key, required this.onOpenWorkout, this.onOpenNutrition});

  final VoidCallback onOpenWorkout;
  final VoidCallback? onOpenNutrition;

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  DateTime _focused = DateTime.now();

  @override
  void initState() {
    super.initState();
    _focused = ref.read(selectedDiaryDateProvider);
  }

  void _openNutrition() {
    if (widget.onOpenNutrition != null) {
      widget.onOpenNutrition!();
    } else {
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => const NutritionScreen(),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(selectedDiaryDateProvider, (_, next) {
      if (_focused.year != next.year || _focused.month != next.month) {
        setState(() => _focused = next);
      }
    });
    final selected = ref.watch(selectedDiaryDateProvider);
    final date = nutritionDateKey(selected);
    final start = nutritionDateKey(DateTime(_focused.year, _focused.month));
    final end =
        nutritionDateKey(DateTime(_focused.year, _focused.month + 1, 0));
    final range = (start, end);
    final marks = ref.watch(calendarMarksProvider(range));
    final imports = ref.watch(calendarImportedDatesProvider(range));
    final schedule = ref.watch(calendarScheduleProvider);
    final restMarkers = ref.watch(calendarRestMarkersProvider).asData?.value;
    final profile = ref.watch(onboardingProfileProvider);
    final day = ref.watch(calendarDayProvider(date));
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
    List<_CalendarMark> eventsForDay(DateTime day) {
      final key = nutritionDateKey(day);
      return [
        if (marks.asData?.value.workouts.contains(key) ?? false)
          _CalendarMark.workout
        else if (restMarkers?[key] ??
            ((schedule.asData?.value[day.weekday] ?? []).isNotEmpty ||
                (imports.asData?.value.contains(key) ?? false)))
          _CalendarMark.planned,
        if (marks.asData?.value.meals.contains(key) ?? false)
          _CalendarMark.meal,
      ];
    }

    Widget dayCell(BuildContext context, DateTime day, DateTime focused) {
      final selectedDay = isSameDay(day, selected);
      final today = isSameDay(day, DateTime.now());
      final colors = Theme.of(context).colorScheme;
      return Padding(
        padding: const EdgeInsets.fromLTRB(1, 2, 1, 15),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selectedDay ? colors.primary : null,
            border: today && !selectedDay
                ? Border.all(color: colors.primary)
                : null,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Center(
            child: Text('${day.day}',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: selectedDay
                        ? colors.onPrimary
                        : day.month != focused.month
                            ? colors.onSurfaceVariant
                            : null)),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('캘린더'), actions: [
        IconButton(
          tooltip: '삼성·구글 캘린더에서 운동 가져오기',
          icon: const Icon(Icons.event_available_outlined),
          onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
            builder: (_) => const CalendarImportScreen(),
          )),
        ),
        IconButton(
          tooltip: '선택한 날짜의 운동 기록 공유',
          icon: const Icon(Icons.share_outlined),
          onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
            builder: (_) => WorkoutExportScreen.day(date: selected),
          )),
        ),
        TextButton(
            onPressed: () {
              final today = DateUtils.dateOnly(DateTime.now());
              ref.read(selectedDiaryDateProvider.notifier).state = today;
              setState(() => _focused = today);
            },
            child: const Text('오늘')),
      ]),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(calendarDayProvider(date));
          ref.invalidate(calendarMarksProvider(range));
          ref.invalidate(calendarScheduleProvider);
          ref.invalidate(onboardingProfileProvider);
          ref.read(nutritionRevisionProvider.notifier).state++;
          await ref.read(calendarDayProvider(date).future);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            profile.when(
                data: (p) => p == null
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text('${p.goal.label} · ${p.frequency.label}',
                            style: Theme.of(context).textTheme.bodySmall)),
                loading: () => const SizedBox.shrink(),
                error: (_, __) => const Text('운동 설정을 불러오지 못했습니다.')),
            Card(
                margin: EdgeInsets.zero,
                child: TableCalendar<_CalendarMark>(
                  firstDay: DateTime(1900),
                  lastDay: DateTime(2200, 12, 31),
                  focusedDay: _focused,
                  selectedDayPredicate: (day) => isSameDay(day, selected),
                  startingDayOfWeek: StartingDayOfWeek.monday,
                  availableGestures: AvailableGestures.horizontalSwipe,
                  headerStyle: const HeaderStyle(
                      formatButtonVisible: false,
                      titleCentered: true,
                      leftChevronPadding: EdgeInsets.all(6),
                      rightChevronPadding: EdgeInsets.all(6)),
                  rowHeight: 54.0 + (textScale - 1).clamp(0, 2) * 28,
                  daysOfWeekHeight: 24 * textScale + 12,
                  calendarStyle: const CalendarStyle(
                      cellMargin: EdgeInsets.zero,
                      markersAlignment: Alignment.bottomCenter,
                      markersOffset: PositionedOffset(bottom: 3)),
                  headerVisible: true,
                  calendarBuilders: CalendarBuilders(
                    headerTitleBuilder: (_, day) => Center(
                        child: Text('${day.year}년 ${day.month}월',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium)),
                    dowBuilder: (_, day) =>
                        Center(child: Text(weekdays[day.weekday - 1])),
                    defaultBuilder: dayCell,
                    selectedBuilder: dayCell,
                    todayBuilder: dayCell,
                    outsideBuilder: dayCell,
                    // TableCalendar excludes semantics inside custom day cells.
                    // The marker sibling carries the localized date and selection.
                    markerBuilder: (context, day, events) => Semantics(
                      container: true,
                      label: '${day.year}년 ${day.month}월 ${day.day}일 '
                          '${weekdays[day.weekday - 1]}요일'
                          '${isSameDay(day, DateTime.now()) ? ', 오늘' : ''}'
                          '${events.isEmpty ? '' : ', ${events.map((e) => e.label).join(', ')}'}',
                      selected: isSameDay(day, selected),
                      excludeSemantics: true,
                      child: SizedBox(
                        height: 11,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (final event in events)
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 1),
                                child: event.marker(context),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  eventLoader: eventsForDay,
                  onDaySelected: (day, focused) {
                    ref.read(selectedDiaryDateProvider.notifier).state =
                        DateUtils.dateOnly(day);
                    setState(() => _focused = focused);
                  },
                  onPageChanged: (day) => setState(() => _focused = day),
                )),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Wrap(spacing: 14, runSpacing: 6, children: [
                for (final mark in _CalendarMark.values)
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    mark.marker(context,
                        size: mark == _CalendarMark.planned ? 11 : 15),
                    const SizedBox(width: 4),
                    Text(mark.label,
                        style: Theme.of(context).textTheme.bodySmall),
                  ]),
              ]),
            ),
            if (marks.hasError || schedule.hasError)
              TextButton(
                  onPressed: () {
                    ref.invalidate(calendarMarksProvider(range));
                    ref.invalidate(calendarScheduleProvider);
                  },
                  child: const Text('캘린더 표시를 불러오지 못했습니다. 다시 시도')),
            const SizedBox(height: 8),
            Text(
                '${selected.month}월 ${selected.day}일 ${weekdays[selected.weekday - 1]}요일',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            CalorieSummaryCard(date: date),
            const SizedBox(height: 12),
            day.when(
              loading: () => const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator())),
              error: (_, __) => TextButton(
                  onPressed: () => ref.invalidate(calendarDayProvider(date)),
                  child: const Text('운동 현황을 불러오지 못했습니다. 다시 시도')),
              data: (data) => _dayDetails(data, selected),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
                onPressed: _openNutrition,
                icon: const Icon(Icons.restaurant_outlined),
                label: const Text('이 날짜의 식단 기록')),
          ],
        ),
      ),
    );
  }

  Widget _dayDetails(CalendarDay day, DateTime selected) {
    final today = DateUtils.isSameDay(selected, DateTime.now());
    final strength = <String, List<Map<String, dynamic>>>{};
    for (final row in day.recorded.strength) {
      strength
          .putIfAbsent(row['name'] as String? ?? '근력 운동', () => [])
          .add(row);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('그날 할 운동', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 4),
      Text(
          day.fromLiveSession
              ? '진행 중 회차 기준'
              : day.fromSnapshot
                  ? '해당 날짜에 저장된 회차 기준'
                  : '현재 요일별 루틴 기준',
          style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 12),
      if (day.cardioDeferred)
        const AppCard(
            margin: EdgeInsets.only(bottom: 12),
            child: Text('주간 부하가 휴식 기준선에 도달해 유산소를 제외했어요.')),
      if (day.planned.isEmpty && !day.cardioDeferred)
        AppCard(
          footer: TextButton(
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const ProgramSelectionScreen()));
                if (!mounted) return;
                ref.invalidate(calendarDayProvider);
                ref.invalidate(calendarScheduleProvider);
              },
              child: const Text('루틴 확인')),
          child: const Text('예정된 운동이 없습니다. 휴식하거나 루틴을 확인하세요.'),
        ),
      for (final exercise in day.planned) ...[
        _plannedCard(day, exercise),
        const SizedBox(height: 12),
      ],
      if (today && day.planned.isNotEmpty)
        FilledButton(
            onPressed: widget.onOpenWorkout, child: const Text('내 운동에서 기록하기')),
      if (!today)
        Text('선택한 날짜의 계획과 기록을 확인할 수 있습니다.',
            style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 24),
      Text('완료한 운동 · 수행 기록', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 4),
      Text('이 기기에 저장한 근력 기록과 연결된 유산소 기록',
          style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 12),
      if (strength.isEmpty && day.recorded.cardio.isEmpty)
        const AppCard(child: Text('저장된 운동 기록이 없습니다.')),
      for (final entry in strength.entries) ...[
        AppCard(
          title: entry.key,
          trailing: AppStatusChip('${entry.value.length}세트 기록',
              tone: entry.value.any((row) => row['is_failed'] == 1)
                  ? AppStatusTone.warning
                  : AppStatusTone.success),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < entry.value.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                _recordedSet(entry.value[i], i),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      for (final row in day.recorded.cardio) ...[
        AppCard(
          title: (row['cardio_name'] as String)
              .replaceFirst(kHealthSyncCardioPrefix, ''),
          trailing: const AppStatusChip('기록', tone: AppStatusTone.success),
          child: Text('${calendarNumber(row['duration_minutes'] as num)}분 기록'),
        ),
        const SizedBox(height: 12),
      ],
    ]);
  }

  Widget _plannedCard(CalendarDay day, Exercise exercise) {
    final identifiable = day.canIdentifyResult(exercise);
    final complete = identifiable &&
        (exercise.isCardio
            ? day.cardioCompleted(exercise)
            : day.successfulSets(exercise) >= exercise.sets);
    final partial = identifiable &&
        (exercise.isCardio
            ? day.cardioMinutes(exercise) > 0
            : day.successfulSets(exercise) > 0);
    final status = !identifiable
        ? '확인 필요'
        : complete
            ? '완료'
            : partial
                ? '일부 기록'
                : '예정';
    return AppCard(
      key: ValueKey('calendar-plan-${exercise.id}'),
      title: exercise.name,
      trailing: AppStatusChip(status,
          tone: !identifiable
              ? AppStatusTone.warning
              : complete
                  ? AppStatusTone.success
                  : AppStatusTone.neutral),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CalendarExerciseNumbers(exercise: exercise),
          if (!identifiable) ...[
            const SizedBox(height: 12),
            const Text('동일명 운동의 개별 수행 구분 불가 · 아래 수행 기록 확인'),
          ] else ...[
            const SizedBox(height: 12),
            Text(exercise.isCardio
                ? '${day.plannedMinutes(exercise)}분 설정 · ${calendarNumber(day.cardioMinutes(exercise))}분 기록'
                : '${day.successfulSets(exercise)}세트 성공 기록'),
          ],
          if (exercise.calendarDetails?.isScheduledDeload == true) ...[
            const SizedBox(height: 12),
            const AppStatusChip('캘린더에 정해진 디로드', tone: AppStatusTone.warning),
          ],
        ],
      ),
    );
  }

  Widget _recordedSet(Map<String, dynamic> row, int index) {
    final status = row['is_failed'] == 1
        ? '실패'
        : row['is_failed'] == 0
            ? '성공'
            : '성공 여부 미상';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('${row['sets'] ?? index + 1}세트 · $status',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 4),
        if (row['weight'] != null || row['is_bodyweight'] == 1)
          Text(row['is_bodyweight'] == 1 ? '중량 맨몸' : '중량 ${row['weight']}kg'),
        Text(row['reps'] == null ? '실제 횟수 미확인' : '실제 ${row['reps']}회'),
        if (row['rpe'] != null) Text('운동 강도 ${row['rpe']}'),
      ],
    );
  }
}
