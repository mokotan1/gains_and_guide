import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/presentation/app_card.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/workout_provider.dart';
import '../../nutrition/application/nutrition_providers.dart';
import '../../weekly_report/application/workout_progress_providers.dart';

class TodayScreen extends ConsumerWidget {
  const TodayScreen({
    super.key,
    required this.onWorkout,
    required this.onPrograms,
    required this.onReport,
    required this.onNutrition,
    required this.onCalendar,
    required this.onProfile,
  });

  final VoidCallback onWorkout, onPrograms, onReport, onCalendar, onProfile;
  final ValueChanged<DateTime> onNutrition;

  Future<void> _startWorkout(
      BuildContext context, WorkoutNotifier session) async {
    onWorkout();
    try {
      await session.toggleWorkoutTimer();
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('운동 타이머를 저장하지 못했어요. 다시 시도해 주세요.')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(diaryClockProvider)();
    final date = nutritionDateKey(today);
    final workout = ref.watch(workoutProvider);
    final session = ref.read(workoutProvider.notifier);
    final sets = workout.fold(0, (sum, exercise) => sum + exercise.sets);
    final completed = workout.fold(
        0,
        (sum, exercise) =>
            sum + exercise.setStatus.where((done) => done).length);
    final active = session.sessionDate == date;
    final finished = active && session.isFinished;
    final started = active && (session.timer != null || completed > 0);
    final hasWorkout = active && workout.isNotEmpty;

    final volumes = ref.watch(sessionVolumeHistoryProvider(date));
    final latest = volumes.valueOrNull?.firstOrNull;
    final health = ref.watch(dayHealthProvider(date));
    final steps = health.valueOrNull?.$2.steps;
    final numbers = NumberFormat.decimalPattern('ko_KR');
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: AppTheme.navy,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Text('G/G',
                    style: TextStyle(
                        fontSize: 14,
                        color: AppTheme.accent,
                        fontWeight: FontWeight.w800)),
              ),
            ),
            const SizedBox(width: 8),
            const Flexible(child: Text('Gains & Guide', maxLines: 1)),
          ],
        ),
        actions: [
          IconButton(
              tooltip: '캘린더',
              onPressed: onCalendar,
              icon: const Icon(Icons.calendar_month_outlined)),
          IconButton(
              tooltip: '프로필',
              onPressed: onProfile,
              icon: const Icon(Icons.person_outline)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
        children: [
          Text(
              '${today.month}월 ${today.day}일 ${_weekdays[today.weekday - 1]}요일',
              style: theme.textTheme.labelMedium),
          const SizedBox(height: 4),
          Text('오늘', style: theme.textTheme.headlineMedium),
          const SizedBox(height: 16),
          DecoratedBox(
            decoration: BoxDecoration(
              color: AppTheme.navy,
              borderRadius: BorderRadius.circular(20),
              image: const DecorationImage(
                image: AssetImage('assets/images/training_hero.webp'),
                fit: BoxFit.cover,
                alignment: Alignment.centerRight,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: const LinearGradient(
                  colors: [AppTheme.navy, Color(0xF2142D30), Color(0x94142D30)],
                  stops: [0, .38, 1],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      finished
                          ? '운동 완료'
                          : started
                              ? '운동 진행 중'
                              : '오늘의 운동',
                      style: theme.textTheme.labelMedium
                          ?.copyWith(color: AppTheme.accent),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      hasWorkout ? workout.first.name : '오늘은 어떤 운동을 할까요?',
                      style: theme.textTheme.headlineSmall
                          ?.copyWith(color: Colors.white),
                    ),
                    if (hasWorkout) ...[
                      const SizedBox(height: 6),
                      Text(
                        '운동 ${workout.length}종목 · ${started || finished ? '$completed / ' : ''}$sets세트',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: Colors.white),
                      ),
                    ],
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: finished
                          ? onReport
                          : hasWorkout
                              ? started
                                  ? onWorkout
                                  : () => _startWorkout(context, session)
                              : onPrograms,
                      child: Text(finished
                          ? '리포트 보기'
                          : started
                              ? '이어서 운동'
                              : hasWorkout
                                  ? '운동 시작'
                                  : '프로그램 둘러보기'),
                    ),
                    if (!hasWorkout)
                      TextButton(
                        onPressed: onWorkout,
                        style:
                            TextButton.styleFrom(foregroundColor: Colors.white),
                        child: const Text('운동 직접 기록'),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            title: '최근 루틴 총볼륨',
            footer: TextButton.icon(
              onPressed: onReport,
              icon: const Icon(Icons.show_chart),
              label: const Text('리포트 보기'),
            ),
            child: Text(
              latest == null
                  ? (volumes.isLoading ? '기록 불러오는 중' : '운동 기록을 남기면 표시돼요.')
                  : latest.total > 0
                      ? '${numbers.format(latest.total)} kg'
                      : '${latest.recorded}세트',
              style: latest == null ? null : theme.textTheme.headlineSmall,
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            title: '하루 걸음',
            footer: TextButton.icon(
              onPressed: () => onNutrition(today),
              icon: const Icon(Icons.restaurant_outlined),
              label: const Text('식단과 걸음 보기'),
            ),
            child: Text(
              steps != null ? '${numbers.format(steps)}보' : '걸음 기록이 없어요.',
              style: steps == null ? null : theme.textTheme.headlineSmall,
            ),
          ),
        ],
      ),
    );
  }

  static const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];
}
