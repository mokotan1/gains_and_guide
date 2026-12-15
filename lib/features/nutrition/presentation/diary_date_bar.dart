import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../application/nutrition_providers.dart';

class DiaryDateBar extends ConsumerWidget {
  const DiaryDateBar({super.key});

  void _moveDay(WidgetRef ref, int days) {
    final date = ref.read(selectedDiaryDateProvider);
    ref.read(selectedDiaryDateProvider.notifier).state =
        DateTime(date.year, date.month, date.day + days);
  }

  Future<void> _pickDate(BuildContext context, WidgetRef ref) async {
    final selected = await showDatePicker(
        context: context,
        initialDate: ref.read(selectedDiaryDateProvider),
        firstDate: DateTime(1900),
        lastDate: DateTime(2200));
    if (selected != null && context.mounted) {
      ref.read(selectedDiaryDateProvider.notifier).state = selected;
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final date = nutritionDateKey(ref.watch(selectedDiaryDateProvider));
    return Row(children: [
      IconButton(
          tooltip: '이전 날짜',
          onPressed: () => _moveDay(ref, -1),
          icon: const Icon(Icons.chevron_left)),
      Expanded(
          child: TextButton(
              onPressed: () => _pickDate(context, ref),
              child: Text(date, textAlign: TextAlign.center))),
      IconButton(
          tooltip: '다음 날짜',
          onPressed: () => _moveDay(ref, 1),
          icon: const Icon(Icons.chevron_right)),
    ]);
  }
}
