import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../data/mfds_food_catalog.dart';
import '../domain/food_entry.dart';
import '../domain/food_nutrients.dart';
import '../domain/food_scan.dart';
import 'nutrient_breakdown_widgets.dart';

class FoodLabelReview extends ConsumerStatefulWidget {
  const FoodLabelReview(
      {super.key,
      required this.text,
      this.initialName = '',
      this.manufacturer,
      this.reading,
      this.barcodeReference = false});
  final bool barcodeReference;
  final String? manufacturer;
  final ScannedLabel? reading;
  final String text, initialName;
  @override
  ConsumerState<FoodLabelReview> createState() => _FoodLabelReviewState();
}

class _FoodLabelReviewState extends ConsumerState<FoodLabelReview> {
  final _form = GlobalKey<FormState>();
  final _id = 'label:${const Uuid().v4()}';
  late final ScannedLabel _scan;
  late final TextEditingController _name, _basis, _kcal;
  final _fields = <NutrientId, TextEditingController>{};
  late String _unit;
  FoodReference? _similar;
  bool _working = false;
  String? _message;
  int _revision = 0;

  String _number(double? v) =>
      v == null ? '' : v.toString().replaceFirst(RegExp(r'\.0$'), '');
  @override
  void initState() {
    super.initState();
    _scan = widget.reading ?? ScannedLabel.parse(widget.text);
    _name = TextEditingController(
        text: _scan.name.isEmpty ? widget.initialName : _scan.name);
    _unit = _scan.unit;
    _basis = TextEditingController(text: _number(_scan.quantity ?? 1));
    _kcal = TextEditingController(text: _number(_scan.kcal));
    for (final n in labelNutrients) {
      _fields[n] = TextEditingController(text: _number(_scan.values[n]));
    }
  }

  @override
  void dispose() {
    for (final controller in [_name, _basis, _kcal, ..._fields.values]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _changed() {
    _revision++;
    if (_similar != null || _message != null) {
      setState(() {
        _similar = null;
        _message = null;
      });
    }
  }

  FoodReference _food() {
    final q = double.parse(_basis.text.trim());
    final amounts = <NutrientId, double>{
      for (final item in _fields.entries)
        if (item.value.text.trim().isNotEmpty)
          item.key: double.parse(item.value.text.trim())
    };
    return FoodReference(
        id: _id,
        name: _name.text.trim(),
        manufacturer:
            _name.text.trim() == _scan.name.trim() ? widget.manufacturer : null,
        source: FoodReference.labelSource,
        unit: _unit,
        basisQuantity: q,
        basisCalories: double.parse(_kcal.text.trim()),
        serving: FoodServing(
            quantity: q,
            description: '${_number(q)} $_unit',
            source: FoodServing.labelSource),
        nutrients: FoodNutrients(amounts));
  }

  Future<void> _suggest() async {
    if (!_form.currentState!.validate()) return;
    final food = _food();
    if (_unit == '회' || food.nutrients.perBasis.isEmpty) {
      setState(
          () => _message = 'g 또는 ml 기준량과 탄수화물·단백질·지방·당류·나트륨 중 한 가지 이상이 필요해요.');
      return;
    }
    final rev = _revision;
    setState(() {
      _working = true;
      _message = null;
    });
    try {
      final results = await ref.read(mfdsFoodCatalogProvider).similarTo(food);
      if (!mounted || rev != _revision) return;
      if (results.isEmpty) {
        setState(() => _message = '빈칸을 채울 만한 유사 식품이 없어요. 입력한 값만 사용할 수 있어요.');
        return;
      }
      final chosen = await showModalBottomSheet<FoodReference>(
          context: context,
          showDragHandle: true,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (context) => SafeArea(
              child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('유사 식품 선택',
                            style: Theme.of(context).textTheme.titleLarge),
                        Text(
                            '${_basis.text} $_unit 기준으로 비교했어요. 비어 있는 항목만 추정치로 채워요.'),
                        for (final item in results)
                          ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text(
                                  '${item.name} · ${item.caloriesFor(food.basisQuantity)} kcal'),
                              subtitle: Text(_supplementText(food, item)),
                              trailing: const Icon(Icons.add),
                              onTap: () => Navigator.pop(context, item)),
                        TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: const Text('취소')),
                      ]))));
      if (mounted && chosen != null && rev == _revision) {
        setState(() => _similar = chosen);
      }
    } on Exception {
      if (mounted) {
        setState(() => _message = '식품 DB를 열지 못했어요. 읽은 값은 그대로 사용할 수 있어요.');
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  String _supplementText(FoodReference label, FoodReference other) =>
      supplementLabel(label, other)
          .nutrients
          .estimates
          .entries
          .map((e) =>
              '${e.key.label} ≈ ${formatNutrientNumber(e.value.value)}${e.key.unit}')
          .join(' · ');

  Widget _numberField(TextEditingController controller, String label,
      {bool requiredValue = false, bool positive = false}) {
    return TextFormField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
            labelText: label,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            labelStyle: const TextStyle(fontSize: 16),
            border: const OutlineInputBorder(),
            isDense: true),
        onChanged: (_) => _changed(),
        validator: (raw) {
          final text = raw?.trim() ?? '';
          if (text.isEmpty && !requiredValue) return null;
          final n = double.tryParse(text);
          return n == null ||
                  !n.isFinite ||
                  n > 1000000 ||
                  (positive ? n <= 0 : n < 0)
              ? '수치 확인'
              : null;
        });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
        appBar: AppBar(
            title: Text(widget.barcodeReference
                ? '영양표 확인·수정'
                : widget.text.isEmpty
                    ? '성분 직접 입력'
                    : '영양표 확인')),
        body: SafeArea(
            child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                child: Form(
                    key: _form,
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('제품과 기준량', style: theme.textTheme.titleLarge),
                          const SizedBox(height: 6),
                          Text(widget.barcodeReference
                              ? '참고값을 불러왔어요. 포장의 기준량과 영양성분에 맞춰 수정해 주세요. 저장하면 이 기기에서만 바코드에 연결돼요.'
                              : _scan.ambiguous
                                  ? '서로 다른 수치가 읽혔어요. 한 기준량에 해당하는 값만 확인해 주세요.'
                                  : '포장에 적힌 기준량과 수치를 확인해 주세요. 빈칸은 0으로 기록하지 않아요.'),
                          if (widget.text.isNotEmpty)
                            ExpansionTile(
                                tilePadding: EdgeInsets.zero,
                                title: const Text('인식한 문자 보기'),
                                children: [SelectableText(widget.text)]),
                          const SizedBox(height: 16),
                          TextFormField(
                              controller: _name,
                              decoration: const InputDecoration(
                                  labelText: '식품 이름',
                                  border: OutlineInputBorder()),
                              validator: (v) => (v ?? '').trim().isEmpty
                                  ? '식품 이름을 입력해 주세요.'
                                  : null),
                          const SizedBox(height: 14),
                          Row(children: [
                            Expanded(
                                child: _numberField(_basis, '기준량',
                                    requiredValue: true, positive: true)),
                            const SizedBox(width: 10),
                            SizedBox(
                                width: 116,
                                child: DropdownButtonFormField<String>(
                                    isExpanded: true,
                                    initialValue: _unit,
                                    decoration: const InputDecoration(
                                        labelText: '단위',
                                        border: OutlineInputBorder(),
                                        isDense: true),
                                    items: [
                                      for (final unit in ['g', 'ml', '회'])
                                        DropdownMenuItem(
                                            value: unit, child: Text(unit))
                                    ],
                                    onChanged: (s) {
                                      _changed();
                                      setState(() => _unit = s!);
                                    })),
                          ]),
                          const SizedBox(height: 14),
                          _numberField(_kcal, '열량 (kcal)', requiredValue: true),
                          const SizedBox(height: 20),
                          Text('영양성분', style: theme.textTheme.titleMedium),
                          const SizedBox(height: 12),
                          LayoutBuilder(builder: (context, c) {
                            final width = c.maxWidth < 300 ||
                                    MediaQuery.textScalerOf(context).scale(16) >
                                        20
                                ? c.maxWidth
                                : (c.maxWidth - 10) / 2;
                            return Wrap(spacing: 10, runSpacing: 14, children: [
                              for (final n in labelNutrients)
                                SizedBox(
                                    width: width,
                                    child: _numberField(
                                        _fields[n]!, '${n.label} (${n.unit})'))
                            ]);
                          }),
                          const SizedBox(height: 16),
                          if (_message != null) Text(_message!),
                          if (_similar case final other?) ...[
                            Text('유사 식품 · ${other.name}',
                                style: theme.textTheme.titleMedium),
                            Text(_supplementText(_food(), other)),
                            TextButton(
                                onPressed: () =>
                                    setState(() => _similar = null),
                                child: const Text('추정값 제거')),
                          ] else if (!widget.barcodeReference)
                            OutlinedButton(
                                onPressed: _working ? null : _suggest,
                                child: Text(
                                    _working ? '찾는 중…' : '유사 식품으로 빈칸 채우기')),
                          const SizedBox(height: 8),
                          FilledButton(
                              onPressed: _working
                                  ? null
                                  : () {
                                      if (!_form.currentState!.validate()) {
                                        return;
                                      }
                                      final food = _food();
                                      Navigator.pop(
                                          context,
                                          _similar == null
                                              ? food
                                              : supplementLabel(
                                                  food, _similar!));
                                    },
                              child: Text(widget.barcodeReference
                                  ? '영양표 확인 후 저장'
                                  : _similar == null
                                      ? '입력한 성분 그대로 사용'
                                      : '추정값 포함해 사용')),
                        ])))));
  }
}
