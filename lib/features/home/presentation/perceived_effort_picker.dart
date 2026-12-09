import 'package:flutter/material.dart';

enum EffortPrompt {
  repetitions,
  hold,
  cardio;

  String get question => switch (this) {
        repetitions => '같은 자세로 몇 번 더 할 수 있었나요?',
        hold => '버티는 동안 얼마나 힘들었나요?',
        cardio => '이번 구간은 얼마나 숨이 찼나요?',
      };

  String get examples => switch (this) {
        repetitions => '1~2 아주 가벼움 · 7 약 3회 더 가능\n'
            '8 약 2회 · 9 약 1회 · 10 더 하기 어려움',
        hold => '1~2 아주 편안함 · 5~6 버틸 만함 · 9~10 더 버티기 어려움',
        cardio => '1~3 대화가 편했어요\n'
            '5~6 대화는 되지만 노래는 어려웠어요\n'
            '7~8 몇 마디마다 숨을 골랐어요',
      };
}

class PerceivedEffortPicker extends StatelessWidget {
  const PerceivedEffortPicker({
    super.key,
    required this.prompt,
    required this.onSelected,
    this.selected,
  });

  final EffortPrompt prompt;
  final ValueChanged<int> onSelected;
  final int? selected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(prompt.question, style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 6),
        Text(prompt.examples, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (var value = 1; value <= 10; value++)
              ChoiceChip(
                label: Text('$value'),
                tooltip: '체감 강도 $value',
                selected: selected == value,
                showCheckmark: false,
                onSelected: (_) => onSelected(value),
              ),
          ],
        ),
      ],
    );
  }
}
