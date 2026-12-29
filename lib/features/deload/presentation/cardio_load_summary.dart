import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/constants/deload_constants.dart';
import '../../../core/domain/models/deload_recommendation.dart';

class CardioLoadSummary extends StatelessWidget {
  const CardioLoadSummary(this.data, {super.key});

  final CardioLoad data;

  String _number(double n) =>
      n.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final peak = data.days.fold(1.0, (value, d) => math.max(value, d.load));
    final missing = data.days.fold(0.0, (sum, d) => sum + d.unratedMinutes);
    final small = theme.textTheme.labelSmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Text('최근 ${DeloadConstants.cardioWindowDays}일 유산소',
                  style: theme.textTheme.titleSmall),
              Text('${_number(data.minutes)}분',
                  style: theme.textTheme.titleSmall),
            ]),
        const SizedBox(height: 4),
        Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(data.rated == 0 ? '강도 미기록' : '부하 ${_number(data.load)}',
                  style: theme.textTheme.titleLarge
                      ?.copyWith(color: colors.secondary)),
              Text('강도 입력 ${data.rated}/${data.intervals}구간',
                  style: theme.textTheme.labelMedium),
            ]),
        if (data.days.isNotEmpty) ...[
          const SizedBox(height: 14),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (final (i, day) in data.days.indexed)
              Expanded(
                  child: Tooltip(
                      triggerMode: TooltipTriggerMode.tap,
                      message:
                          '${day.date.month}월 ${day.date.day}일 · ${_number(day.minutes)}분'
                          '${day.load > 0 ? " · 부하 ${_number(day.load)}" : ""}'
                          '${day.unratedMinutes > 0 ? "\n강도 미입력 ${_number(day.unratedMinutes)}분" : ""}',
                      child: Column(children: [
                        SizedBox(
                            height: 18,
                            child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                    day.load > 0
                                        ? _number(day.load)
                                        : day.minutes > 0
                                            ? '?'
                                            : '',
                                    style: small?.copyWith(
                                        color: colors.onSurface,
                                        fontWeight: FontWeight.w600)))),
                        const SizedBox(height: 4),
                        SizedBox(
                            height: 56,
                            child: Align(
                                alignment: Alignment.bottomCenter,
                                child: FractionallySizedBox(
                                    widthFactor: .55,
                                    child: Container(
                                        height: day.load > 0
                                            ? math.max(5, day.load / peak * 56)
                                            : 3,
                                        decoration: BoxDecoration(
                                            color: day.load > 0
                                                ? colors.secondary
                                                : colors.outlineVariant,
                                            borderRadius:
                                                BorderRadius.circular(5)))))),
                        const SizedBox(height: 6),
                        FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                                i == data.days.length - 1
                                    ? '오늘'
                                    : [
                                        '월',
                                        '화',
                                        '수',
                                        '목',
                                        '금',
                                        '토',
                                        '일'
                                      ][day.date.weekday - 1],
                                style: small?.copyWith(
                                    fontWeight: i == data.days.length - 1
                                        ? FontWeight.bold
                                        : FontWeight.normal))),
                        SizedBox(
                            height: 9,
                            child: day.unratedMinutes > 0
                                ? Center(
                                    child: Icon(Icons.circle,
                                        size: 6, color: colors.copper))
                                : null),
                      ]))),
          ]),
        ],
        const SizedBox(height: 6),
        if (missing > 0)
          Row(children: [
            Icon(Icons.circle, size: 7, color: colors.copper),
            const SizedBox(width: 6),
            Expanded(
                child:
                    Text('강도 미입력 ${_number(missing)}분은 부하에서 제외', style: small)),
          ]),
        if (data.rated == 0)
          Text('비교 조건에서 체감 강도를 입력해 주세요.', style: small)
        else
          Text('부하 = 시간(분) × 체감 강도 · 근력 점수와 별도', style: small),
      ],
    );
  }
}
