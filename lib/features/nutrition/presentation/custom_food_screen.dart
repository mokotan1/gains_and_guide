import 'package:flutter/material.dart';

import '../domain/food_entry.dart';
import '../domain/food_nutrients.dart';
import 'nutrient_breakdown_widgets.dart';

class CustomFoodScreen extends StatefulWidget {
  const CustomFoodScreen({super.key, required this.initialMeal});

  final String initialMeal;

  @override
  State<CustomFoodScreen> createState() => _CustomFoodScreenState();
}

class _CustomFoodScreenState extends State<CustomFoodScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _calories = TextEditingController();
  final _nutrients = {
    for (final id in [...macroLabels.keys, NutrientId.sodium])
      id: TextEditingController(),
  };
  late String _meal = widget.initialMeal;

  @override
  void dispose() {
    for (final controller in [_name, _calories, ..._nutrients.values]) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _validateNumber(String? value, {required bool optional}) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return optional ? null : '입력해 주세요.';
    final number = double.tryParse(text);
    if (number == null || !number.isFinite || number <= 0) {
      return '0보다 큰 숫자를 입력해 주세요.';
    }
    if (!optional && number > 2147483647) {
      return '더 작은 열량을 입력해 주세요.';
    }
    return null;
  }

  void _continue() {
    if (!_formKey.currentState!.validate()) return;
    double? amount(NutrientId id) =>
        double.tryParse(_nutrients[id]!.text.trim());
    final food = FoodReference.custom(
      name: _name.text,
      calories: double.parse(_calories.text.trim()),
      protein: amount(NutrientId.protein),
      carbs: amount(NutrientId.carbs),
      fat: amount(NutrientId.fat),
      sodium: amount(NutrientId.sodium),
    );
    Navigator.pop(context, (food: food, meal: _meal));
  }

  Widget _numberField(
    TextEditingController controller,
    String label,
    String fieldId, {
    bool optional = false,
  }) =>
      TextFormField(
        key: ValueKey(fieldId),
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          labelText: label,
          border: const OutlineInputBorder(),
          errorMaxLines: 2,
        ),
        validator: (value) => _validateNumber(value, optional: optional),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('직접 입력')),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('내가 입력한 추정값'),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const ValueKey('custom-food-name'),
                    controller: _name,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: '식품 이름',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? '식품 이름을 입력해 주세요.'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  _numberField(
                      _calories, '1회 기준 열량 (kcal)', 'custom-food-kcal'),
                  const SizedBox(height: 16),
                  Text('1회 기준 영양성분 (선택)',
                      style: Theme.of(context).textTheme.titleSmall),
                  for (final field in _nutrients.entries) ...[
                    const SizedBox(height: 12),
                    _numberField(
                      field.value,
                      '${macroLabels[field.key] ?? field.key.label} (${field.key.unit})',
                      'custom-food-${field.key.code}',
                      optional: true,
                    ),
                  ],
                  const SizedBox(height: 16),
                  DropdownButtonFormField<String>(
                    key: const ValueKey('custom-food-meal'),
                    initialValue: _meal,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: '식사',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final meal in nutritionMeals.entries)
                        DropdownMenuItem(
                          value: meal.key,
                          child: Text(meal.value),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) _meal = value;
                    },
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: _continue,
                    child: const Text('먹은 양 입력'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}
