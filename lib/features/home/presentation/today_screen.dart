import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/presentation/app_card.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/workout_provider.dart';
import '../../nutrition/application/nutrition_providers.dart';
import '../../nutrition/presentation/diary_steps_status.dart';
import '../../weekly_report/application/workout_progress_providers.dart';
import 'workout_set_progress.dart';
import '../../running/presentation/run_launcher.dart';

class TodayScreen extends ConsumerWidget {
  const TodayScreen({
    super.key,
    required this.onWorkout,
    required this.onPrograms,
    required this.onReport,
    required this.onSteps,
    required this.onCalendar,
    required this.onProfile,
  });

  final VoidCallback onWorkout, onPrograms, onReport, onCalendar, onProfile;
  final ValueChanged<DateTime> onSteps;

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
    final progress = WorkoutSetProgress(workout);
    final finished = session.sessionDate == date && session.isFinished;
    final started = !session.isFinished &&
        (session.timer != null || session.hasUnfinishedRecordedSets);
    final previous = started && session.sessionDate != date;
    final planned =
        workout.isNotEmpty && (session.sessionDate == date || previous);
    final next = planned && !finished && progress.nextIndex >= 0
        ? workout[progress.nextIndex]
        : null;
    final pendingSave = !finished && planned && progress.complete;
    final health = ref.watch(dayHealthProvider(date));
    final steps = health.valueOrNull?.$2.steps;
    final numbers = NumberFormat.decimalPattern('ko_KR');
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (
      String status,
      String action,
      IconData icon,
      VoidCallback callback
    ) primary;
    if (finished) {
      primary = ('운동 완료', '리포트 보기', Icons.insights, onReport);
    } else if (pendingSave) {
      primary =
          ('모든 세트 기록 완료', '기록 확인하기', Icons.fact_check_outlined, onWorkout);
    } else if (previous ||
        session.timer?.isRunning == true ||
        (started && !planned)) {
      primary = ('운동 진행 중', '이어서 운동', Icons.arrow_forward_rounded, onWorkout);
    } else if (planned) {
      final paused = session.timer != null;
      primary = (
        paused
            ? '타이머 일시정지'
            : started
                ? '미완료 운동'
                : '오늘의 운동',
        paused ? '운동 계속' : '운동 시작',
        Icons.play_arrow_rounded,
        () => _startWorkout(context, session)
      );
    } else if (session.cardioDeferred) {
      primary = ('유산소 휴식', '리포트 보기', Icons.insights, onReport);
    } else {
      primary = ('오늘의 운동', '프로그램 둘러보기', Icons.event_note_outlined, onPrograms);
    }
    final (status, action, icon, callback) = primary;
    final title = finished
        ? '운동을 저장했어요'
        : pendingSave
            ? '운동을 마칠까요?'
            : next?.name ??
                (started
                    ? '운동 타이머'
                    : session.cardioDeferred
                        ? '주간 부하\n기준선 도달'
                        : '운동을 선택해 보세요');
    final nextSet = next?.setStatus.indexOf(false) ?? -1;
    String? target;
    if (next != null && nextSet >= 0) {
      final load = next.setWeights[nextSet];
      final perHand = next.calendarDetails?.perHand == true ? '한 손 ' : '';
      final weight = load > 0 && !next.isCardio && !next.isBodyweight
          ? '$perHand${numbers.format(load)}kg × '
          : '';
      target =
          '목표 $weight${next.targetRepsLabel(nextSet)}${next.targetUnitLabel}';
    }
    return Scaffold(
      appBar: AppBar(
        title: LayoutBuilder(
            builder: (context, bounds) => Row(
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: AppTheme.navy,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Padding(
                        padding: EdgeInsets.all(6),
                        child: Text('G/G',
                            semanticsLabel: 'Gains & Guide',
                            style: TextStyle(
                                fontSize: 14,
                                color: AppTheme.accent,
                                fontWeight: FontWeight.w800)),
                      ),
                    ),
                    if (bounds.maxWidth >=
                        MediaQuery.textScalerOf(context).scale(215)) ...[
                      const SizedBox(width: 8),
                      const Flexible(
                          child: ExcludeSemantics(
                              child: Text('Gains & Guide', maxLines: 1))),
                    ],
                  ],
                )),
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
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  children: [
                    Text('오늘', style: theme.textTheme.headlineMedium),
                    Text(
                        '${today.month}월 ${today.day}일 ${_weekdays[today.weekday - 1]}요일',
                        style: theme.textTheme.labelMedium),
                  ],
                ),
                const SizedBox(height: 14),
                _WorkoutHero(
                  title: title,
                  status: previous
                      ? '${_monthDay(session.sessionDate)} · 이전 회차'
                      : status,
                  target: target,
                  progress: planned ? progress : null,
                  details: [
                    if (planned) '${workout.length}종목',
                    if (session.cardioDeferred) '유산소 휴식',
                  ],
                  action: action,
                  icon: icon,
                  onPressed: callback,
                  onManual:
                      !planned && !started && !finished ? onWorkout : null,
                ),
                const SizedBox(height: 10),
                FilledButton.tonalIcon(
                  onPressed: () => chooseRun(context, ref, onWorkout),
                  icon: const Icon(Icons.directions_run_rounded),
                  label: Text(session.timer == null
                      ? '러닝 시작 · 유산소 기록'
                      : '유산소 추가 · 이어서 기록'),
                ),
                const SizedBox(height: 16),
                _WeeklyWorkoutCard(today: today, onCalendar: onCalendar),
                const SizedBox(height: 12),
                _ActivityLink(
                  title: '하루 걸음',
                  value: steps == null ? null : '${numbers.format(steps)}보',
                  fallback: diaryStepsStatusLabel(
                      health: health.valueOrNull?.$2,
                      loading: health.isLoading,
                      failed: health.hasError),
                  icon: Icons.directions_walk_rounded,
                  tint: colors.secondaryContainer,
                  color: colors.secondary,
                  link: '걸음과 소모 열량 보기',
                  onTap: () => onSteps(today),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _monthDay(String date) {
    final d = DateTime.tryParse(date);
    return d == null ? date : '${d.month}월 ${d.day}일';
  }

  static const _weekdays = ['월', '화', '수', '목', '금', '토', '일'];
}

class _WeeklyWorkoutCard extends ConsumerWidget {
  const _WeeklyWorkoutCard({required this.today, required this.onCalendar});
  final DateTime today;
  final VoidCallback onCalendar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = weeklyWorkoutDaysProvider(nutritionDateKey(today));
    final days = ref.watch(provider);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final data = days.asData?.value;
    Widget day(int weekday) {
      final active = data!.weekdays.contains(weekday);
      final current = weekday == today.weekday;
      final label = TodayScreen._weekdays[weekday - 1];
      return Expanded(
        child: Semantics(
          label: '${current ? "오늘 " : ""}$label요일${active ? ", 운동 완료" : ""}',
          excludeSemantics: true,
          child: Column(children: [
            Text(label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: current ? colors.secondary : colors.onSurfaceVariant,
                  fontWeight: current ? FontWeight.bold : null,
                )),
            const SizedBox(height: 6),
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: active
                    ? colors.secondary
                    : colors.secondary.withValues(alpha: .10),
                border: current
                    ? Border.all(color: colors.secondary, width: 2)
                    : null,
              ),
              child: active
                  ? Icon(Icons.check_rounded,
                      size: 19, color: colors.onSecondary)
                  : null,
            ),
          ]),
        ),
      );
    }

    return AppCard(
      onTap: onCalendar,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LayoutBuilder(builder: (context, bounds) {
          final compact =
              bounds.maxWidth < MediaQuery.textScalerOf(context).scale(280);
          final title = Text('주간 운동 일수', style: theme.textTheme.titleMedium);
          final arrow =
              Icon(Icons.chevron_right_rounded, color: colors.onSurfaceVariant);
          if (data == null) return title;
          final count = Text('${data.weekdays.length}일',
              style: theme.textTheme.titleLarge
                  ?.copyWith(color: colors.secondary));
          final previous =
              Text('지난주 ${data.previous}일', style: theme.textTheme.labelSmall);
          if (compact) {
            return Column(children: [
              Row(children: [Expanded(child: title), arrow]),
              Row(children: [count, const Spacer(), previous]),
            ]);
          }
          return Row(children: [
            title,
            const SizedBox(width: 8),
            count,
            const Spacer(),
            previous,
            arrow,
          ]);
        }),
        const SizedBox(height: 12),
        if (data != null)
          Row(children: [for (var i = 1; i <= 7; i++) day(i)])
        else if (days.hasError)
          TextButton.icon(
            onPressed: () {
              ref.invalidate(recentCardioProvider(nutritionDateKey(today)));
              ref.invalidate(provider);
            },
            icon: const Icon(Icons.refresh),
            label: const Text('운동 일수 다시 불러오기'),
          )
        else
          const Center(
              child: CircularProgressIndicator(semanticsLabel: '운동 일수 불러오는 중')),
      ]),
    );
  }
}

class _WorkoutHero extends StatelessWidget {
  const _WorkoutHero(
      {required this.title,
      required this.status,
      required this.target,
      required this.progress,
      required this.details,
      required this.action,
      required this.icon,
      required this.onPressed,
      required this.onManual});
  final String title, status, action;
  final String? target;
  final IconData icon;
  final List<String> details;
  final WorkoutSetProgress? progress;
  final VoidCallback onPressed;
  final VoidCallback? onManual;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(20);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.navy,
        borderRadius: radius,
        image: const DecorationImage(
            image: AssetImage('assets/images/training_hero.webp'),
            fit: BoxFit.cover,
            alignment: Alignment.centerRight),
      ),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: radius,
          gradient: const LinearGradient(
            colors: [AppTheme.navy, Color(0xEB142D30), Color(0xA6142D30)],
            stops: [0, .39, 1],
          ),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(status,
              style: text.labelMedium?.copyWith(
                  color: AppTheme.accent, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Text(title, style: text.headlineSmall?.copyWith(color: Colors.white)),
          if (target != null) ...[
            const SizedBox(height: 4),
            Text(target!,
                style: text.titleSmall?.copyWith(color: Colors.white)),
          ],
          if (progress case final p?) ...[
            const SizedBox(height: 20),
            SizedBox(
                width: double.infinity,
                child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      for (final label in [
                        details.join(' · '),
                        '${p.recorded} / ${p.total}세트'
                      ])
                        Text(label,
                            style:
                                text.bodySmall?.copyWith(color: Colors.white)),
                    ])),
            const SizedBox(height: 8),
            p.bar(context, color: AppTheme.accent, track: Colors.white30),
          ],
          const SizedBox(height: 20),
          Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: onPressed,
                  icon: Icon(icon),
                  label: Text(action),
                  style: FilledButton.styleFrom(
                      backgroundColor: AppTheme.accent,
                      foregroundColor: AppTheme.navy),
                ),
                if (onManual != null)
                  TextButton(
                      onPressed: onManual,
                      style:
                          TextButton.styleFrom(foregroundColor: Colors.white),
                      child: const Text('운동 직접 기록')),
              ]),
        ]),
      ),
    );
  }
}

class _ActivityLink extends StatelessWidget {
  const _ActivityLink(
      {required this.title,
      required this.value,
      required this.fallback,
      required this.icon,
      required this.color,
      required this.tint,
      required this.link,
      required this.onTap});
  final String title, fallback, link;
  final String? value;
  final IconData icon;
  final Color color, tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
        button: true,
        child: AppCard(
          onTap: onTap,
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              CircleAvatar(
                  radius: 20,
                  backgroundColor: tint,
                  foregroundColor: color,
                  child: Icon(icon)),
              const SizedBox(width: 12),
              Expanded(child: Text(title, style: text.titleSmall)),
              const Icon(Icons.chevron_right_rounded),
            ]),
            const SizedBox(height: 8),
            Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 4,
                children: [
                  Text(value ?? fallback,
                      style:
                          value == null ? text.bodySmall : text.headlineSmall),
                  Text(link,
                      style: text.labelMedium?.copyWith(
                          color: color, fontWeight: FontWeight.w600)),
                ]),
          ]),
        ));
  }
}
