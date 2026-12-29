import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/workout_provider.dart';
import '../../exercise_search/presentation/exercise_search_bottom_sheet.dart';
import '../../running/presentation/run_details.dart';
import '../../running/presentation/run_launcher.dart';
import '../data/routine_repository.dart';
import '../domain/exercise.dart';
import '../domain/routine.dart';

class RoutineCreateScreen extends ConsumerStatefulWidget {
  const RoutineCreateScreen({super.key, this.initial});

  final Routine? initial;

  @override
  ConsumerState<RoutineCreateScreen> createState() =>
      _RoutineCreateScreenState();
}

class _RoutineCreateScreenState extends ConsumerState<RoutineCreateScreen> {
  late final _nameController =
      TextEditingController(text: widget.initial?.name);
  late final _descController =
      TextEditingController(text: widget.initial?.description);
  late final _selectedWeekdays = (widget.initial?.customWeekdays ??
          widget.initial?.assignedWeekdays ??
          <int>[])
      .toSet();
  late final _exercises = List<Exercise>.of(widget.initial?.exercises ?? []);
  bool _isSaving = false;

  @override
  void dispose() {
    _nameController.dispose();
    _descController.dispose();
    super.dispose();
  }

  bool get _isValid =>
      _nameController.text.trim().isNotEmpty &&
      _selectedWeekdays.isNotEmpty &&
      _exercises.isNotEmpty;

  Future<void> _saveRoutine() async {
    if (!_isValid || _isSaving) return;
    setState(() => _isSaving = true);

    try {
      final routine = Routine(
        id: widget.initial?.id,
        name: _nameController.text.trim(),
        description: _descController.text.trim(),
        createdAt: widget.initial?.createdAt ??
            DateTime.now().toIso8601String().split('T').first,
        exercises: List.of(_exercises),
        assignedWeekdays: _selectedWeekdays.toList()..sort(),
      );

      final repo = ref.read(routineRepositoryProvider);
      final workout = ref.read(workoutProvider.notifier);
      final refreshed = await workout.changeSavedRoutine(() async {
        await repo.saveCustomRoutine(routine);
      });

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(refreshed
                ? '루틴이 저장됐어요.'
                : '루틴을 저장했어요. 현재 회차는 운동 화면에서 확인해 주세요.'),
            backgroundColor: AppTheme.success,
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('저장 실패: $e'), backgroundColor: AppTheme.danger),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _addExercise() async {
    FocusScope.of(context).unfocus();
    final result = await ExerciseSearchBottomSheet.show(context);
    if (result != null && mounted) {
      setState(() => _exercises.add(result));
    }
  }

  @override
  Widget build(BuildContext context) {
    const weekdayLabels = {
      1: '월',
      2: '화',
      3: '수',
      4: '목',
      5: '금',
      6: '토',
      7: '일'
    };

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.initial == null ? '내 루틴 추가' : '내 루틴 수정'),
      ),
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('루틴 정보',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _nameController,
                      decoration: InputDecoration(
                        labelText: '루틴 이름',
                        hintText: '예: 상체 운동 A',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _descController,
                      decoration: InputDecoration(
                        labelText: '설명 (선택)',
                        hintText: '예: 가슴/어깨 위주',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8)),
                      ),
                      maxLines: 2,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('운동하는 요일',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      children: weekdayLabels.entries.map((entry) {
                        final selected = _selectedWeekdays.contains(entry.key);
                        return FilterChip(
                          label: Text(entry.value),
                          selected: selected,
                          selectedColor: AppTheme.mint,
                          checkmarkColor: AppTheme.primary,
                          onSelected: (v) => setState(() {
                            v
                                ? _selectedWeekdays.add(entry.key)
                                : _selectedWeekdays.remove(entry.key);
                          }),
                        );
                      }).toList(),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('운동 목록',
                            style: TextStyle(
                                fontSize: 16, fontWeight: FontWeight.bold)),
                        TextButton.icon(
                          onPressed: _addExercise,
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('추가'),
                        ),
                      ],
                    ),
                    if (_exercises.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text('운동을 추가해 주세요',
                              style: TextStyle(color: AppTheme.muted)),
                        ),
                      )
                    else
                      ReorderableListView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _exercises.length,
                        onReorder: (oldIdx, newIdx) {
                          setState(() {
                            if (newIdx > oldIdx) newIdx--;
                            final item = _exercises.removeAt(oldIdx);
                            _exercises.insert(newIdx, item);
                          });
                        },
                        itemBuilder: (context, index) {
                          final ex = _exercises[index];
                          return ListTile(
                            key: ValueKey(ex.id),
                            leading: const Icon(Icons.drag_handle,
                                color: AppTheme.muted),
                            title: Text(ex.name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600)),
                            onTap: ex.runPlans.firstOrNull == null
                                ? null
                                : () async {
                                    final initial = ex.runPlans.first!;
                                    final updated = await openIndoor(
                                        context, ref, initial.kind,
                                        planOnly: true, plan: initial);
                                    if (updated == null ||
                                        !mounted ||
                                        _isSaving) {
                                      return;
                                    }
                                    final position = _exercises.indexOf(ex);
                                    if (position < 0) return;
                                    final minutes =
                                        (updated.seconds / 60).ceil();
                                    setState(() => _exercises[position] =
                                        ex.copyWith(
                                            reps: minutes,
                                            setReps: [...ex.setReps]..[0] =
                                                minutes,
                                            runPlans: [...ex.runPlans]..[0] =
                                                updated));
                                  },
                            subtitle: ex.runPlans.firstOrNull != null
                                ? RunSummary(
                                    run: ex.runPlans.first!, planned: true)
                                : Text(
                                    ex.isCardio
                                        ? '${ex.reps}분'
                                        : '${ex.sets}세트 x ${ex.reps}회 / ${ex.weight}kg',
                                    style:
                                        const TextStyle(color: AppTheme.muted),
                                  ),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  color: AppTheme.danger),
                              onPressed: () =>
                                  setState(() => _exercises.removeAt(index)),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _isValid && !_isSaving ? _saveRoutine : null,
                child: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white))
                    : const Text('루틴 저장',
                        style: TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold)),
              ),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}
