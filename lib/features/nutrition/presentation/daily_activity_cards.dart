import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/presentation/app_card.dart';
import '../../../core/providers/repository_providers.dart';
import '../../home/presentation/body_profile_screen.dart';
import '../application/energy_budget_providers.dart';
import '../application/nutrition_providers.dart';
import '../data/diary_health_repository.dart' show readPartialSamsungSteps;
import '../domain/daily_energy.dart';
import '../domain/food_entry.dart';
import 'body_composition_screen.dart';
import 'diary_steps_status.dart';
import 'energy_burn_chart.dart';
import 'energy_budget_card.dart';
import 'step_notification_switch.dart';

final _number = NumberFormat.decimalPattern('ko_KR');
final _decimal = NumberFormat('0.#', 'ko_KR');
const _stepsGoal = 10000;

enum _BudgetEdit { body, goal }

class DailyActivityCards extends ConsumerStatefulWidget {
  const DailyActivityCards({
    super.key,
    required this.date,
    this.showEnergyBudget = false,
    this.diary = false,
    this.stepsFirst = false,
    this.afterEnergyBudget,
  });

  final String date;
  final bool showEnergyBudget;
  final bool diary;
  final bool stepsFirst;
  final Widget? afterEnergyBudget;

  @override
  ConsumerState<DailyActivityCards> createState() => _DailyActivityCardsState();
}

class _DailyActivityCardsState extends ConsumerState<DailyActivityCards>
    with WidgetsBindingObserver {
  bool _working = false;
  bool _openingBody = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_working) {
      ref.invalidate(dayHealthProvider(widget.date));
    }
  }

  Future<void> _sync({bool authorize = false, bool install = false}) async {
    if (_working) return;
    setState(() => _working = true);
    final repository = ref.read(diaryHealthRepositoryProvider);
    try {
      if (install) {
        await repository.openInstallPage();
      } else if (authorize) {
        await repository.requestPermissions();
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('헬스 커넥트를 열지 못했어요. 기기 설정에서 확인해 주세요.')),
        );
      }
    } finally {
      if (mounted) {
        ref.invalidate(dayHealthProvider(widget.date));
        setState(() => _working = false);
      }
    }
  }

  Future<void> _compareSteps() async {
    if (_working) return;
    final date = widget.date;
    setState(() => _working = true);
    try {
      final (window, health) =
          await ref.refresh(dayHealthProvider(date).future);
      if (!mounted || widget.date != date || !window.isToday) return;
      if (!health.stepsPermission ||
          health.stepsReadFailed ||
          health.samsungReadFailed) {
        _showComparisonUnavailable();
        return;
      }
      final partial = health.samsungSteps == null
          ? null
          : await readPartialSamsungSteps(window);
      if (!mounted || widget.date != date) return;
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => _StepComparison(
          partial: partial,
          through: window.end,
          health: health,
          samsung: health.samsungSteps,
        ),
      );
    } catch (_) {
      if (!mounted || widget.date != date) return;
      _showComparisonUnavailable();
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  void _showComparisonUnavailable() {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('걸음 출처를 비교하지 못했어요. 헬스 커넥트 연결을 확인해 주세요.'),
    ));
  }

  Future<void> _authorizeHistory() async {
    if (_working) return;
    setState(() => _working = true);
    try {
      final granted = await ref
          .read(diaryHealthRepositoryProvider)
          .requestHistoryPermission();
      if (!granted && mounted) _showHistoryUnavailable();
    } catch (_) {
      if (mounted) _showHistoryUnavailable();
    } finally {
      if (mounted) {
        ref.invalidate(dayHealthProvider(widget.date));
        setState(() => _working = false);
      }
    }
  }

  void _showHistoryUnavailable() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
          content: Text('이전 건강 기록 권한을 확인해 주세요. 기기에 따라 이 권한을 지원하지 않을 수 있어요.')),
    );
  }

  Future<void> _editBody(BodyCompositionMeasurement? measurement) async {
    if (_openingBody) return;
    setState(() => _openingBody = true);
    final owner = ref.read(userIdentityProvider).userId;
    final date = DateTime.parse(widget.date);
    final today = DateUtils.dateOnly(ref.read(diaryClockProvider)());
    final selected = date.isAfter(today) ? today : date;
    var initial = measurement;
    try {
      if (initial == null) {
        final profile =
            await ref.read(bodyProfileRepositoryProvider).getProfile();
        double? positive(Object? amount) =>
            amount is num && amount.isFinite && amount > 0
                ? amount.toDouble()
                : null;
        initial = BodyCompositionMeasurement(
          date: nutritionDateKey(selected),
          weightKg: positive(profile?['weight']),
          muscleKg: positive(profile?['muscle_mass']),
        );
      }
    } catch (_) {
      // The editor still accepts a new measurement if no profile can be read.
    }
    int? birthYear;
    if (mounted && initial?.ageYears == null) {
      try {
        final profile = await ref.read(onboardingProfileProvider.future);
        birthYear = profile?.birthYear;
      } catch (_) {
        // Age can be entered directly when the profile is unavailable.
      }
    }
    if (!mounted) return;
    if (owner == ref.read(userIdentityProvider).userId) {
      await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => BodyCompositionScreen(
          date: selected,
          owner: owner,
          initial: initial,
          birthYear: birthYear,
        ),
      ));
    }
    if (mounted) setState(() => _openingBody = false);
  }

  Future<void> _editEnergyBudget(VoidCallback? editBody) async {
    final choice = await showModalBottomSheet<_BudgetEdit>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.monitor_weight_outlined),
                title: const Text('체성분 수정'),
                enabled: editBody != null,
                onTap: () => Navigator.pop(context, _BudgetEdit.body),
              ),
              ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: const Text('섭취 목표 수정'),
                onTap: () => Navigator.pop(context, _BudgetEdit.goal),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case _BudgetEdit.body:
        editBody?.call();
      case _BudgetEdit.goal:
        await Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => const BodyProfileScreen(),
        ));
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final date = widget.date;
    final snapshot = ref.watch(dayHealthProvider(date));
    final body = ref.watch(bodyCompositionProvider(date));
    final budget =
        widget.showEnergyBudget ? ref.watch(energyBudgetProvider(date)) : null;
    final loggedEntries = budget?.hasError == true
        ? ref.watch(foodEntriesProvider(date)).valueOrNull
        : null;
    final now = ref.watch(diaryClockProvider)();
    final window = snapshot.valueOrNull?.$1 ??
        DiaryEnergyWindow.forDate(DateTime.parse(date), now: now);
    final health = snapshot.valueOrNull?.$2 ?? const DiaryHealthDay();
    final live = !widget.diary &&
            window.isToday &&
            health.stepsPermission &&
            !kIsWeb &&
            defaultTargetPlatform == TargetPlatform.android
        ? ref.watch(liveStepsProvider).valueOrNull
        : null;
    final current = live != null && live.date == date ? live : null;
    final displaySteps = current?.steps ?? health.steps;
    final samsung = current == null ? health.samsungSteps : current.samsung;
    final local = current == null
        ? health.usingLocalSteps
        : displaySteps != null && displaySteps != health.healthConnectSteps;
    final canManageHealth =
        !window.isFuture && !snapshot.isLoading && !_working;
    final editBody = _openingBody || body.isLoading
        ? null
        : () => _editBody(body.valueOrNull);
    final stepsCard = widget.diary
        ? null
        : AppCard(
            title: '하루 걸음',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (snapshot.isLoading || _working)
                  const LinearProgressIndicator(semanticsLabel: '헬스 커넥트 동기화 중'),
                if (displaySteps case final steps?)
                  _StepsReading(steps: steps)
                else
                  Text(
                    diaryStepsStatusLabel(
                      health: snapshot.valueOrNull?.$2,
                      loading: snapshot.isLoading,
                      failed: snapshot.hasError,
                      isFuture: window.isFuture,
                    ),
                  ),
                if (samsung != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                        health.samsungReadFailed
                            ? '삼성 헬스 · 마지막 동기화 기준'
                            : '삼성 헬스 하루 합계',
                        style: Theme.of(context).textTheme.bodySmall),
                  )
                else if (window.isToday && local)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      health.healthConnectSteps == null
                          ? '휴대폰 당일 집계 · 헬스 커넥트 동기화 대기 중'
                          : '휴대폰 당일 집계 기준 · 헬스 커넥트 ${_number.format(health.healthConnectSteps)}보',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                if (window.isToday &&
                    !kIsWeb &&
                    defaultTargetPlatform == TargetPlatform.android)
                  StepNotificationSwitch(connected: health.stepsPermission),
                if (canManageHealth) ...[
                  if (!snapshot.hasError &&
                      (health.status == DiaryHealthStatus.unavailable ||
                          health.status == DiaryHealthStatus.updateRequired))
                    TextButton(
                        onPressed: () => _sync(install: true),
                        child: const Text('설치·업데이트'))
                  else if (snapshot.hasError ||
                      health.status == DiaryHealthStatus.ready)
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (!snapshot.hasError && !health.stepsPermission)
                          OutlinedButton(
                            onPressed: () => _sync(authorize: true),
                            child: const Text('헬스 커넥트 연결'),
                          ),
                        if (snapshot.hasError || health.stepsPermission)
                          TextButton.icon(
                            onPressed: _sync,
                            icon: const Icon(Icons.sync),
                            label: const Text('다시 동기화'),
                          ),
                        if (window.isToday &&
                            health.stepsPermission &&
                            !snapshot.hasError &&
                            !kIsWeb &&
                            defaultTargetPlatform == TargetPlatform.android)
                          TextButton(
                            onPressed: _compareSteps,
                            child: const Text('출처 비교'),
                          ),
                        if (health.needsHistoryPermission)
                          TextButton(
                            onPressed: _authorizeHistory,
                            child: const Text('이전 기록 읽기 권한'),
                          ),
                      ],
                    ),
                ],
              ],
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.stepsFirst && stepsCard != null) ...[
          stepsCard,
          const SizedBox(height: 12),
        ],
        if (budget != null) ...[
          budget.when(
            skipLoadingOnReload: true,
            loading: () => const AppCard(
              child: Text('칼로리 한도를 불러오는 중이에요.'),
            ),
            error: (_, __) => AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (loggedEntries != null) ...[
                    if (loggedEntries.isEmpty)
                      const Text('식사 미기록')
                    else ...[
                      const Text('먹은 칼로리'),
                      Text(
                          '${_number.format(totalIntakeCalories(loggedEntries))} kcal'),
                    ],
                    const SizedBox(height: 8),
                  ],
                  const Text('칼로리 한도를 불러오지 못했어요.'),
                  TextButton(
                    onPressed: () => refreshEnergyBudget(ref, date),
                    child: const Text('다시 시도'),
                  ),
                ],
              ),
            ),
            data: (value) => EnergyBudgetCard(
              diary: widget.diary,
              budget: value,
              through: window.end,
              onEdit: () => _editEnergyBudget(editBody),
              onAuthorizeEnergy: canManageHealth &&
                      !snapshot.hasError &&
                      health.status == DiaryHealthStatus.ready &&
                      health.stepsPermission &&
                      !health.energyPermission &&
                      !health.activeEnergyPermission &&
                      health.deviceActiveKcal == null &&
                      health.deviceTotalKcal == null
                  ? () => _sync(authorize: true)
                  : null,
            ),
          ),
          const SizedBox(height: 12),
          if (widget.afterEnergyBudget case final card?) ...[
            card,
            const SizedBox(height: 12),
          ],
        ],
        if (!widget.stepsFirst && stepsCard != null) stepsCard,
        if (!widget.diary) ...[
          const SizedBox(height: 12),
          _BodyCard(
            window: window,
            measurement: body.valueOrNull,
            loading: body.isLoading,
            failed: body.hasError,
            onEdit: editBody,
          ),
        ],
      ],
    );
  }
}

class _StepComparison extends StatelessWidget {
  const _StepComparison({
    required this.partial,
    required this.through,
    required this.health,
    required this.samsung,
  });

  final DateTime through;
  final int? partial;
  final DiaryHealthDay health;
  final int? samsung;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = health.healthConnectSteps;
    final explanation = samsung == null
        ? '삼성 헬스에서 공유한 걸음 기록이 없어요. 헬스 커넥트에서 삼성 헬스의 걸음 쓰기 권한을 확인해 주세요.'
        : samsung != total
            ? '전체 집계와 달라도 앱과 알림에는 삼성 헬스가 공유한 걸음을 표시해요.'
            : '삼성 헬스가 공유한 값과 전체 집계가 같아요. 삼성 헬스 화면과 다르면 동기화 상태를 확인해 주세요.';
    Widget row(String label, int? count) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(label),
                Text(
                  count == null ? '기록 없음' : '${_number.format(count)}보',
                  style: theme.textTheme.titleMedium,
                ),
              ]),
        );
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('걸음 출처 비교', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text('오늘 하루 합계 · ${DateFormat('HH:mm').format(through)} 조회',
              style: theme.textTheme.bodySmall),
          const SizedBox(height: 16),
          row('삼성 헬스 공유량', samsung),
          row('헬스 커넥트 전체', total),
          const Divider(),
          row('이 앱에 표시된 걸음', health.steps),
          const SizedBox(height: 12),
          if (partial != null && samsung != null && partial! < samsung!) ...[
            const Divider(),
            row('이전 방식 · 현재 시각까지', partial),
            const Text(
                '삼성 헬스의 하루 기록을 현재 시각에서 자르면 걸음이 적게 집계돼요. 앱과 알림은 하루 합계를 사용해요.'),
          ] else
            Text(explanation),
          if (health.usingLocalSteps) ...[
            const SizedBox(height: 8),
            const Text('이 앱은 오늘의 집계 최댓값과 휴대폰 센서 추정치 중 큰 값을 표시해요.'),
          ],
          const SizedBox(height: 16),
          FilledButton(
              onPressed: () => Navigator.pop(context), child: const Text('닫기')),
        ]),
      ),
    );
  }
}

class _StepsReading extends StatelessWidget {
  const _StepsReading({required this.steps});

  final int steps;

  @override
  Widget build(BuildContext context) {
    final difference = steps - _stepsGoal;
    final status = difference > 0
        ? '목표보다 ${_number.format(difference)}보 더 걸음'
        : difference == 0
            ? '10,000보 목표 달성'
            : '목표까지 ${_number.format(difference.abs())}보';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('${_number.format(steps)}보',
            style: Theme.of(context).textTheme.headlineMedium),
        Text(status),
        const SizedBox(height: 8),
        LinearProgressIndicator(
          value: (steps / _stepsGoal).clamp(0.0, 1.0),
          minHeight: 10,
          borderRadius: BorderRadius.circular(8),
          semanticsLabel: '하루 걸음',
          semanticsValue: '${_number.format(steps)}보, 목표 10,000보',
        ),
        if (difference != 0)
          Align(
            alignment: Alignment.centerRight,
            child: Text('목표 10,000보',
                style: Theme.of(context).textTheme.bodySmall),
          ),
      ],
    );
  }
}

class _BodyCard extends StatelessWidget {
  const _BodyCard({
    required this.window,
    required this.measurement,
    required this.loading,
    required this.failed,
    required this.onEdit,
  });

  final DiaryEnergyWindow window;
  final BodyCompositionMeasurement? measurement;
  final bool loading;
  final bool failed;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final body = measurement;
    final dailyBmr = body?.dailyBmr;
    return AppCard(
      title: '기초대사량',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (dailyBmr != null) ...[
            Text('${_number.format(dailyBmr.round())} kcal/일',
                style: Theme.of(context).textTheme.titleLarge),
            if (!window.isFuture) ...[
              const SizedBox(height: 8),
              EnergyProgress(
                label: '하루 기초대사량 대비 경과분',
                value: dailyBmr * window.elapsedDayFraction,
                total: dailyBmr,
                color: Theme.of(context).colorScheme.secondary,
                height: 14,
              ),
              if (window.isToday) ...[
                const SizedBox(height: 4),
                Text(
                    '${DateFormat('HH:mm').format(window.end)}까지 '
                    '${_number.format((dailyBmr * window.elapsedDayFraction).round())} kcal',
                    style: Theme.of(context).textTheme.bodySmall),
              ],
              const SizedBox(height: 12),
            ],
          ] else
            Text(loading
                ? '체성분을 불러오는 중이에요.'
                : failed
                    ? '체성분을 불러오지 못했어요.'
                    : '키와 체중으로 추정할 수 있어요.'),
          if (body != null) ...[
            Text('측정일 · ${body.date}'),
            if (body.weightKg case final weight?)
              Text('체중 · ${_decimal.format(weight)} kg')
            else if (dailyBmr != null)
              const Text('체중을 함께 저장하면 앱 운동 소모를 계산할 수 있어요.'),
            if (body.heightCm case final height?)
              Text('키 · ${_decimal.format(height)} cm'),
            if (body.muscleKg case final muscle?)
              Text('골격근량 · ${_decimal.format(muscle)} kg'),
            if (body.leanMassKg case final lean?)
              Text('제지방량 ${_decimal.format(lean)} kg 기준 추정')
            else if (body.kind == BodyCompositionKind.measuredBmr)
              const Text('검사표 입력값')
            else if (body.kind == BodyCompositionKind.heightWeight)
              const Text('키·체중 기반 추정'),
          ],
          TextButton.icon(
            onPressed: onEdit,
            icon: const Icon(Icons.edit_outlined),
            label: Text(body == null ? '체성분 입력' : '체성분 입력·수정'),
          ),
        ],
      ),
    );
  }
}
