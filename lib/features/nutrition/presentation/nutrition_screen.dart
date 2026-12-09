import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/presentation/app_card.dart';
import '../../../core/providers/repository_providers.dart';
import '../application/nutrition_providers.dart';
import '../domain/food_entry.dart';
import 'daily_activity_cards.dart';
import 'daily_nutrition_card.dart';
import 'food_entry_form_screen.dart';
import 'nutrient_breakdown_widgets.dart';

export 'nutrient_breakdown_widgets.dart' show nutritionMeals;

class NutritionScreen extends ConsumerStatefulWidget {
  final DateTime? initialDate;
  const NutritionScreen({super.key, this.initialDate});
  @override
  ConsumerState<NutritionScreen> createState() => _NutritionScreenState();
}

class _NutritionScreenState extends ConsumerState<NutritionScreen> {
  final _deleting = <String>{};
  bool _formOpen = false;

  String _amountLabel(FoodEntry entry) {
    final serving = entry.food.serving;
    final quantity = entry.quantity == entry.quantity.roundToDouble()
        ? entry.quantity.toInt().toString()
        : entry.quantity.toString();
    final amount = '$quantity ${entry.food.unit}';
    if (serving == null) return amount;
    final count = (entry.quantity / serving.quantity)
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'\.?0+$'), '');
    return '$count회 · $amount';
  }

  @override
  void initState() {
    super.initState();
    final initial = widget.initialDate;
    if (initial != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(selectedDiaryDateProvider.notifier).state =
              DateTime(initial.year, initial.month, initial.day);
        }
      });
    }
  }

  void _moveDay(int days) {
    final date = ref.read(selectedDiaryDateProvider);
    ref.read(selectedDiaryDateProvider.notifier).state =
        DateTime(date.year, date.month, date.day + days);
  }

  Future<void> _pickDate() async {
    final selected = await showDatePicker(
        context: context,
        initialDate: ref.read(selectedDiaryDateProvider),
        firstDate: DateTime(1900),
        lastDate: DateTime(2200));
    if (selected != null && mounted) {
      ref.read(selectedDiaryDateProvider.notifier).state = selected;
    }
  }

  Future<void> _openForm(String meal, [FoodEntry? entry]) async {
    if (_formOpen) return;
    setState(() => _formOpen = true);
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => FoodEntryFormScreen(
            date: entry?.date ??
                nutritionDateKey(ref.read(selectedDiaryDateProvider)),
            meal: meal,
            initialEntry: entry)));
    if (mounted) setState(() => _formOpen = false);
  }

  Future<void> _chooseMeal() async {
    if (_formOpen) return;
    final meal = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('어떤 식사를 기록할까요?',
                  style: Theme.of(sheetContext).textTheme.titleLarge),
              for (final item in nutritionMeals.entries)
                ListTile(
                  leading: const Icon(Icons.restaurant_outlined),
                  title: Text(item.value),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(sheetContext, item.key),
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted && meal != null) await _openForm(meal);
  }

  Future<void> _delete(FoodEntry entry) async {
    if (_deleting.contains(entry.id)) return;
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
              title: const Text('식사 기록을 삭제할까요?'),
              content: Text(entry.food.name),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('유지')),
                TextButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: const Text('삭제'))
              ],
            ));
    if (confirmed != true || !mounted || _deleting.contains(entry.id)) return;
    setState(() => _deleting.add(entry.id));
    try {
      final uid = ref.read(userIdentityProvider).userId;
      await ref.read(nutritionRepositoryProvider).deleteEntry(uid, entry.id);
      ref.read(nutritionRevisionProvider.notifier).state++;
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('삭제하지 못했어요. 다시 시도해 주세요.')));
      }
    } finally {
      if (mounted) setState(() => _deleting.remove(entry.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final date = nutritionDateKey(ref.watch(selectedDiaryDateProvider));
    final entries = ref.watch(foodEntriesProvider(date));
    return Scaffold(
      appBar: AppBar(title: const Text('식단과 걸음')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          IconButton(
              tooltip: '이전 날짜',
              onPressed: () => _moveDay(-1),
              icon: const Icon(Icons.chevron_left)),
          Expanded(
              child: TextButton(
                  onPressed: _pickDate,
                  child: Text(date, textAlign: TextAlign.center))),
          IconButton(
              tooltip: '다음 날짜',
              onPressed: () => _moveDay(1),
              icon: const Icon(Icons.chevron_right)),
        ]),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: _formOpen ? null : _chooseMeal,
            icon: const Icon(Icons.add, size: 20),
            label: const Text('식사 추가'),
          ),
        ),
        const SizedBox(height: 12),
        DailyActivityCards(
          date: date,
          showEnergyBudget: true,
          afterEnergyBudget:
              DailyNutritionCard(key: ValueKey(date), date: date),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('식사 기록', style: Theme.of(context).textTheme.titleLarge),
            if (entries.valueOrNull?.isEmpty == true)
              const AppStatusChip('식단 미기록'),
          ],
        ),
        const SizedBox(height: 12),
        entries.when(
          loading: () => const Center(
              child: CircularProgressIndicator(semanticsLabel: '식사 기록 불러오는 중')),
          error: (_, __) => Column(children: [
            const Text('식사 기록을 불러오지 못했어요.'),
            TextButton(
                onPressed: () => ref.invalidate(foodEntriesProvider(date)),
                child: const Text('다시 시도'))
          ]),
          data: (rows) => Column(children: [
            for (final meal in nutritionMeals.entries)
              AppCard(
                  margin: const EdgeInsets.only(bottom: 12),
                  title: meal.value,
                  trailing: AppStatusChip(
                      '${rows.where((e) => e.meal == meal.key).length}개 기록'),
                  footer: TextButton.icon(
                      onPressed: _formOpen ? null : () => _openForm(meal.key),
                      icon: const Icon(Icons.add),
                      label: Text('${meal.value} 추가')),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!rows.any((e) => e.meal == meal.key))
                          const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: Text('아직 기록이 없어요.')),
                        for (final entry
                            in rows.where((e) => e.meal == meal.key))
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(spacing: 16, runSpacing: 4, children: [
                                    Text(
                                        '${meal.value} · ${_amountLabel(entry)}'),
                                    Text('${entry.calories} kcal',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleMedium),
                                  ]),
                                  const SizedBox(height: 8),
                                  Text(entry.food.name,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium),
                                  ExpansionTile(
                                      key: ValueKey('food-details-${entry.id}'),
                                      tilePadding: EdgeInsets.zero,
                                      title: const Text('출처·1회량'),
                                      children: [
                                        Align(
                                            alignment: Alignment.centerLeft,
                                            child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(entry.food.source ==
                                                          FoodReference
                                                              .customSource
                                                      ? '출처 · 내가 입력한 추정값'
                                                      : '출처 · ${entry.food.source}'),
                                                  Text(
                                                      '영양성분 기준 ${entry.food.basisQuantity} ${entry.food.unit}당 ${entry.food.basisCalories} kcal'),
                                                  if (entry.food.serving !=
                                                      null) ...[
                                                    Text(entry.food.serving!
                                                            .isUserDefined
                                                        ? '내가 정한 1회량 기준'
                                                        : '식약처 ${entry.food.serving!.label} 기준'),
                                                    Text(
                                                        '${entry.food.serving!.quantity} ${entry.food.unit} · ${entry.food.serving!.description}'),
                                                  ] else
                                                    const Text(
                                                        '1회량 정보 없음 · 기록한 중량 기준'),
                                                  if (entry.food.manufacturer !=
                                                      null)
                                                    Text(
                                                        '제조사 · ${entry.food.manufacturer}'),
                                                  if (entry.food.sourceDate !=
                                                      null)
                                                    Text(
                                                        '자료 기준일 · ${entry.food.sourceDate}'),
                                                ])),
                                      ]),
                                  Wrap(children: [
                                    TextButton(
                                        onPressed: _formOpen ||
                                                _deleting.contains(entry.id)
                                            ? null
                                            : () =>
                                                _openForm(entry.meal, entry),
                                        child: const Text('수정')),
                                    TextButton(
                                        onPressed: _deleting.contains(entry.id)
                                            ? null
                                            : () => _delete(entry),
                                        child: Text(_deleting.contains(entry.id)
                                            ? '삭제 중'
                                            : '삭제')),
                                  ]),
                                ]),
                          ),
                      ])),
          ]),
        ),
      ]),
    );
  }
}
