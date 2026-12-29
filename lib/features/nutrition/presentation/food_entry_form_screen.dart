import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../core/presentation/app_card.dart';
import '../../../core/providers/repository_providers.dart';
import '../application/nutrient_providers.dart';
import '../application/nutrition_providers.dart';
import '../data/barcode_products.dart';
import '../domain/food_entry.dart';
import '../domain/food_nutrients.dart';
import 'custom_food_screen.dart';
import 'food_search_picker.dart';
import 'nutrient_breakdown_widgets.dart';

class FoodEntryFormScreen extends ConsumerStatefulWidget {
  final String date, meal;
  final FoodEntry? initialEntry;
  const FoodEntryFormScreen(
      {super.key, required this.date, required this.meal, this.initialEntry});
  @override
  ConsumerState<FoodEntryFormScreen> createState() =>
      _FoodEntryFormScreenState();
}

class _FoodEntryFormScreenState extends ConsumerState<FoodEntryFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _unit = TextEditingController();
  final _basisQuantity = TextEditingController();
  final _basisCalories = TextEditingController();
  final _quantity = TextEditingController();
  final _nutrientFields = {
    for (final id in NutrientId.values) id: TextEditingController(),
  };
  final _servingCount = TextEditingController(text: '1');
  final _customServing = TextEditingController();
  FoodReference? _reference;
  FoodServing? _serving;
  bool _manual = true, _saving = false;
  bool _choosing = true, _savedAny = false;
  String? _saveError;
  late String _entryId;
  int _selection = 0;
  late String _meal;

  String get _manualFoodId {
    final original = widget.initialEntry?.food;
    return original?.source == '제품 영양표시 직접입력'
        ? original!.id
        : 'manual_$_entryId';
  }

  @override
  void initState() {
    super.initState();
    final entry = widget.initialEntry;
    _entryId = entry?.id ?? const Uuid().v4();
    _meal = entry?.meal ?? widget.meal;
    if (entry != null) {
      _choosing = false;
      _reference = entry.food;
      _manual = entry.food.source == '제품 영양표시 직접입력';
      _fill(entry.food);
      _serving = entry.food.serving;
      _quantity.text = _number(entry.quantity);
      if (_serving != null) {
        _servingCount.text = _number(entry.quantity / _serving!.quantity);
      }
    }
  }

  String _number(double value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toString();
  double? _parse(String value) {
    final parsed = double.tryParse(value.trim());
    return parsed != null && parsed.isFinite ? parsed : null;
  }

  void _fill(FoodReference food) {
    _name.text = food.name;
    _unit.text = food.unit;
    _basisQuantity.text = _number(food.basisQuantity);
    _basisCalories.text = _number(food.basisCalories);
    for (final field in _nutrientFields.entries) {
      final value = food.nutrients.perBasis[field.key];
      field.value.text = value == null ? '' : _number(value);
    }
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _unit,
      _basisQuantity,
      _basisCalories,
      _quantity,
      ..._nutrientFields.values,
      _servingCount,
      _customServing,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _select(FoodReference food, double count, {String? meal}) async {
    final selection = ++_selection;
    setState(() {
      if (meal != null) _meal = meal;
      _reference = food;
      _manual = false;
      _choosing = false;
      _fill(food);
      _serving = food.serving;
      _servingCount.text = _number(count);
      _customServing.clear();
      // Never carry an unrelated amount into a new selection, or present the
      // nutrient denominator (usually 100g) as a default serving.
      _quantity.text =
          food.serving == null ? '' : _number(food.serving!.quantity * count);
      _saveError = null;
    });
    // A person's explicitly saved portion is useful when the official record
    // has none. Do not overwrite amounts they entered while this lookup ran.
    if (food.serving != null) return;
    try {
      final uid = ref.read(userIdentityProvider).userId;
      final remembered = await ref
          .read(nutritionRepositoryProvider)
          .getLatestUserServing(uid, food.id, food.unit);
      if (!mounted ||
          uid != ref.read(userIdentityProvider).userId ||
          selection != _selection ||
          _manual ||
          _serving != null ||
          _quantity.text.isNotEmpty ||
          _customServing.text.isNotEmpty ||
          remembered == null) {
        return;
      }
      final calories =
          food.basisCalories * (remembered.quantity / food.basisQuantity);
      if (!calories.isFinite || calories > 2147483647) return;
      setState(() {
        _serving = remembered;
        _quantity.text = _number(remembered.quantity);
        _servingCount.text = '1';
      });
    } catch (_) {
      // Optional convenience lookup: direct amount entry remains available.
    }
  }

  FoodReference? _snapshot() {
    final basis = _parse(_basisQuantity.text),
        kcal = _parse(_basisCalories.text);
    if (basis == null ||
        basis <= 0 ||
        kcal == null ||
        kcal < 0 ||
        _name.text.trim().isEmpty ||
        _unit.text.trim().isEmpty) {
      return null;
    }
    final nutrients = <NutrientId, double>{};
    if (_manual) {
      for (final field in _nutrientFields.entries) {
        if (field.value.text.trim().isEmpty) continue;
        final value = _parse(field.value.text);
        if (value == null || value < 0 || value > 1e8) return null;
        nutrients[field.key] = value;
      }
    }
    return FoodReference(
      id: _manual ? _manualFoodId : _reference!.id,
      name: _name.text.trim(),
      unit: _unit.text.trim(),
      source: _manual ? '제품 영양표시 직접입력' : _reference!.source,
      basisQuantity: basis,
      basisCalories: kcal,
      manufacturer: _manual ? null : _reference!.manufacturer,
      sourceDate: _manual ? null : _reference!.sourceDate,
      serving: _manual ? null : _serving,
      nutrients: _manual ? FoodNutrients(nutrients) : _reference!.nutrients,
    );
  }

  void _setServingCount(String value) {
    setState(() {
      _servingCount.text = value;
      final count = _parse(value);
      final quantity = count == null ? null : count * _serving!.quantity;
      _quantity.text = quantity != null && quantity.isFinite && quantity > 0
          ? _number(quantity)
          : '';
    });
  }

  void _useCustomServing() {
    final quantity = _parse(_customServing.text);
    final calories = quantity == null
        ? null
        : _reference!.basisCalories * (quantity / _reference!.basisQuantity);
    if (quantity == null ||
        quantity <= 0 ||
        calories == null ||
        !calories.isFinite ||
        calories > 2147483647) {
      setState(() => _saveError = '내 1회량에 계산 가능한 양수를 입력해 주세요.');
      return;
    }
    setState(() {
      _serving = FoodServing(
          quantity: quantity,
          description: '${_number(quantity)} ${_unit.text.trim()}',
          source: 'user');
      _servingCount.text = '1';
      _quantity.text = _number(quantity);
      _saveError = null;
    });
  }

  Widget _servingEditor() {
    final serving = _serving;
    final food = _reference!;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (serving != null) ...[
        Text('${serving.label} · ${_number(serving.quantity)} ${food.unit}',
            style: Theme.of(context).textTheme.titleMedium),
        Text(
            '1회 기준 ${formatCalories(food.caloriesFor(serving.quantity))} kcal'),
        if (serving.source == FoodServing.catalogSource)
          Text(serving.description)
        else if (serving.source == FoodServing.labelSource)
          const Text('포장 전체와 기준량이 다를 수 있어요. 실제 먹은 양을 확인해 주세요.')
        else if (!serving.isUserDefined)
          const Text('식약처 참고량 · 실제 먹은 양으로 조절해 주세요.'),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('food-serving-count'),
          controller: _servingCount,
          enabled: !_saving,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
              labelText: '먹은 횟수',
              helperText: '1회량의 몇 배인지 입력해 주세요.',
              helperMaxLines: 3,
              border: OutlineInputBorder()),
          onChanged: _setServingCount,
        ),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final count in ['0.5', '1', '1.5', '2', '3'])
            ActionChip(
                label: Text('$count회'),
                onPressed: _saving ? null : () => _setServingCount(count)),
        ]),
      ] else ...[
        const Text('1회량 정보가 없는 식품이에요.'),
        const Text('먹은 양을 직접 입력해 주세요.'),
      ],
      ExpansionTile(
        key: const ValueKey('custom-serving-details'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(top: 12),
        title: const Text('내 1회량 설정'),
        children: [
          TextField(
            key: const ValueKey('food-custom-serving'),
            controller: _customServing,
            enabled: !_saving,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
                labelText: '내 1회량 (${food.unit})',
                helperText: '공식 참고량과 구분되는, 내가 먹는 양이에요.',
                helperMaxLines: 3,
                border: const OutlineInputBorder()),
          ),
          TextButton(
              onPressed: _saving ? null : _useCustomServing,
              child: const Text('내 1회량으로 적용')),
        ],
      ),
      const SizedBox(height: 12),
    ]);
  }

  int? get _calculated {
    final basis = _parse(_basisQuantity.text),
        kcal = _parse(_basisCalories.text),
        amount = _parse(_quantity.text);
    if (basis == null ||
        basis <= 0 ||
        kcal == null ||
        kcal < 0 ||
        amount == null ||
        amount <= 0) {
      return null;
    }
    final result = scaledCalories(kcal, amount, basis);
    return result.isFinite && result <= 2147483647 ? result.round() : null;
  }

  Future<void> _save({bool keepAdding = false}) async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) {
      if (_manual) {
        setState(() => _saveError = '기준량과 영양성분 등 입력한 값을 확인해 주세요.');
      }
      return;
    }
    final food = _snapshot(), amount = _parse(_quantity.text);
    if (food == null || amount == null || _calculated == null) {
      setState(() => _saveError = '기준량과 먹은 양을 확인해 주세요. 너무 큰 값은 저장할 수 없어요.');
      return;
    }
    setState(() {
      _saving = true;
      _saveError = null;
    });
    FocusScope.of(context).unfocus();
    try {
      final entry = FoodEntry(
        id: _entryId,
        date: widget.date,
        meal: _meal,
        food: food,
        quantity: amount,
      );
      final uid = ref.read(userIdentityProvider).userId;
      await ref.read(nutritionRepositoryProvider).saveEntry(uid, entry);
      if (!mounted) return;
      ref.read(nutritionRevisionProvider.notifier).state++;
      if (keepAdding) {
        setState(_startNextEntry);
      } else {
        Navigator.of(context).pop();
      }
    } catch (_) {
      if (mounted) {
        setState(() => _saveError = '저장하지 못했어요. 입력 내용을 유지했으니 다시 시도해 주세요.');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _startNextEntry() {
    _entryId = const Uuid().v4();
    _selection++;
    _reference = null;
    _serving = null;
    _manual = true;
    _choosing = true;
    _savedAny = true;
    _name.clear();
    _unit.clear();
    _basisQuantity.clear();
    _basisCalories.clear();
    _quantity.clear();
    for (final field in _nutrientFields.values) {
      field.clear();
    }
    _servingCount.text = '1';
    _customServing.clear();
  }

  Widget _nutrientInput(NutrientId id) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextFormField(
          key: ValueKey('food-nutrient-${id.code}'),
          controller: _nutrientFields[id],
          enabled: !_saving,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: '${id.label} (${id.unit})',
            border: const OutlineInputBorder(),
          ),
          onChanged: (_) => setState(() {}),
          validator: (text) {
            if (text == null || text.trim().isEmpty) return null;
            final value = _parse(text);
            return value != null && value >= 0 && value <= 1e8
                ? null
                : '0~100,000,000 사이의 숫자를 입력해 주세요.';
          },
        ),
      );

  Widget _nutrientsEditor() {
    const primary = [
      NutrientId.carbs,
      NutrientId.protein,
      NutrientId.fat,
      NutrientId.sodium,
    ];
    // Show the calculation even if a product name or label energy is still blank.
    double? read(NutrientId id) {
      final value = _parse(_nutrientFields[id]!.text);
      return value != null && value >= 0 && value <= 1e8 ? value : null;
    }

    final c = read(NutrientId.carbs);
    final p = read(NutrientId.protein);
    final f = read(NutrientId.fat);
    final energy = c == null || p == null || f == null
        ? null
        : double.parse(((c + p) * 4 + f * 9).toStringAsFixed(6));
    final label = _parse(_basisCalories.text);
    final gap = energy == null || label == null ? 0.0 : (energy - label).abs();
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      maintainState: true,
      title: const Text('기준량당 영양성분'),
      subtitle: energy != null && label != null && gap > 30 && gap > label * .35
          ? Text(
              '탄단지 환산 열량은 ${formatCalories(energy)} kcal입니다. 입력한 열량과 기준량을 확인하세요.')
          : const Text('선택 입력 · 모르는 값은 빈칸으로 두세요.'),
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text('기준량을 변경했다면 해당 기준량의 성분으로 수정해 주세요.'),
        ),
        for (final id in primary) _nutrientInput(id),
        if (energy != null && energy <= 1e7 && energy != label)
          OutlinedButton(
            onPressed: _saving
                ? null
                : () => setState(() => _basisCalories.text = _number(energy)),
            child: Text('탄단지 환산 열량 ${_number(energy)} kcal 적용'),
          ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          maintainState: true,
          title: const Text('추가 영양성분'),
          children: [
            for (final id in NutrientId.values)
              if (!primary.contains(id)) _nutrientInput(id),
          ],
        ),
      ],
    );
  }

  Widget _field(TextEditingController controller, String label,
          {required String fieldId,
          bool number = false,
          bool zeroAllowed = false,
          bool reference = false}) =>
      Padding(
          key: ValueKey('wrapper-$fieldId'),
          padding: const EdgeInsets.only(bottom: 12),
          child: TextFormField(
            key: ValueKey(fieldId),
            controller: controller,
            enabled: !_saving,
            keyboardType: number
                ? const TextInputType.numberWithOptions(decimal: true)
                : TextInputType.text,
            decoration: InputDecoration(
                labelText: label, border: const OutlineInputBorder()),
            onChanged: (_) => setState(() {
              if (reference) _manual = true;
              if (fieldId == 'food-quantity' && _serving != null) {
                final quantity = _parse(_quantity.text);
                _servingCount.text = quantity != null && quantity > 0
                    ? _number(quantity / _serving!.quantity)
                    : '';
              }
            }),
            validator: (value) {
              if (value == null || value.trim().isEmpty) return '입력해 주세요.';
              if (number) {
                final parsed = _parse(value);
                if (parsed == null ||
                    (zeroAllowed ? parsed < 0 : parsed <= 0)) {
                  return zeroAllowed
                      ? '0 이상의 숫자를 입력해 주세요.'
                      : '0보다 큰 숫자를 입력해 주세요.';
                }
              }
              return null;
            },
          ));

  void _chooseFood() {
    FocusScope.of(context).unfocus();
    setState(() {
      _choosing = true;
      _saveError = null;
    });
  }

  void _enterManually({bool reset = false}) {
    setState(() {
      if (reset) {
        _selection++;
        _name.clear();
        _unit.clear();
        _basisQuantity.clear();
        _basisCalories.clear();
        _quantity.clear();
        for (final field in _nutrientFields.values) {
          field.clear();
        }
      }
      _choosing = false;
      _manual = true;
      _reference = null;
      _serving = null;
      _saveError = null;
    });
  }

  Future<void> _openCustomFood() async {
    final result = await Navigator.of(context)
        .push<({FoodReference food, String meal})>(MaterialPageRoute(
      builder: (_) => CustomFoodScreen(initialMeal: _meal),
    ));
    if (mounted && result != null) {
      await _select(result.food, 1, meal: result.meal);
    }
  }

  Widget _foodDetails(FoodReference food) => ExpansionTile(
        key: ValueKey('reference-details-${food.id}'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(top: 8),
        title: const Text('영양 기준·출처'),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    '영양성분 기준 ${_number(food.basisQuantity)} ${food.unit}당 ${formatCalories(food.basisCalories)} kcal'),
                Text(food.source == FoodReference.customSource
                    ? '출처 · 내가 입력한 추정값'
                    : '출처 · ${food.source}'),
                if (food.manufacturer != null)
                  Text('제조사 · ${food.manufacturer}'),
                if (food.sourceDate != null)
                  Text('자료 기준일 · ${food.sourceDate}'),
                if (food.source == BarcodeProducts.off)
                  const SelectableText(
                      'https://world.openfoodfacts.org/ · https://opendatacommons.org/licenses/odbl/1-0/')
                else if (food.source == BarcodeProducts.usda)
                  const SelectableText('https://fdc.nal.usda.gov/')
                else if (food.source != FoodReference.customSource &&
                    food.source != FoodReference.labelSource)
                  const SelectableText(
                      'https://various.foodsafetykorea.go.kr/nutrient/'),
              ],
            ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final calculated = _calculated;
    final unit = _unit.text.trim();
    final food = _manual ? null : _reference;
    final preview = _manual ? _snapshot() : food;
    final catalog = food != null && identical(food, widget.initialEntry?.food)
        ? ref.watch(catalogNutrientsForFoodProvider(food)).valueOrNull
        : null;
    final isCustom = food?.source == FoodReference.customSource;
    return PopScope(
        canPop: !_saving,
        child: Scaffold(
          appBar: AppBar(
              title: Text(_choosing
                  ? '식품 검색'
                  : widget.initialEntry == null
                      ? '음식 추가'
                      : '음식 기록 수정'),
              actions: [
                if (_choosing && _savedAny)
                  TextButton(
                    onPressed:
                        _saving ? null : () => Navigator.of(context).pop(),
                    child: const Text('완료'),
                  ),
              ]),
          body: _choosing
              ? FoodSearchPicker(
                  key: ValueKey(ref.watch(userIdentityProvider).userId),
                  onSelect: _select,
                  onManualEntry: () => _enterManually(reset: true),
                  onCustomEntry: _openCustomFood,
                  onContinue: _name.text.isEmpty
                      ? null
                      : () => setState(() => _choosing = false),
                )
              : Form(
                  key: _formKey,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    Wrap(
                      spacing: 12,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(widget.date),
                        PopupMenuButton<String>(
                          tooltip: '끼니 변경',
                          enabled: !_saving,
                          initialValue: _meal,
                          onSelected: (meal) => setState(() => _meal = meal),
                          itemBuilder: (_) => [
                            for (final meal in nutritionMeals.entries)
                              PopupMenuItem(
                                value: meal.key,
                                child: Text(meal.value),
                              ),
                          ],
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 12),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(nutritionMeals[_meal] ?? _meal),
                                const Icon(Icons.arrow_drop_down),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    AppCard(
                      title: _manual ? '영양표시 입력' : '선택한 음식',
                      trailing: AppStatusChip(_manual ? '직접 입력' : '선택 완료'),
                      footer: Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        children: [
                          TextButton(
                              onPressed: _saving ? null : _chooseFood,
                              child: const Text('변경')),
                          if (!_manual)
                            TextButton(
                                onPressed: _saving ? null : _enterManually,
                                child: const Text('제품 영양표시로 직접 입력')),
                        ],
                      ),
                      child: _manual
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _field(_name, '식품 이름',
                                    fieldId: 'food-name', reference: true),
                                _field(_unit, '양의 단위',
                                    fieldId: 'food-unit', reference: true),
                                _field(_basisQuantity,
                                    '기준량${unit.isEmpty ? '' : ' ($unit)'}',
                                    fieldId: 'food-basis-quantity',
                                    number: true,
                                    reference: true),
                                _field(_basisCalories, '기준 열량 (kcal)',
                                    fieldId: 'food-basis-calories',
                                    number: true,
                                    zeroAllowed: true,
                                    reference: true),
                                const Text('제품 영양표시에 적힌 기준량과 열량을 입력해 주세요.'),
                                const SizedBox(height: 12),
                                const Text('출처 · 제품 영양표시 직접입력'),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(_reference!.name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium),
                                const SizedBox(height: 4),
                                Text(food?.source == BarcodeProducts.mfds ||
                                        food?.source == BarcodeProducts.off ||
                                        food?.source == BarcodeProducts.usda
                                    ? '${food?.source} · 포장에 적힌 기준량과 성분을 확인해 주세요.'
                                    : food?.source == FoodReference.labelSource
                                        ? '영양표에서 확인한 값이에요. 유사 식품으로 채운 항목은 추정치로 표시해요.'
                                        : isCustom
                                            ? '내가 입력한 추정값'
                                            : '식약처 영양성분 DB 기준 추정치예요. 조리법·브랜드에 따라 달라질 수 있어요.'),
                                _foodDetails(_reference!),
                              ],
                            ),
                    ),
                    const SizedBox(height: 12),
                    AppCard(
                      title: '먹은 양',
                      trailing: AppStatusChip(
                          calculated == null ? '양 입력 필요' : '계산 완료',
                          tone: calculated == null
                              ? AppStatusTone.neutral
                              : AppStatusTone.success),
                      footer: Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        children: [
                          if (widget.initialEntry == null)
                            FilledButton.tonal(
                              onPressed: _saving
                                  ? null
                                  : () => _save(keepAdding: true),
                              child: const Text('저장하고 계속 추가'),
                            ),
                          FilledButton(
                            key: const ValueKey('food-save-and-finish'),
                            onPressed: _saving ? null : _save,
                            child: Text(_saving
                                ? '저장 중'
                                : widget.initialEntry == null
                                    ? '완료'
                                    : '식사 기록 저장'),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!_manual) _servingEditor(),
                          _field(_quantity,
                              '먹은 양${unit.isEmpty ? '' : ' ($unit)'}',
                              fieldId: 'food-quantity', number: true),
                          Text(unit.isEmpty
                              ? '기준량과 먹은 양은 같은 단위로 입력해 주세요.'
                              : '기준량과 같은 $unit 단위로 입력해 주세요.'),
                          const SizedBox(height: 12),
                          if (_manual) _nutrientsEditor(),
                          if (preview != null &&
                              calculated != null &&
                              (!_manual || !preview.nutrients.isEmpty))
                            FoodNutrientBreakdown(
                              food: preview,
                              quantity: _parse(_quantity.text)!,
                              calories: calculated,
                              catalog: catalog,
                            )
                          else
                            Semantics(
                                liveRegion: true,
                                child: Text(
                                    calculated == null
                                        ? '먹은 양을 입력하면 열량을 계산해요.'
                                        : '먹은 열량 ${formatCalories(calculated)} kcal',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge)),
                          if (_saveError != null)
                            Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Text(_saveError!,
                                    style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .error))),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                  ])),
        ));
  }
}
