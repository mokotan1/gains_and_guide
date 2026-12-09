import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/providers/repository_providers.dart';
import '../application/nutrition_providers.dart';
import '../data/food_search_repository.dart';
import '../data/mfds_food_catalog.dart';
import '../domain/food_entry.dart';
import '../domain/food_search_filter.dart';
import 'nutrient_breakdown_widgets.dart';

class FoodSearchPicker extends ConsumerStatefulWidget {
  const FoodSearchPicker({
    super.key,
    required this.onSelect,
    required this.onManualEntry,
    this.onCustomEntry,
    this.onContinue,
  });

  final void Function(FoodReference, double) onSelect;
  final VoidCallback onManualEntry;
  final VoidCallback? onCustomEntry;
  final VoidCallback? onContinue;

  @override
  ConsumerState<FoodSearchPicker> createState() => _FoodSearchPickerState();
}

class _FoodSearchPickerState extends ConsumerState<FoodSearchPicker> {
  final _query = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _debounce;
  FoodSearchFilter _filter = const FoodSearchFilter();
  final _results = <FoodReference>[];
  final _seenIds = <String>{};
  final _servingCounts = <String, double>{};
  final _savingFavorites = <(String, String)>{};
  FoodSearchPage? _lastPage;
  String? _message, _moreError;
  int? _totalResults;
  int _request = 0;
  bool _loading = true, _loadingMore = false;
  bool _showFavorites = false;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_prefetchNextPage);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _request == 0) _search();
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _resetResults() {
    _loading = true;
    _loadingMore = false;
    _results.clear();
    _seenIds.clear();
    _servingCounts.clear();
    _lastPage = null;
    _totalResults = null;
    _message = null;
    _moreError = null;
  }

  void _onQueryChanged(String value) {
    if (_showFavorites) {
      setState(() {});
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
      return;
    }
    _debounce?.cancel();
    _request++;
    setState(_resetResults);
    _debounce = Timer(const Duration(milliseconds: 300), _search);
  }

  void _toggleFavorites(bool selected) {
    _debounce?.cancel();
    _request++;
    setState(() {
      _showFavorites = selected;
      _resetResults();
    });
    if (selected) {
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
    } else {
      _search();
    }
  }

  Future<void> _setFavorite(
      String userId, FoodReference food, bool favorite) async {
    final key = (userId, food.id);
    if (_savingFavorites.contains(key)) return;
    setState(() => _savingFavorites.add(key));
    try {
      await ref
          .read(favoriteFoodsProvider(userId).notifier)
          .setFavorite(food, favorite);
    } catch (_) {
      if (mounted && userId == ref.read(userIdentityProvider).userId) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('즐겨찾기를 변경하지 못했어요. 다시 시도해 주세요.')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingFavorites.remove(key));
    }
  }

  void _applyFilter(FoodSearchFilter filter) {
    if (filter.group == _filter.group && filter.store == _filter.store) return;
    _filter = filter;
    _search();
  }

  void _prefetchNextPage() {
    if (_loading ||
        _loadingMore ||
        _moreError != null ||
        _lastPage?.nextPage == null) {
      return;
    }
    final position = _scrollController.position;
    if (position.hasContentDimensions && position.extentAfter < 320) {
      _search(more: true);
    }
  }

  Future<void> _search({bool more = false}) async {
    final previous = more ? _lastPage : null;
    if (more && (previous?.nextPage == null || _loadingMore)) return;
    _debounce?.cancel();
    final request = ++_request;
    setState(() {
      if (more) {
        _loadingMore = true;
        _moreError = null;
      } else {
        _resetResults();
      }
    });
    if (!more && _scrollController.hasClients) _scrollController.jumpTo(0);
    try {
      final found = await ref.read(foodSearchRepositoryProvider).searchPage(
          previous?.query ?? _query.text.trim(),
          page: previous?.nextPage ?? 1,
          source: previous?.source,
          filter: _filter);
      if (!mounted || request != _request) return;
      setState(() {
        _results.addAll(found.items.where((food) => _seenIds.add(food.id)));
        _lastPage = found;
        if (!more) _totalResults = found.total;
        if (_results.isEmpty && found.nextPage == null) {
          _message = '조건에 맞는 식품이 없어요. 다른 검색어나 식품군으로 찾아보세요.';
        }
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        if (more) {
          _moreError = '추가 결과를 불러오지 못했어요. 다시 시도해 주세요.';
        } else {
          _message = '지금은 식품 검색을 이용하기 어려워요. 다시 검색하거나 직접 입력해 주세요.';
        }
      });
    } finally {
      if (mounted && request == _request) {
        setState(() {
          _loading = false;
          _loadingMore = false;
        });
      }
    }
  }

  String get _resultLabel {
    final total = _totalResults;
    final count = _foodNumber.format(total ?? _results.length);
    if (total == null && _lastPage?.nextPage != null) return '현재 $count개 표시';
    return '검색 결과 $count개';
  }

  void _submit() {
    FocusScope.of(context).unfocus();
    if (!_showFavorites) _search();
  }

  Widget _chip(String label, bool selected, VoidCallback onPressed) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onPressed(),
      showCheckmark: false,
      backgroundColor: colors.surface,
      selectedColor: dark ? const Color(0xFF273954) : const Color(0xFFEAF1FF),
      side:
          BorderSide(color: selected ? colors.primary : colors.outlineVariant),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
      labelStyle: theme.textTheme.labelSmall?.copyWith(
          color: selected ? colors.primary : colors.onSurface,
          fontWeight: FontWeight.w600),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final userId = ref.watch(userIdentityProvider).userId;
    final favoritesProvider = favoriteFoodsProvider(userId);
    final favorites = ref.watch(favoritesProvider);
    final savedFoods = favorites.valueOrNull ?? const <FoodReference>[];
    final favoriteIds = {for (final food in savedFoods) food.id};
    final favoriteQuery = normalizeFoodSearch(_query.text);
    final visibleFoods = _showFavorites
        ? savedFoods
            .where((food) =>
                normalizeFoodSearch(food.name).contains(favoriteQuery))
            .toList()
        : _results;
    final loading = _showFavorites ? favorites.isLoading : _loading;
    final label = _showFavorites
        ? visibleFoods.isNotEmpty
            ? '즐겨찾기 ${_foodNumber.format(visibleFoods.length)}개'
            : favoriteQuery.isEmpty
                ? '즐겨찾기가 비어 있어요. 검색 결과의 별을 눌러 추가하세요.'
                : '검색어와 일치하는 즐겨찾기가 없어요.'
        : _message ?? _resultLabel;
    return CustomScrollView(
      controller: _scrollController,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const ValueKey('food-search-query'),
                  controller: _query,
                  maxLength: 80,
                  textInputAction: TextInputAction.search,
                  onChanged: _onQueryChanged,
                  onSubmitted: (_) => _submit(),
                  decoration: InputDecoration(
                    labelText: _showFavorites ? '즐겨찾기 검색' : '식품 이름 검색',
                    hintText: '삼겹살, 피자, 도시락',
                    counterText: '',
                    filled: true,
                    fillColor: colors.surface,
                    border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12)),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: colors.outlineVariant),
                    ),
                    prefixIcon: IconButton(
                      key: const ValueKey('food-search-submit'),
                      onPressed: _submit,
                      tooltip: _showFavorites ? '즐겨찾기 검색' : '식약처 식품 검색',
                      icon: const Icon(Icons.search),
                    ),
                    suffixIcon: _query.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: '검색어 지우기',
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _query.clear();
                              if (_showFavorites) {
                                _onQueryChanged('');
                              } else {
                                _search();
                              }
                            },
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                if (!_showFavorites)
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final group in [null, ...FoodGroup.values])
                        _chip(group?.label ?? '전체', group == _filter.group,
                            () => _applyFilter(FoodSearchFilter(group: group))),
                    ],
                  ),
                if (!_showFavorites && _filter.group == FoodGroup.packaged) ...[
                  const SizedBox(height: 4),
                  Text('편의점', style: theme.textTheme.labelSmall),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final store in [null, ...ConvenienceStore.values])
                        _chip(
                            store?.label ?? '모두',
                            store == _filter.store,
                            () => _applyFilter(FoodSearchFilter(
                                group: FoodGroup.packaged, store: store))),
                    ],
                  ),
                ],
                Wrap(
                  spacing: 8,
                  children: [
                    FilterChip(
                      label: const Text('즐겨찾기'),
                      avatar: const Icon(Icons.star_outline, size: 18),
                      selected: _showFavorites,
                      onSelected: _toggleFavorites,
                    ),
                    if (widget.onCustomEntry != null)
                      TextButton(
                        onPressed: widget.onCustomEntry,
                        child: const Text('직접 입력'),
                      ),
                    TextButton(
                      onPressed: widget.onManualEntry,
                      child: const Text('제품 영양표시로 직접 입력'),
                    ),
                    if (widget.onContinue != null)
                      TextButton(
                        onPressed: widget.onContinue,
                        child: const Text('기존 입력 이어가기'),
                      ),
                  ],
                ),
                if (_showFavorites && favorites.hasError)
                  TextButton(
                    onPressed: () => ref.invalidate(favoritesProvider),
                    child: const Text('즐겨찾기 다시 불러오기'),
                  )
                else if (loading)
                  const LinearProgressIndicator(semanticsLabel: '식품 검색 중')
                else
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      label,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList.builder(
            itemCount: visibleFoods.length,
            itemBuilder: (context, index) {
              final food = visibleFoods[index];
              final isFavorite = favoriteIds.contains(food.id);
              return Padding(
                key: ValueKey(food.id),
                padding: const EdgeInsets.only(bottom: 8),
                child: _FoodResult(
                  food: food,
                  isFavorite: isFavorite,
                  onFavorite: favorites.hasValue &&
                          !_savingFavorites.contains((userId, food.id))
                      ? () => _setFavorite(userId, food, !isFavorite)
                      : null,
                  count: _servingCounts[food.id] ?? 1,
                  onCountChanged: (value) =>
                      setState(() => _servingCounts[food.id] = value),
                  onSelect: (count) => widget.onSelect(food, count),
                ),
              );
            },
          ),
        ),
        if (!_showFavorites && _lastPage?.nextPage != null)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_moreError != null)
                    Semantics(liveRegion: true, child: Text(_moreError!)),
                  OutlinedButton.icon(
                    onPressed: _loadingMore ? null : () => _search(more: true),
                    icon: _loadingMore
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.expand_more),
                    label: Text(_loadingMore ? '불러오는 중' : '검색 결과 더 보기'),
                  ),
                ],
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ],
    );
  }
}

final _foodNumber = NumberFormat('#,##0.#', 'ko_KR');

class _FoodResult extends StatelessWidget {
  const _FoodResult(
      {required this.food,
      required this.isFavorite,
      required this.onFavorite,
      required this.count,
      required this.onCountChanged,
      required this.onSelect});

  final FoodReference food;
  final bool isFavorite;
  final VoidCallback? onFavorite;
  final double count;
  final ValueChanged<double> onCountChanged;
  final ValueChanged<double> onSelect;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final groups = [
      for (final group in FoodGroup.values)
        if (food.groups.contains(group)) group.label,
      for (final store in ConvenienceStore.values)
        if (food.stores.contains(store)) store.label,
    ];
    final serving = food.serving;
    final energy = food.servingCalories;
    final quantity = serving?.quantity ?? food.basisQuantity;
    final portion = '${_foodNumber.format(quantity)} ${food.unit}';
    final portionLabel = serving == null ? '기준 $portion' : '1인분 $portion';
    final macros = <String>[
      for (final macro in macroLabels.entries)
        if (food.nutrientAmountFor(macro.key, quantity) case final amount?)
          '${macro.value} ${nutrientAmountLabel(macro.key, amount)}',
    ];
    final border = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: colors.outlineVariant),
    );
    final title = Text(food.name.replaceAll('_', ' '),
        style: theme.textTheme.titleSmall?.copyWith(fontSize: 16));
    final metadata = groups.isEmpty
        ? null
        : Text(groups.join(' · '), style: theme.textTheme.labelSmall);
    final kcal = '${_foodNumber.format(energy ?? food.basisCalories)} kcal';
    final summary = [kcal, ...macros].join(' · ');
    final kcalStyle = theme.textTheme.labelSmall
        ?.copyWith(color: colors.primary, fontWeight: FontWeight.w700);
    final missingMacros = Text('영양성분 일부 없음', style: theme.textTheme.labelSmall);
    return ExpansionTile(
      key: PageStorageKey('food-result-${food.id}'),
      leading: IconButton(
        tooltip:
            '${food.name.replaceAll('_', ' ')} 즐겨찾기 ${isFavorite ? '해제' : '추가'}',
        isSelected: isFavorite,
        onPressed: onFavorite,
        icon: const Icon(Icons.star_outline),
        selectedIcon: Icon(Icons.star, color: colors.primary),
      ),
      tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      shape: border,
      collapsedShape: border,
      backgroundColor: colors.surface,
      collapsedBackgroundColor: colors.surface,
      title: LayoutBuilder(builder: (context, constraints) {
        final stacked =
            constraints.maxWidth < MediaQuery.textScalerOf(context).scale(235);
        final pending = Text('1인분 확인 필요', style: theme.textTheme.labelSmall);
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              if (metadata != null) metadata,
              if (serving == null) pending,
              Text('$portionLabel · $summary', style: kcalStyle),
              if (macros.isEmpty) missingMacros,
            ],
          );
        }
        return Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [title, if (metadata != null) metadata],
              ),
            ),
            const SizedBox(width: 12),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth * .55),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (serving == null) pending,
                  Text(portionLabel, style: theme.textTheme.labelSmall),
                  Text(summary, textAlign: TextAlign.end, style: kcalStyle),
                  if (macros.isEmpty) missingMacros,
                ],
              ),
            ),
          ],
        );
      }),
      children: [
        const Divider(),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            serving == null
                ? '1회량 정보 없음 · 먹은 양 직접 입력'
                : serving.source == FoodServing.catalogSource
                    ? serving.description
                    : serving.label,
            style: theme.textTheme.bodySmall,
          ),
        ),
        if (food.manufacturer != null)
          Align(
            alignment: Alignment.centerLeft,
            child: Text(food.manufacturer!, style: theme.textTheme.bodySmall),
          ),
        if (energy != null)
          Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 14,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  label: '먹은 양',
                  child: DropdownButton<double>(
                    value: count,
                    items: [
                      for (final count in [0.5, 1.0, 1.5, 2.0])
                        DropdownMenuItem(
                            value: count,
                            child: Text('${_foodNumber.format(count)}인분')),
                    ],
                    onChanged: (value) {
                      if (value != null) onCountChanged(value);
                    },
                  ),
                ),
                Semantics(
                  liveRegion: true,
                  child: Text('${_foodNumber.format(energy * count)} kcal',
                      style: theme.textTheme.labelLarge),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
              onPressed: () => onSelect(count), child: const Text('이 식품 선택')),
        ),
      ],
    );
  }
}
