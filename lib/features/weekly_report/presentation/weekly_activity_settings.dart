import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/repository_providers.dart';
import '../application/weekly_activity_view.dart';
import '../application/workout_progress_providers.dart';
import 'widgets/weekly_activity_card.dart';

Future<void> openWeeklyActivitySettings(BuildContext context) =>
    Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const WeeklyActivitySettings()));

class WeeklyActivitySettings extends ConsumerStatefulWidget {
  const WeeklyActivitySettings({super.key});

  @override
  ConsumerState<WeeklyActivitySettings> createState() =>
      _WeeklyActivitySettingsState();
}

class _WeeklyActivitySettingsState
    extends ConsumerState<WeeklyActivitySettings> {
  WeeklyActivityView? _choice;
  bool _saving = false;

  Future<void> _save(WeeklyActivityView view) async {
    setState(() => _saving = true);
    try {
      await ref.read(weeklyActivityViewProvider.notifier).save(view);
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('표시 방식을 저장하지 못했어요. 다시 시도해 주세요.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(userIdentityProvider.select((user) => user.userId), (_, __) {
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop();
      }
    });
    final saved = ref.watch(weeklyActivityViewProvider);
    final view = _choice ?? saved.asData?.value ?? WeeklyActivityView.summary;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
          title: const FittedBox(
              fit: BoxFit.scaleDown, child: Text('주간 운동 표시 방식'))),
      body: SafeArea(
          child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('심폐 지구력 탭에 표시할 카드를 고르세요.', style: theme.textTheme.bodySmall),
          if (saved.hasError)
            TextButton(
              onPressed: () => ref.invalidate(weeklyActivityViewProvider),
              child: const Text('저장된 설정을 다시 불러오기'),
            ),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final item in WeeklyActivityView.values)
              ChoiceChip(
                label: Text(item.label),
                labelStyle: theme.textTheme.labelSmall?.copyWith(
                    color:
                        view == item ? colors.onSecondary : colors.onSurface),
                showCheckmark: false,
                selectedColor: colors.secondary,
                selected: view == item,
                onSelected:
                    _saving ? null : (_) => setState(() => _choice = item),
              ),
          ]),
          const SizedBox(height: 24),
          Text('미리보기 · 예시 기록', style: theme.textTheme.labelMedium),
          const SizedBox(height: 8),
          WeeklyActivityCard(
            view: view,
            preview: true,
            end: DateTime(2026, 12, 16),
            weeks: [
              WorkoutActivityWeek(DateTime(2026, 11, 23), 0, null),
              WorkoutActivityWeek(DateTime(2026, 11, 30), 0, null),
              WorkoutActivityWeek(DateTime(2026, 12, 7), 3, 124.95),
              WorkoutActivityWeek(DateTime(2026, 12, 14), 2, 112.9),
            ],
          ),
          Text('근력과 유산소를 같은 날 해도 하루로 세요.', style: theme.textTheme.bodySmall),
        ],
      )),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: FilledButton(
          onPressed: _saving || saved.isLoading ? null : () => _save(view),
          child: Text(_saving ? '저장 중' : '적용하기'),
        ),
      ),
    );
  }
}
