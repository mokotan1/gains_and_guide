import 'package:flutter/material.dart';

class NextSetLoadDialog extends StatefulWidget {
  const NextSetLoadDialog({super.key, required this.plannedWeight});

  final double plannedWeight;

  @override
  State<NextSetLoadDialog> createState() => _NextSetLoadDialogState();
}

class _NextSetLoadDialogState extends State<NextSetLoadDialog> {
  final _form = GlobalKey<FormState>();
  final _weight = TextEditingController();

  @override
  void dispose() {
    _weight.dispose();
    super.dispose();
  }

  double? _parse(String? value) => double.tryParse((value ?? '').trim());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('첫 세트가 아주 가벼웠네요'),
      content: Form(
        key: _form,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('두 번째 세트의 예정 무게는 ${widget.plannedWeight}kg이에요. '
                '올리고 싶다면 기구에서 가능한 무게를 골라주세요.'),
            const SizedBox(height: 12),
            TextFormField(
              controller: _weight,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: '두 번째 세트 무게 (kg)'),
              validator: (value) {
                final weight = _parse(value);
                return weight == null ||
                        !weight.isFinite ||
                        weight <= widget.plannedWeight
                    ? '예정 무게보다 큰 값을 입력해 주세요.'
                    : null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('그대로 하기'),
        ),
        FilledButton(
          onPressed: () {
            if (_form.currentState!.validate()) {
              Navigator.pop(context, _parse(_weight.text));
            }
          },
          child: const Text('무게 선택'),
        ),
      ],
    );
  }
}
