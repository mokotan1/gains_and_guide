import 'package:flutter/material.dart';

import '../data/barcode_products.dart';
import '../domain/food_entry.dart';
import '../domain/food_nutrients.dart';
import 'nutrient_breakdown_widgets.dart';

class BarcodePanel extends StatefulWidget {
  const BarcodePanel(
      {super.key,
      this.macro,
      this.onMacro,
      this.issue,
      this.hint,
      this.choices = const [],
      this.selectChoice,
      this.showCandidates,
      this.restoreSaved,
      this.onlineMissing = false,
      this.reviewReference,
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
  final ProductIssue? issue;
  final IncompleteProduct? hint;
  final List<IncompleteProduct> choices;
  final ValueChanged<IncompleteProduct?>? selectChoice;
  final VoidCallback? showCandidates;
  final VoidCallback? restoreSaved;
  final bool onlineMissing;
  final VoidCallback? reviewReference;
  final bool busy, offline, camera;
  final ValueChanged<String> lookup;
  final VoidCallback retry, reset, use, edit, shoot;
  @override
  State<BarcodePanel> createState() => _BarcodePanelState();
}

class _BarcodePanelState extends State<BarcodePanel> {
  final _input = TextEditingController();
  bool _invalid = false;
  bool _confirmed = false;
  @override
  void didUpdateWidget(BarcodePanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.code != null && widget.code == null) {
      _input.clear();
      _invalid = false;
    }
    if (oldWidget.hint != widget.hint ||
        oldWidget.code != widget.code ||
        widget.busy ||
        widget.product != null) {
      _confirmed = false;
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.busy || widget.code != null) return;
    // Do not turn an overlong or mixed paste into a different valid barcode.
    final code = _input.text.replaceAll(RegExp(r'[\s-]'), '');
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
    final hint = widget.issue == ProductIssue.incomplete &&
            !widget.offline &&
            widget.hint?.code == widget.code
        ? widget.hint
        : null;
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
            '기기에 저장된 제품이 없으면 서버에서 조회해요. 미등록 번호는 앱·웹과 입력 방식별로 집계해요. 사진은 보내지 않아요.',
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
      if (widget.restoreSaved != null)
        TextButton(
            onPressed: widget.restoreSaved, child: const Text('저장한 제품으로 돌아가기')),
      if (food != null) ...[
        Text(food.name, style: style.headlineSmall),
        if (food.manufacturer?.isNotEmpty == true)
          Text(food.manufacturer!, style: style.bodyMedium),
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
        if (food.source == BarcodeProducts.mfds)
          Text('과거 바코드 자료와 연결했어요. 포장의 제품명과 영양표를 확인해 주세요.',
              style: style.bodySmall),
        if (food.source == BarcodeProducts.off)
          SelectableText(
              'https://world.openfoodfacts.org/product/${widget.code}',
              style: style.bodySmall),
        const SizedBox(height: 12),
        if (hint != null || widget.choices.isNotEmpty) ...[
          const Text('저장한 제품이에요. 온라인에서 찾은 후보와 비교할 수 있어요.'),
          OutlinedButton(
              onPressed: widget.showCandidates, child: const Text('조회한 후보 보기')),
        ] else if (widget.onlineMissing)
          const Text('온라인에 등록된 제품이 없어 기기에 저장한 제품을 표시해요.')
        else if (widget.offline || widget.issue != null)
          const Text('새 정보를 확인할 수 없어 저장한 제품을 표시해요.'),
        if (widget.onlineMissing || widget.offline || widget.issue != null)
          const SizedBox(height: 12),
        FilledButton(onPressed: widget.use, child: const Text('먹은 양 입력')),
        const SizedBox(height: 10),
      ] else if (widget.choices.isNotEmpty && hint == null) ...[
        Text('포장과 일치하는 제품을 선택해 주세요', style: style.titleLarge),
        const SizedBox(height: 8),
        const Text('제조사와 영양표를 함께 확인하세요. 맞는 제품이 없으면 직접 입력할 수 있어요.'),
        for (final candidate in widget.choices) ...[
          const SizedBox(height: 12),
          OutlinedButton(
              onPressed: () => widget.selectChoice?.call(candidate),
              style: OutlinedButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.all(16)),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(candidate.name, style: style.titleMedium),
                    Text(candidate.manufacturer, style: style.bodySmall),
                    if (candidate.reference case final r?)
                      Text(
                          '${formatNutrientNumber(r.basis)} ${r.unit}당 ${formatNutrientNumber(r.kcal)} kcal'),
                  ])),
        ],
        const SizedBox(height: 12),
      ] else if (hint != null) ...[
        Text('식약처 C005 · 제품 후보',
            style: style.labelLarge
                ?.copyWith(color: Theme.of(context).colorScheme.primary)),
        const SizedBox(height: 4),
        Text(hint.name, style: style.titleLarge),
        if (hint.nameMismatch)
          const Text('제품명 표기가 달라요. 제조사와 품목보고번호가 일치하는 참고값을 포장과 비교해 주세요.'),
        if (widget.choices.isNotEmpty)
          TextButton(
              onPressed: () => widget.selectChoice?.call(null),
              child: const Text('다른 후보 보기')),
        const SizedBox(height: 6),
        Text([
          hint.manufacturer.isEmpty ? '제조사 미상' : hint.manufacturer,
          if (hint.category.isNotEmpty) hint.category
        ].join(' · ')),
        if (hint.retired) ...[
          const SizedBox(height: 8),
          Text('생산 종료 또는 폐업 기록이 있어요.',
              style: style.bodyMedium
                  ?.copyWith(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 16),
        if (hint.reference case final reference?) ...[
          DecoratedBox(
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: Theme.of(context).colorScheme.surfaceContainerHigh),
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(spacing: 8, runSpacing: 4, children: [
                        Text('${reference.year}년 참고값', style: style.labelLarge),
                        Text(reference.byReport ? '보고번호 일치' : '이름 기준 추정',
                            style: style.labelLarge?.copyWith(
                                color: Theme.of(context).colorScheme.primary)),
                      ]),
                      const SizedBox(height: 8),
                      Text(
                          '${formatNutrientNumber(reference.basis)} ${reference.unit} 기준 · ${formatNutrientNumber(reference.kcal)} kcal',
                          style: style.titleMedium),
                      const SizedBox(height: 6),
                      Wrap(spacing: 12, runSpacing: 4, children: [
                        for (final e in reference.macros.entries)
                          Text(
                              '${e.key.label} ${formatNutrientNumber(e.value)}g'),
                      ]),
                      const SizedBox(height: 10),
                      const Text('현재 포장과 다를 수 있어요.'),
                    ])),
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _confirmed,
            onChanged: (value) => setState(() => _confirmed = value == true),
            title: Text('포장과 제품명·제조사가 같아요', style: style.bodyMedium),
          ),
          FilledButton(
            onPressed: _confirmed ? widget.reviewReference : null,
            child: const Text('영양표 확인·수정'),
          ),
          const SizedBox(height: 10),
        ] else ...[
          const Text('확인된 영양정보가 없어요. 제품명을 확인하고 포장에 적힌 성분을 입력해 주세요.'),
          const SizedBox(height: 16),
        ],
      ] else ...[
        Text(
            switch (widget.issue) {
              ProductIssue.ambiguous => '바코드만으로 제품을 특정하기 어려워요',
              ProductIssue.nameMismatch => '바코드와 영양정보의 제품명이 달라요',
              ProductIssue.incomplete => '제품의 영양정보가 부족해요',
              null => widget.offline ? '제품 조회가 지연돼요' : '미등록 제품이에요',
            },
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
