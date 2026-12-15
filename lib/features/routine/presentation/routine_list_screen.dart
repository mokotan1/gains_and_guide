import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/workout_provider.dart';
import '../data/routine_repository.dart';
import '../domain/routine.dart';
import '../../calendar/application/calendar_providers.dart';
import '../../nutrition/application/nutrition_providers.dart';
import 'calendar_routine_card.dart';
import 'routine_create_screen.dart';

final routinesProvider = FutureProvider<List<Routine>>((ref) async {
  final repo = ref.watch(routineRepositoryProvider);
  return repo.getAllRoutinesWithDetails();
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
    final today = nutritionDateKey(ref.watch(diaryClockProvider)());
    final upcoming = calendarImportedDatesProvider((today, '9999-12-31'));
    final calendar = ref.watch(upcoming);
    final dates = (calendar.valueOrNull ?? const <String>{}).toList()..sort();

    return Scaffold(
      appBar: AppBar(title: const Text('내 루틴')),
      body: routines.when(
        data: (data) {
          if (data.isEmpty && dates.isEmpty && calendar.hasValue) {
            return _buildEmptyState(context, ref);
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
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
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppTheme.primary,
        foregroundColor: Colors.white,
        onPressed: () => _openEditor(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('내 루틴 추가'),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, WidgetRef ref) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.fitness_center, size: 64, color: Colors.grey[300]),
          const SizedBox(height: 16),
          const Text('등록된 루틴이 없습니다',
              style: TextStyle(fontSize: 16, color: Colors.grey)),
          const SizedBox(height: 8),
          const Text('+ 버튼을 눌러 새 루틴을 만들어 보세요',
              style: TextStyle(fontSize: 14, color: Colors.grey)),
        ],
      ),
    );
  }

  Widget _buildRoutineCard(
      BuildContext context, WidgetRef ref, Routine routine) {
    return Dismissible(
      key: ValueKey(routine.id),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: Colors.red,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Icon(Icons.delete, color: Colors.white),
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
                child: const Text('삭제', style: TextStyle(color: Colors.red)),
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
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(routine.name,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold),
                        overflow: TextOverflow.ellipsis),
                  ),
                  if (routine.assignedWeekdays.isNotEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppTheme.mint,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        routine.weekdaySummary,
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.primaryBlue),
                      ),
                    ),
                ],
              ),
              if (routine.description.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(routine.description,
                    style: const TextStyle(color: Colors.grey, fontSize: 13)),
              ],
              if (routine.customWeekdays != null &&
                  routine.assignedWeekdays.isEmpty)
                Text('주간 일정 미적용 · 수정에서 저장하면 다시 적용돼요.',
                    style: Theme.of(context).textTheme.bodySmall),
              if (routine.exercises.isNotEmpty) ...[
                const SizedBox(height: 8),
                const Divider(height: 1),
                const SizedBox(height: 8),
                ...routine.exercises.take(5).map((ex) => Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        children: [
                          const Icon(Icons.circle,
                              size: 6, color: AppTheme.primaryBlue),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(ex.name,
                                style: const TextStyle(fontSize: 14)),
                          ),
                          Text(
                            ex.isCardio
                                ? '${ex.reps}분'
                                : '${ex.sets}x${ex.reps} / ${ex.weight}kg',
                            style: const TextStyle(
                                fontSize: 12, color: Colors.black54),
                          ),
                        ],
                      ),
                    )),
                if (routine.exercises.length > 5)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '+${routine.exercises.length - 5}개 더',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ),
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
