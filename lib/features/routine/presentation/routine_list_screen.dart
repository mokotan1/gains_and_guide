import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/presentation/app_card.dart';
import '../../../core/providers/repository_providers.dart';
import '../../../core/workout_provider.dart';
import '../data/routine_repository.dart';
import '../domain/exercise.dart';
import '../domain/routine.dart';
import '../../calendar/application/calendar_providers.dart';
import '../../nutrition/application/nutrition_providers.dart';
import 'calendar_routine_card.dart';
import 'routine_create_screen.dart';
import 'weekly_schedule.dart';

final routinesProvider = FutureProvider<List<Routine>>((ref) async {
  final repo = ref.watch(routineRepositoryProvider);
  return repo.getAllRoutinesWithDetails();
});

// A saved plan for a date overrides its weekly template, even when empty.
final activeWeekProvider =
    FutureProvider.autoDispose<Map<int, List<Exercise>>>((ref) async {
  final uid = ref.watch(userIdentityProvider).userId;
  final days = ref.watch(upcomingWeekProvider);
  final repo = ref.watch(routineRepositoryProvider);
  final workout = ref.watch(workoutProvider.notifier);
  final current = ref.watch(workoutProvider);
  final templates = await ref.watch(routinesProvider.future);
  final weekly = {
    for (final routine in templates)
      for (final day in routine.assignedWeekdays) day: routine.exercises
  };
  final entries = await Future.wait(days.map((day) async {
    final date = nutritionDateKey(day);
    final saved = await repo.loadDayPlan(uid, date);
    final plan = date == workout.sessionDate && workout.cardioDeferred
        ? current
        : workout.previewPlan(date, saved ?? weekly[day.weekday] ?? const []);
    return MapEntry(day.weekday, plan);
  }));
  return Map.fromEntries(entries);
});

class RoutineListScreen extends ConsumerWidget {
  const RoutineListScreen({super.key});

  Future<void> _openEditor(BuildContext context, WidgetRef ref,
      [Routine? routine]) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => RoutineCreateScreen(initial: routine)),
    );
    if (context.mounted && saved == true) ref.invalidate(routinesProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final routines = ref.watch(routinesProvider);
    final datesOfWeek = ref.watch(upcomingWeekProvider);
    final today = nutritionDateKey(datesOfWeek.first);
    final upcoming = calendarImportedDatesProvider((today, '9999-12-31'));
    final calendar = ref.watch(upcoming);
    final dates = (calendar.valueOrNull ?? const <String>{}).toList()..sort();

    return Scaffold(
      appBar: AppBar(
        title: const Text('내 루틴'),
        actions: [
          if (MediaQuery.sizeOf(context).width >=
              MediaQuery.textScalerOf(context).scale(300))
            TextButton.icon(
                onPressed: () => _openEditor(context, ref),
                icon: const Icon(Icons.add),
                label: const Text('내 루틴 추가'))
          else
            IconButton(
                tooltip: '내 루틴 추가',
                onPressed: () => _openEditor(context, ref),
                icon: const Icon(Icons.add)),
        ],
      ),
      body: routines.when(
        data: (data) {
          if (data.isEmpty && dates.isEmpty && calendar.hasValue) {
            return _buildEmptyState(context, ref);
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (dates.isNotEmpty) ...[
                CalendarRoutineCard(dates: dates),
                const SizedBox(height: 12),
              ] else if (calendar.hasError)
                TextButton(
                  onPressed: () => ref.invalidate(upcoming),
                  child: const Text('캘린더 루틴 다시 불러오기'),
                )
              else if (calendar.isLoading)
                const LinearProgressIndicator(),
              if (data.any((r) => r.assignedWeekdays.isNotEmpty))
                AppCard(
                  margin: const EdgeInsets.only(bottom: 12),
                  title: '오늘부터 7일',
                  child: ref.watch(activeWeekProvider).when(
                        data: (schedule) => WeeklySchedule(
                            dates: datesOfWeek, sessions: schedule),
                        loading: () => const LinearProgressIndicator(),
                        error: (_, __) => TextButton(
                            onPressed: () => ref.invalidate(activeWeekProvider),
                            child: const Text('주간 일정 다시 불러오기')),
                      ),
                ),
              for (final routine in data)
                _buildRoutineCard(context, ref, routine),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => Center(
          child: TextButton(
            onPressed: () => ref.invalidate(routinesProvider),
            child: const Text('루틴 다시 불러오기'),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.fitness_center,
                  size: 48, color: theme.colorScheme.secondary),
              const SizedBox(height: 16),
              Text('등록된 루틴이 없습니다', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Text('위의 + 버튼을 눌러 운동과 요일을 정하세요.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall),
            ],
          )),
    );
  }

  Widget _buildRoutineCard(
      BuildContext context, WidgetRef ref, Routine routine) {
    final theme = Theme.of(context);
    return Dismissible(
      key: ValueKey(routine.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: theme.colorScheme.error,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Icon(Icons.delete, color: theme.colorScheme.onError),
      ),
      confirmDismiss: (_) async {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('루틴 삭제'),
            content: Text('"${routine.name}" 루틴을 삭제하시겠습니까?'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('취소')),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text('삭제',
                    style: TextStyle(color: theme.colorScheme.error)),
              ),
            ],
          ),
        );
        if (confirmed == true && context.mounted && routine.id != null) {
          final repo = ref.read(routineRepositoryProvider);
          final workout = ref.read(workoutProvider.notifier);
          try {
            await workout.changeSavedRoutine(() async {
              await repo.deleteRoutine(routine.id!);
            });
          } catch (_) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('루틴을 삭제하지 못했어요. 다시 시도해 주세요.')),
              );
            }
          } finally {
            if (context.mounted) ref.invalidate(routinesProvider);
          }
        }
        // The refreshed provider removes the row after the database write.
        return false;
      },
      child: Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                  routine.customWeekdays == null
                      ? routine.exercises.firstOrNull?.run?.title ??
                          routine.name
                      : routine.name,
                  style: theme.textTheme.titleMedium),
              if (routine.assignedWeekdays.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('매주 ${routine.weekdaySummary}요일',
                    style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.secondary,
                        fontWeight: FontWeight.w600)),
              ] else if (routine.customWeekdays == null)
                Text('운동일 미지정', style: theme.textTheme.bodySmall),
              if (routine.description.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(routine.description, style: theme.textTheme.bodySmall),
              ],
              if (routine.customWeekdays != null &&
                  routine.assignedWeekdays.isEmpty)
                Text('주간 일정 미적용 · 수정에서 저장하면 다시 적용돼요.',
                    style: theme.textTheme.bodySmall),
              if (routine.exercises.isNotEmpty) ...[
                const Divider(height: 24),
                for (final move in routine.exercises)
                  SizedBox(
                      width: double.infinity, child: SessionExercise(move)),
              ],
              TextButton.icon(
                onPressed: () => _openEditor(context, ref, routine),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('루틴 수정'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
