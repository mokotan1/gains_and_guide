import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/barcode_products.dart';
import '../domain/food_entry.dart';
import '../domain/food_nutrients.dart';
import 'nutrient_breakdown_widgets.dart';

class BarcodePanel extends StatefulWidget {
  const BarcodePanel(
      {super.key,
      this.macro,
      this.onMacro,
      required this.code,
      required this.product,
      required this.busy,
      required this.offline,
      required this.camera,
      required this.lookup,
      required this.retry,
      required this.reset,
      required this.use,
      required this.edit,
      required this.shoot});
  final String? code;
  final bool? macro;
  final ValueChanged<bool>? onMacro;
  final FoodReference? product;
  final bool busy, offline, camera;
  final ValueChanged<String> lookup;
  final VoidCallback retry, reset, use, edit, shoot;
  @override
  State<BarcodePanel> createState() => _BarcodePanelState();
}

class _BarcodePanelState extends State<BarcodePanel> {
  final _input = TextEditingController();
  bool _invalid = false;
  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.busy || widget.code != null) return;
    final code = _input.text;
    if (!validBarcode(code)) {
      setState(() => _invalid = true);
      return;
    }
    FocusScope.of(context).unfocus();
    widget.lookup(code);
  }

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme;
    final food = widget.product;
    if (widget.code == null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.camera && widget.macro != null)
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: widget.macro!,
            onChanged: widget.onMacro,
            title: const Text('접사'),
            secondary: const Icon(Icons.local_florist_outlined),
          ),
        Text(widget.camera ? '바코드 번호로 찾기' : '카메라 없이 번호로 찾기',
            style: style.titleMedium),
        const SizedBox(height: 12),
        TextField(
            controller: _input,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(14)
            ],
            onChanged: (_) {
              if (_invalid) setState(() => _invalid = false);
            },
            onSubmitted: (_) => _submit(),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
                border: const OutlineInputBorder(),
                hintText: '바코드 아래 숫자 입력',
                errorText: _invalid ? '번호를 다시 확인해 주세요.' : null,
                suffixIcon: IconButton(
                    onPressed: _submit,
                    tooltip: '제품 조회',
                    icon: const Icon(Icons.search)))),
        const SizedBox(height: 12),
        Text(
            '저장한 제품을 먼저 찾고, 없으면 바코드 번호만 Supabase를 통해 Open Food Facts와 USDA에 조회해요.',
            style: style.bodySmall),
      ]);
    }
    if (widget.busy) {
      return const Column(children: [
        LinearProgressIndicator(),
        SizedBox(height: 12),
        Text('제품 정보 확인 중…')
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(widget.code!, style: style.bodyMedium),
      const SizedBox(height: 8),
      if (food != null) ...[
        Text(food.name, style: style.headlineSmall),
        const SizedBox(height: 12),
        Text(
            '${formatNutrientNumber(food.basisQuantity)} ${food.unit} 기준 · ${food.basisCalories.round()} kcal',
            style: style.titleMedium),
        const Divider(height: 28),
        Wrap(spacing: 16, runSpacing: 8, children: [
          for (final id in [
            NutrientId.carbs,
            NutrientId.protein,
            NutrientId.fat,
            NutrientId.sugar,
            NutrientId.sodium
          ])
            if (food.nutrients.perBasis[id] case final value?)
              Text('${id.label} ${formatNutrientNumber(value)}${id.unit}'),
        ]),
        const SizedBox(height: 14),
        Text(food.source, style: style.bodySmall),
        if (food.source == BarcodeProducts.off)
          SelectableText(
              'https://world.openfoodfacts.org/product/${widget.code}',
              style: style.bodySmall),
        const SizedBox(height: 12),
        if (widget.offline) const Text('새 정보를 받지 못해 저장한 제품을 표시해요.'),
        FilledButton(onPressed: widget.use, child: const Text('먹은 양 입력')),
        const SizedBox(height: 10),
      ] else ...[
        Text(widget.offline ? '제품 조회가 지연돼요' : '미등록 제품이에요',
            style: style.titleLarge),
        const SizedBox(height: 8),
        const Text('영양표를 한 번 등록하면 이 바코드로 다시 불러올 수 있어요.'),
        const SizedBox(height: 18),
      ],
      if (widget.camera)
        OutlinedButton.icon(
            onPressed: widget.shoot,
            icon: const Icon(Icons.document_scanner_outlined),
            label: const Text('영양표 촬영해서 연결')),
      TextButton(
          onPressed: widget.edit,
          child: Text(food == null ? '성분 직접 입력' : '성분 확인·수정')),
      if (widget.offline || food != null)
        TextButton(onPressed: widget.retry, child: const Text('온라인으로 다시 조회')),
      TextButton.icon(
          onPressed: widget.reset,
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('다른 바코드 찾기')),
    ]);
  }
}
