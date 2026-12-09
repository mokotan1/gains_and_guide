import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/presentation/app_card.dart';
import '../application/energy_budget_providers.dart';
import '../application/nutrition_providers.dart';
import '../domain/energy_budget.dart';

final _calorieNumber = NumberFormat.decimalPattern('ko_KR');

/// Compact view of the same calorie budget shown in the food diary.
class CalorieSummaryCard extends ConsumerWidget {
  final String date;
  const CalorieSummaryCard({super.key, required this.date});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(foodEntriesProvider(date));
    final budget = ref.watch(energyBudgetProvider(date));
    return AppCard(
      title: '하루 칼로리',
      footer: const ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.only(top: 8),
        title: Text('계산 기준'),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text('먹은 칼로리는 식사 기록을 합산해요. 남은 칼로리는 섭취 한도에서 먹은 칼로리를 뺀 값이에요.'),
          ),
        ],
      ),
      child: entries.when(
        loading: () =>
            const LinearProgressIndicator(semanticsLabel: '섭취 열량 불러오는 중'),
        error: (_, __) => _RetryLine(
          message: '식사 기록을 불러오지 못했어요.',
          onRetry: () => ref.invalidate(foodEntriesProvider(date)),
        ),
        data: (rows) {
          final loggedIntake =
              rows.fold<int>(0, (sum, row) => sum + row.calories);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (rows.isEmpty) ...[
                const AppStatusChip('식단 미기록'),
                const SizedBox(height: 12),
              ],
              budget.when(
                loading: () => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _CalorieValue(label: '먹은 칼로리', value: loggedIntake),
                      const Text('섭취 한도를 불러오는 중이에요.'),
                    ]),
                error: (_, __) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _CalorieValue(label: '먹은 칼로리', value: loggedIntake),
                      _RetryLine(
                        message: '섭취 한도를 불러오지 못했어요.',
                        onRetry: () => refreshEnergyBudget(ref, date),
                      )
                    ]),
                data: (value) => _CalorieSummary(budget: value),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _CalorieSummary extends StatelessWidget {
  const _CalorieSummary({required this.budget});

  final EnergyBudget budget;

  @override
  Widget build(BuildContext context) {
    final intake = budget.intakeKcal;
    final limit = budget.intakeTargetKcal;
    final remaining = budget.remainingKcal;
    final burn = budget.totalBurnFullDayKcal;
    final burnLabel = budget.isToday || budget.deviceTotalSoFarKcal == null
        ? '총 소모(하루 예상)'
        : '총 소모';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (limit == null)
          const AppStatusChip('목표 없음', tone: AppStatusTone.warning)
        else if (remaining != null)
          _CalorieValue(
            label: remaining >= 0 ? '남은 섭취 칼로리' : '한도 초과 칼로리',
            value: remaining.abs(),
            prominent: true,
          ),
        const SizedBox(height: 16),
        if (limit == null)
          _CalorieValue(label: '먹은 칼로리', value: intake)
        else ...[
          LayoutBuilder(builder: (context, constraints) {
            final width = constraints.maxWidth < 280 ||
                    MediaQuery.textScalerOf(context).scale(1) > 1.3
                ? constraints.maxWidth
                : (constraints.maxWidth - 12) / 2;
            return Wrap(spacing: 12, runSpacing: 12, children: [
              SizedBox(
                width: width,
                child: _CalorieValue(label: '먹은 칼로리', value: intake),
              ),
              SizedBox(
                width: width,
                child: _CalorieValue(label: '섭취 한도', value: limit),
              ),
            ]);
          }),
          if (limit > 0) ...[
            const SizedBox(height: 16),
            LinearProgressIndicator(
              value: (intake / limit).clamp(0.0, 1.0),
              semanticsLabel: '한도 대비 섭취 열량',
              semanticsValue: '$intake / $limit kcal',
            ),
          ],
        ],
        if (burn != null) ...[
          const SizedBox(height: 12),
          Text('$burnLabel ${_calorieNumber.format(burn.round())} kcal'),
        ],
      ],
    );
  }
}

class _CalorieValue extends StatelessWidget {
  const _CalorieValue(
      {required this.label, required this.value, this.prominent = false});

  final String label;
  final int value;
  final bool prominent;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label),
          Text('${_calorieNumber.format(value)} kcal',
              style: prominent
                  ? Theme.of(context).textTheme.headlineMedium
                  : Theme.of(context).textTheme.titleLarge),
        ],
      );
}

class _RetryLine extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;
  const _RetryLine({required this.message, required this.onRetry});
  @override
  Widget build(BuildContext context) => Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(message),
          TextButton(onPressed: onRetry, child: const Text('다시 시도'))
        ],
      );
}
