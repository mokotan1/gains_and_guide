import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/presentation/app_card.dart';
import '../application/nutrition_providers.dart';

final _calorieNumber = NumberFormat.decimalPattern('ko_KR');

/// Shared by the food diary and calendar for the same selected date.
class CalorieSummaryCard extends ConsumerWidget {
  final String date;
  const CalorieSummaryCard({super.key, required this.date});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(foodEntriesProvider(date));
    final target = ref.watch(dailyCalorieTargetProvider);
    return AppCard(
      title: '하루 칼로리',
      footer: const ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.only(top: 8),
        title: Text('계산 기준'),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
                '기록한 음식 기준으로 합산해요. 남은 열량은 하루 목표에서 먹은 열량을 뺀 값이에요. 목표는 프로필에서 관리해요.'),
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
          final consumed = rows.fold<int>(0, (sum, row) => sum + row.calories);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (rows.isEmpty) ...[
                const AppStatusChip('식단 미기록'),
                const SizedBox(height: 12),
              ],
              target.when(
                loading: () => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _CalorieValue(label: '먹은 칼로리', value: consumed),
                      const Text('목표를 불러오는 중이에요.'),
                    ]),
                error: (_, __) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _CalorieValue(label: '먹은 칼로리', value: consumed),
                      _RetryLine(
                        message: '목표를 불러오지 못했어요.',
                        onRetry: () =>
                            ref.invalidate(dailyCalorieTargetProvider),
                      )
                    ]),
                data: (value) {
                  if (value == null || value <= 0) {
                    return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const AppStatusChip('하루 목표 미설정',
                              tone: AppStatusTone.warning),
                          const SizedBox(height: 12),
                          _CalorieValue(label: '먹은 칼로리', value: consumed),
                          const SizedBox(height: 12),
                          const Text('하루 목표 열량은 프로필에서 입력해 주세요.'),
                        ]);
                  }
                  final difference = value - consumed;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _CalorieValue(
                        label: difference >= 0 ? '남은 섭취 칼로리' : '목표 초과 칼로리',
                        value: difference.abs(),
                        prominent: true,
                      ),
                      const SizedBox(height: 16),
                      LayoutBuilder(builder: (context, constraints) {
                        final width = constraints.maxWidth < 280 ||
                                MediaQuery.textScalerOf(context).scale(1) > 1.3
                            ? constraints.maxWidth
                            : (constraints.maxWidth - 12) / 2;
                        return Wrap(spacing: 12, runSpacing: 12, children: [
                          SizedBox(
                              width: width,
                              child: _CalorieValue(
                                  label: '먹은 칼로리', value: consumed)),
                          SizedBox(
                              width: width,
                              child:
                                  _CalorieValue(label: '하루 목표', value: value)),
                        ]);
                      }),
                      const SizedBox(height: 16),
                      LinearProgressIndicator(
                        value: (consumed / value).clamp(0.0, 1.0),
                        semanticsLabel: '목표 대비 섭취 열량',
                        semanticsValue: '$consumed / $value kcal',
                      ),
                    ],
                  );
                },
              ),
            ],
          );
        },
      ),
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
