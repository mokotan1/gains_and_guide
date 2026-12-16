import 'package:flutter/material.dart';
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('최근 ${DeloadConstants.cardioWindowDays}일 유산소',
            style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
            '${_number(data.minutes)}분 · ${data.rated == 0 ? "강도 미기록" : "부하 ${_number(data.load)}"}'),
        const SizedBox(height: 4),
        Text(
          data.rated == 0
              ? '체감 강도를 남기면 유산소 부하를 계산합니다.'
              : '${data.intervals}구간 중 ${data.rated}구간 강도 입력\n'
                  '구간별 시간(분) × 체감 강도의 합\n근력 점수에는 합산하지 않습니다.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}
