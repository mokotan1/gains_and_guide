import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/presentation/app_card.dart';
import '../data/mfds_food_catalog.dart';
import '../domain/food_entry.dart';
import '../domain/food_nutrients.dart';
import '../domain/food_scan.dart';
import 'daily_nutrition_charts.dart';
import 'nutrient_breakdown_widgets.dart';

class MacroFoodPicker extends ConsumerStatefulWidget {
  const MacroFoodPicker({
    super.key,
    required this.label,
    required this.onRetake,
    required this.onSelect,
    required this.onReview,
    this.photo,
    this.quality,
    this.linkingBarcode = false,
  });

  final ScannedLabel label;
  final Uint8List? photo;
  final String? quality;
  final bool linkingBarcode;
  final VoidCallback onRetake;
  final ValueChanged<FoodReference> onSelect;
  final ValueChanged<ScannedLabel> onReview;

  @override
  ConsumerState<MacroFoodPicker> createState() => _MacroFoodPickerState();
}

class _MacroFoodPickerState extends ConsumerState<MacroFoodPicker> {
  late final _fields = {
    for (final id in labelMacros)
      id: TextEditingController(
          text: widget.label.values[id]
                  ?.toString()
                  .replaceFirst(RegExp(r'\.0$'), '') ??
              '')
  };
  Timer? _timer;
  Future<List<FoodReference>>? _results;
  bool _waiting = false;

  double? _amount(NutrientId id) {
    final raw = _fields[id]!.text.trim().replaceAll(',', '.');
    if (!RegExp(r'^\d*\.?\d+$').hasMatch(raw)) return null;
    final n = double.tryParse(raw);
    return n != null && n <= 1000000 ? n : null;
  }

  MacroProfile? get _target => MacroProfile.fromGrams(_amount(NutrientId.carbs),
      _amount(NutrientId.protein), _amount(NutrientId.fat));

  @override
  void initState() {
    super.initState();
    _search();
  }

  void _search() {
    _timer?.cancel();
    _waiting = false;
    final target = _target;
    _results = target == null
        ? null
        : ref.read(mfdsFoodCatalogProvider).matchMacros(target);
  }

  void _changed(String _) {
    _timer?.cancel();
    setState(() {
      _results = null;
      _waiting = _target != null;
    });
    if (_waiting) {
      _timer =
          Timer(const Duration(milliseconds: 300), () => setState(_search));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  void _showPhoto() {
    showDialog<void>(
        context: context,
        builder: (context) => Dialog.fullscreen(
            child: Scaffold(
                appBar: AppBar(title: const Text('촬영한 영양표')),
                body: Center(
                    child: InteractiveViewer(
                        maxScale: 6, child: Image.memory(widget.photo!))))));
  }

  Widget _field(NutrientId id) {
    final color = macroChartColors(Theme.of(context).colorScheme)[id]!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(id.label,
          style:
              Theme.of(context).textTheme.labelMedium?.copyWith(color: color)),
      const SizedBox(height: 6),
      Semantics(
          label: id.label,
          child: TextField(
            key: ValueKey(id),
            controller: _fields[id],
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            textInputAction: id == NutrientId.fat
                ? TextInputAction.done
                : TextInputAction.next,
            onChanged: _changed,
            decoration: const InputDecoration(
                hintText: '–',
                suffixText: 'g',
                isDense: true,
                contentPadding:
                    EdgeInsets.symmetric(horizontal: 9, vertical: 13)),
          )),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = widget.label;
    final amounts = {
      for (final id in labelMacros)
        if (_amount(id) case final value?) id: value
    };
    final edited = ScannedLabel(label.name, label.quantity, label.unit,
        label.kcal, amounts, label.ambiguous);
    final invalid = labelMacros.any((id) =>
        !amounts.containsKey(id) && _fields[id]!.text.trim().isNotEmpty);
    return Scaffold(
        appBar: AppBar(
            title: const Text('탄단지로 찾기'),
            leading: BackButton(onPressed: widget.onRetake),
            actions: [
              if (widget.photo != null)
                IconButton(
                    tooltip: '사진 보기',
                    icon: const Icon(Icons.image_outlined),
                    onPressed: _showPhoto),
              IconButton(
                  tooltip: '다시 촬영',
                  icon: const Icon(Icons.camera_alt_outlined),
                  onPressed: widget.onRetake),
            ]),
        body: SafeArea(
            child: ListView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                children: [
              AppCard(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    LayoutBuilder(builder: (_, constraints) {
                      final stacked = constraints.maxWidth <
                          MediaQuery.textScalerOf(context).scale(238);
                      final fields = [for (final id in labelMacros) _field(id)];
                      return stacked
                          ? Column(spacing: 10, children: fields)
                          : Row(spacing: 8, children: [
                              for (final field in fields) Expanded(child: field)
                            ]);
                    }),
                    const SizedBox(height: 12),
                    if (_target != null)
                      _RatioBar(amounts)
                    else
                      Text(
                          invalid
                              ? '0 이상인 숫자를 입력해 주세요.'
                              : amounts.length == 3
                                  ? '모두 0g이면 비율을 비교할 수 없어요.'
                                  : label.ambiguous
                                      ? '다르게 읽힌 값은 비웠어요. 같은 기준량의 수치를 입력해 주세요.'
                                      : '영양표의 같은 열에서 탄단지 세 값을 입력해 주세요. 0g은 0으로 적어 주세요.',
                          style: theme.textTheme.bodySmall),
                    if (widget.quality == 'glare' ||
                        widget.quality == 'blur' ||
                        edited.checkEnergy)
                      Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                              edited.checkEnergy
                                  ? '표시 열량과 차이가 커요. 수치를 확인해 주세요.'
                                  : widget.quality == 'glare'
                                      ? '빛이 반사돼요. 수치를 확인해 주세요.'
                                      : '글자가 흐려 보여요. 수치를 확인해 주세요.',
                              style: theme.textTheme.bodySmall)),
                  ])),
              TextButton.icon(
                  onPressed: invalid ? null : () => widget.onReview(edited),
                  icon: const Icon(Icons.edit_note_outlined),
                  label: Text(widget.linkingBarcode
                      ? '제품 정보 입력 후 바코드 연결'
                      : '영양표로 직접 기록하기')),
              if (_results != null || _waiting) ...[
                const SizedBox(height: 8),
                Text('탄단지 비율이 비슷한 음식', style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                    widget.linkingBarcode
                        ? '목록에서 고른 음식은 바코드에 연결되지 않아요.'
                        : '음식을 고른 뒤 먹은 양을 입력해요.',
                    style: theme.textTheme.bodySmall),
                const SizedBox(height: 12),
                FutureBuilder<List<FoodReference>>(
                    future: _results,
                    builder: (_, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const LinearProgressIndicator();
                      }
                      if (snapshot.hasError) {
                        return Column(children: [
                          const Text('식품 목록을 불러오지 못했어요.'),
                          OutlinedButton(
                              onPressed: () => setState(_search),
                              child: const Text('다시 시도')),
                        ]);
                      }
                      final foods = snapshot.requireData;
                      if (foods.isEmpty) {
                        return const Text(
                            '비율이 가까운 음식이 없어요. 영양표로 직접 기록할 수 있어요.');
                      }
                      return Column(spacing: 10, children: [
                        for (final food in foods)
                          _MatchCard(food, () => widget.onSelect(food))
                      ]);
                    })
              ],
            ])));
  }
}

class _RatioBar extends StatelessWidget {
  const _RatioBar(this.amounts);
  final Map<NutrientId, double> amounts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = macroChartColors(theme.colorScheme);
    final shares = macroEnergyPercentages((id) => amounts[id])!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Row(children: [
            for (final id in labelMacros)
              if (shares[id]! > 0)
                Expanded(
                    flex: shares[id]!,
                    child: Container(height: 8, color: colors[id]))
          ])),
      const SizedBox(height: 6),
      Wrap(alignment: WrapAlignment.spaceBetween, spacing: 6, children: [
        for (final id in labelMacros)
          Text('${macroLabels[id]} ${shares[id]}%',
              style: theme.textTheme.bodySmall?.copyWith(color: colors[id]))
      ]),
    ]);
  }
}

class _MatchCard extends StatelessWidget {
  const _MatchCard(this.food, this.onTap);
  final FoodReference food;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final quantity = food.serving?.quantity ?? food.basisQuantity;
    final amounts = {
      for (final id in labelMacros) id: food.nutrientAmountFor(id, quantity)!
    };
    return AppCard(
        onTap: onTap,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
                child: Text(food.name.replaceAll('_', ' · '),
                    style: theme.textTheme.titleSmall)),
            const Icon(Icons.chevron_right),
          ]),
          Text(
              '${formatNutrientNumber(quantity)} ${food.unit} 기준 · ${formatCalories(food.caloriesFor(quantity))} kcal',
              style: theme.textTheme.bodySmall),
          const SizedBox(height: 10),
          _RatioBar(amounts),
        ]));
  }
}
