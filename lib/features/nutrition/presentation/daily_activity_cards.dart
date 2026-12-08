import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/presentation/app_card.dart';
import '../../../core/providers/repository_providers.dart';
import '../application/nutrition_providers.dart';
import '../domain/daily_energy.dart';
import 'body_composition_screen.dart';

final _number = NumberFormat.decimalPattern('ko_KR');
final _decimal = NumberFormat('0.#', 'ko_KR');
const _stepsGoal = 10000;

class DailyActivityCards extends ConsumerStatefulWidget {
  const DailyActivityCards({super.key, required this.date});

  final String date;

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

  @override
  Widget build(BuildContext context) {
    final date = widget.date;
    final snapshot = ref.watch(dayHealthProvider(date));
    final body = ref.watch(bodyCompositionProvider(date));
    final entries = ref.watch(foodEntriesProvider(date));
    final recordedActivity =
        ref.watch(recordedActivityEnergyProvider(date)).valueOrNull;
    final window = snapshot.valueOrNull?.$1 ??
        DiaryEnergyWindow.forDate(DateTime.parse(date),
            now: ref.read(diaryClockProvider)());
    final health = snapshot.valueOrNull?.$2 ?? const DiaryHealthDay();
    final foods = entries.valueOrNull;
    final comparison = DailyEnergyComparison(
      window: window,
      recordedIntakeKcal: foods == null || foods.isEmpty
          ? null
          : foods.fold<int>(0, (sum, food) => sum + food.calories),
      body: body.valueOrNull,
      health: health,
      workoutKcal: recordedActivity?.workoutKcal,
      walkingKcal: recordedActivity?.walkingKcal,
      localWorkoutKcal: recordedActivity?.localWorkoutKcal,
      addLocalWorkoutToDeviceActive:
          recordedActivity?.addLocalWorkoutToDeviceActive ?? false,
    );
    final olderHistory = health.stepsReadFailed &&
        window.start.isBefore(
            ref.read(diaryClockProvider)().subtract(const Duration(days: 30)));
    final editBody = _openingBody || body.isLoading
        ? null
        : () => _editBody(body.valueOrNull);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          title: '하루 걸음',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (snapshot.isLoading || _working)
                const LinearProgressIndicator(semanticsLabel: '헬스 커넥트 동기화 중'),
              if (health.steps case final steps?)
                _StepsReading(steps: steps)
              else
                Text(
                  window.isFuture
                      ? '선택한 날짜가 아직 시작되지 않았어요.'
                      : snapshot.hasError || health.stepsReadFailed
                          ? '걸음 수를 불러오지 못했어요.'
                          : snapshot.isLoading
                              ? '걸음 수를 불러오는 중이에요.'
                              : '걸음 연결 필요',
                ),
              if (!window.isFuture && !snapshot.isLoading && !_working) ...[
                if (health.status == DiaryHealthStatus.unsupported)
                  const Text('걸음 동기화는 Android 헬스 커넥트에서 지원해요.')
                else if (health.status != DiaryHealthStatus.ready)
                  Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('헬스 커넥트를 설치하거나 업데이트해 주세요.'),
                      TextButton(
                          onPressed: () => _sync(install: true),
                          child: const Text('설치·업데이트')),
                    ],
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (!snapshot.hasError &&
                          (!health.stepsPermission || !health.energyPermission))
                        OutlinedButton(
                          onPressed: () => _sync(authorize: true),
                          child: Text(health.stepsPermission
                              ? '열량 읽기 권한'
                              : '헬스 커넥트 연결'),
                        ),
                      if (snapshot.hasError || health.stepsPermission)
                        TextButton.icon(
                          onPressed: _sync,
                          icon: const Icon(Icons.sync),
                          label: const Text('다시 동기화'),
                        ),
                      if (olderHistory)
                        TextButton(
                          onPressed: _authorizeHistory,
                          child: const Text('이전 기록 읽기 권한'),
                        ),
                    ],
                  ),
                if (!snapshot.hasError &&
                    health.status == DiaryHealthStatus.ready &&
                    health.steps == null &&
                    !health.stepsReadFailed)
                  Text(health.stepsPermission
                      ? '선택한 날짜에 걸음 기록이 없어요. 헬스 커넥트에서 걸음 제공 앱을 확인해 주세요.'
                      : '권한은 기기 설정의 헬스 커넥트 → 앱 권한에서도 변경할 수 있어요.'),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        _EnergyCard(
          comparison: comparison,
          entriesLoading: entries.isLoading,
          entriesFailed: entries.hasError,
          onEstimateBmr: comparison.source == DailyEnergySource.unavailable &&
                  window.hasElapsed
              ? editBody
              : null,
        ),
        const SizedBox(height: 12),
        _BodyCard(
          measurement: body.valueOrNull,
          loading: body.isLoading,
          failed: body.hasError,
          onEdit: editBody,
        ),
      ],
    );
  }
}

class _StepsReading extends StatelessWidget {
  const _StepsReading({required this.steps});

  final int steps;

  @override
  Widget build(BuildContext context) {
    final scale = math.max(15000, ((steps + 4999) ~/ 5000) * 5000);
    final difference = steps - _stepsGoal;
    final colors = Theme.of(context).colorScheme;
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
        LayoutBuilder(
          builder: (context, constraints) => Stack(
            alignment: Alignment.centerLeft,
            children: [
              LinearProgressIndicator(
                value: steps / scale,
                minHeight: 10,
                semanticsLabel: '하루 걸음',
                semanticsValue: '${_number.format(steps)}보, 목표 10,000보',
              ),
              Positioned(
                left: constraints.maxWidth * _stepsGoal / scale,
                child: Container(width: 2, height: 10, color: colors.onSurface),
              ),
            ],
          ),
        ),
        Row(
          children: [
            const Text('0'),
            const SizedBox(width: 12),
            Expanded(
              child: Text(_number.format(scale), textAlign: TextAlign.end),
            ),
          ],
        ),
        const Text('목표선 10,000보'),
      ],
    );
  }
}

class _EnergyCard extends StatelessWidget {
  const _EnergyCard({
    required this.comparison,
    required this.entriesLoading,
    required this.entriesFailed,
    this.onEstimateBmr,
  });

  final DailyEnergyComparison comparison;
  final bool entriesLoading;
  final bool entriesFailed;
  final VoidCallback? onEstimateBmr;

  String _value(num? kcal) =>
      kcal == null ? '자료 부족' : '${_number.format(kcal.round())} kcal';

  @override
  Widget build(BuildContext context) {
    final energy = comparison;
    final colors = Theme.of(context).colorScheme;
    final intake = energy.recordedIntakeKcal;
    final expenditure = energy.expenditureKcal;
    final difference = energy.differenceKcal;
    final window = energy.window;
    final source = energy.source;
    final otherWorkoutKcal =
        (energy.workoutKcal ?? 0) - (energy.localWorkoutKcal ?? 0);
    final sourceLabel = switch (source) {
      DailyEnergySource.deviceTotal => '기기 추정 총소모',
      DailyEnergySource.deviceActive => energy.addLocalWorkoutToDeviceActive
          ? '기초 + 기기 활동 + 앱 운동'
          : '기초 + 기기 활동 열량',
      DailyEnergySource.recordedActivity => energy.localWorkoutKcal != null &&
              energy.workoutKcal == energy.localWorkoutKcal &&
              energy.walkingKcal == null
          ? '기초 + 앱 운동 추정'
          : '기초 + 기록 활동',
      DailyEnergySource.restingOnly => '기초 소모 추정',
      DailyEnergySource.unavailable => '추정 소모',
    };
    final status = window.isFuture
        ? '선택한 날짜가 아직 시작되지 않았어요.'
        : entriesLoading
            ? '식사 기록을 불러오는 중이에요.'
            : entriesFailed
                ? '식사 기록을 불러오지 못했어요.'
                : intake == null
                    ? '식사를 기록하면 비교할 수 있어요.'
                    : difference == null
                        ? '소모를 비교할 자료가 부족해요.'
                        : difference == 0
                            ? '기록한 섭취와 추정 소모가 같아요.'
                            : '기록한 섭취가 추정 소모보다 ${_value(difference.abs())} ${difference < 0 ? '적어요.' : '많아요.'}';
    return AppCard(
      title: '섭취와 소모',
      footer: ExpansionTile(
        key: const PageStorageKey('nutrition-expenditure-breakdown'),
        tilePadding: EdgeInsets.zero,
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        title: const Text('소모량 계산 내역'),
        children: [
          if (source == DailyEnergySource.deviceTotal)
            Text('기초·활동을 포함한 기기 추정 · ${_value(expenditure)}')
          else ...[
            Text('기초 소모 추정 · ${_value(energy.restingKcal)}'),
            if (source == DailyEnergySource.deviceActive)
              Text('기기 활동 열량 · ${_value(energy.health.deviceActiveKcal)}')
            else ...[
              if (energy.localWorkoutKcal == null)
                Text('기록한 운동 · ${_value(energy.workoutKcal)}')
              else if (otherWorkoutKcal > 0)
                Text('추가 기기 운동 · ${_value(otherWorkoutKcal)}'),
              Text('운동 시간 외 걷기 · ${_value(energy.walkingKcal)}'),
            ],
          ],
          if (energy.localWorkoutKcal case final appWorkout?)
            Text(source == DailyEnergySource.deviceTotal ||
                    (source == DailyEnergySource.deviceActive &&
                        !energy.addLocalWorkoutToDeviceActive)
                ? '앱 운동 참고 · ${_value(appWorkout)}'
                : '앱 운동 추정 · ${_value(appWorkout)}'),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!window.isFuture)
            Text(window.isToday
                ? '오늘 자정~${DateFormat('HH:mm').format(window.end)} 소모 · 오늘 기록한 식사'
                : '선택한 날짜의 하루 기록'),
          const SizedBox(height: 10),
          _EnergyBar(
            label: '기록한 섭취',
            display: intake == null
                ? (entriesLoading || entriesFailed ? '—' : '식사 기록 전')
                : _value(intake),
            value: intake,
            scale: energy.comparisonScale,
            color: colors.tertiary,
          ),
          const SizedBox(height: 12),
          _EnergyBar(
            label: sourceLabel,
            display: _value(expenditure),
            value: expenditure,
            scale: energy.comparisonScale,
            color: colors.primary,
          ),
          if (intake != null || expenditure != null) ...[
            Row(
              children: [
                const Text('0'),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(_value(energy.comparisonScale),
                      textAlign: TextAlign.end),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          Text(status),
          if (onEstimateBmr != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: onEstimateBmr,
                child: const Text('기초대사량 계산'),
              ),
            ),
          if (energy.isPartial && window.hasElapsed) const Text('일부 활동 미반영'),
        ],
      ),
    );
  }
}

class _EnergyBar extends StatelessWidget {
  const _EnergyBar({
    required this.label,
    required this.display,
    required this.value,
    required this.scale,
    required this.color,
  });

  final String label;
  final String display;
  final int? value;
  final int scale;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(label),
              Text(display, style: Theme.of(context).textTheme.titleMedium),
            ],
          ),
          if (value != null) ...[
            const SizedBox(height: 4),
            LinearProgressIndicator(
              value: value! / scale,
              minHeight: 8,
              color: color,
              semanticsLabel: label,
              semanticsValue: display,
            ),
          ],
        ],
      );
}

class _BodyCard extends StatelessWidget {
  const _BodyCard({
    required this.measurement,
    required this.loading,
    required this.failed,
    required this.onEdit,
  });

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
          if (dailyBmr != null)
            Text('${_number.format(dailyBmr.round())} kcal/일',
                style: Theme.of(context).textTheme.titleLarge)
          else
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
