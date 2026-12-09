import 'package:flutter/material.dart';

import '../../routine/domain/exercise.dart';
import '../../routine/domain/calendar_exercise_details.dart';
import '../domain/calendar_catalog_matcher.dart';
import '../domain/calendar_event_parser.dart';

class CalendarDraftEditor extends StatefulWidget {
  const CalendarDraftEditor(
      {super.key,
      required this.draft,
      required this.matcher,
      this.current,
      this.requireActuals = false});
  final CalendarExerciseDraft draft;
  final CalendarCatalogMatcher matcher;
  final Exercise? current;
  final bool requireActuals;

  @override
  State<CalendarDraftEditor> createState() => _CalendarDraftEditorState();
}

class _CalendarDraftEditorState extends State<CalendarDraftEditor> {
  late final TextEditingController _name, _query, _sets, _reps, _weight;
  late List<CatalogMatchCandidate> _candidates;
  String? _choice, _error;
  late bool _bodyweight;
  late final List<TextEditingController> _actual;
  bool get _confirmActual =>
      widget.requireActuals || _base?.calendarDetails?.section == 'performed';
  bool get _showActual =>
      _confirmActual &&
      (_base == null ||
          _base!.setActualReps.any((v) => v == null) ||
          !_base!.setStatus.every((v) => v));
  Exercise? get _base =>
      widget.current ??
      widget.draft.exercise ??
      widget.draft.resolve(useOriginalName: true);
  bool get _cardio =>
      _base?.isCardio ??
      RegExp(r'\d\s*(?:분|minutes?|mins?)', caseSensitive: false)
          .hasMatch(widget.draft.rawText);

  @override
  void initState() {
    super.initState();
    _candidates = [...widget.draft.candidates];
    final base = _base;
    _name = TextEditingController(text: base?.name ?? widget.draft.rawName);
    _query = TextEditingController(text: widget.draft.rawName);
    _sets = TextEditingController(
        text: (base?.sets ?? widget.draft.parsedSets)?.toString() ?? '');
    _reps = TextEditingController(
        text: (base?.setReps.firstOrNull ?? widget.draft.parsedReps)
                ?.toString() ??
            '');
    _weight = TextEditingController(
        text: (base?.setWeights.firstOrNull ?? widget.draft.parsedWeight)
                ?.toString() ??
            '0');
    _bodyweight = base?.isBodyweight ?? widget.draft.rawText.contains('맨몸');
    _actual = List.generate(
        20,
        (i) => TextEditingController(
            text: base != null &&
                    i < base.setActualReps.length &&
                    base.setActualReps[i] != null
                ? '${base.setActualReps[i]}'
                : ''));
    final catalogId = base?.calendarDetails?.catalogId;
    for (final candidate in _candidates) {
      if (candidate.entry.catalogId == catalogId &&
          candidate.entry.isCardio == base?.calendarDetails?.catalogIsCardio) {
        _choice = candidate.entry.key;
      }
    }
    if (widget.current != null && catalogId == null) _choice = 'original';
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _query,
      _sets,
      _reps,
      _weight,
      ..._actual
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _search() {
    setState(() {
      _candidates = widget.matcher.suggest(_query.text, context: _query.text);
      _choice = null;
      _error = _candidates.isEmpty ? '맞는 종목이 없으면 원래 이름으로 사용할 수 있어요.' : null;
    });
  }

  void _apply() {
    final sets = int.tryParse(_sets.text.trim());
    final reps = int.tryParse(_reps.text.trim());
    final weight = double.tryParse(_weight.text.trim());
    if (_choice == null ||
        sets == null ||
        sets < 1 ||
        sets > 20 ||
        reps == null ||
        reps < 1 ||
        reps > 500 ||
        weight == null ||
        !weight.isFinite ||
        weight < 0 ||
        weight > 1000 ||
        (_choice == 'original' &&
            (_name.text.trim().isEmpty || _name.text.length > 100))) {
      setState(() => _error = '운동을 선택하고 세트수·반복수·중량을 확인해 주세요.');
      return;
    }
    final base = _base;
    CalendarCatalogExercise? catalog;
    for (final candidate in _candidates) {
      if (candidate.entry.key == _choice) catalog = candidate.entry;
    }
    // A catalog choice alone must never flatten heterogeneous source sets.
    final activeDraft = widget.current == null
        ? widget.draft
        : CalendarExerciseDraft(
            id: widget.draft.id,
            rawName: widget.draft.rawName,
            rawText: widget.draft.rawText,
            exercise: widget.current,
            candidates: widget.draft.candidates,
          );
    var resolved = activeDraft.resolve(
      catalog: catalog,
      useOriginalName: _choice == 'original',
      sets: sets != (base?.sets ?? widget.draft.parsedSets) ? sets : null,
      reps: reps != (base?.setReps.firstOrNull ?? widget.draft.parsedReps)
          ? reps
          : null,
      weight: weight !=
              (base?.setWeights.firstOrNull ?? widget.draft.parsedWeight ?? 0)
          ? weight
          : null,
      bodyweight: _bodyweight != base?.isBodyweight ? _bodyweight : null,
    );
    if (resolved == null) {
      setState(() => _error = '이 항목의 세트수·반복수를 입력해 주세요.');
      return;
    }
    if (_choice == 'original') {
      final metadata = resolved.calendarDetails;
      resolved = resolved.copyWith(
          name: _name.text.trim(),
          calendarDetails: metadata == null
              ? null
              : CalendarExerciseDetails.fromJson({
                  ...metadata.toJson(),
                  'catalogId': null,
                  'catalogIsCardio': false
                }));
    }
    if (_showActual) {
      final actual = [
        for (var i = 0; i < resolved.sets; i++)
          int.tryParse(_actual[i].text.trim())
      ];
      if (actual.any((value) =>
          value == null ||
          value < 0 ||
          value > 500 ||
          (_cardio && value == 0))) {
        setState(() => _error = '각 세트에서 실제 수행한 횟수나 시간을 입력해 주세요.');
        return;
      }
      resolved = resolved.copyWith(
        setStatus: List.filled(resolved.sets, true),
        setActualReps: actual,
        setFailed: [
          for (var i = 0; i < resolved.sets; i++)
            actual[i]! < resolved.setReps[i]
        ],
        calendarDetails:
            resolved.calendarDetails?.copyWith(section: 'performed'),
      );
    }
    Navigator.pop(context, resolved);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        title: const Text('운동 확인'),
        content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
                child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: const Text('원문 상세'),
                    children: [
                      Align(
                          alignment: Alignment.centerLeft,
                          child: Text(widget.draft.rawText)),
                    ]),
                const SizedBox(height: 12),
                TextField(
                    controller: _query,
                    onSubmitted: (_) => _search(),
                    decoration: const InputDecoration(labelText: '운동 이름으로 찾기')),
                TextButton.icon(
                    onPressed: _search,
                    icon: const Icon(Icons.search),
                    label: const Text('운동 검색')),
                DropdownButtonFormField<String>(
                  key: ValueKey(
                      'catalog-choice-${_candidates.map((c) => c.entry.key).join(',')}'),
                  initialValue: _choice,
                  itemHeight: null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: '연결할 운동'),
                  items: [
                    for (final entry in {
                      for (final c in _candidates) c.entry.key: c.entry
                    }.values)
                      DropdownMenuItem(
                          value: entry.key,
                          child: Text(entry.displayName,
                              maxLines: 2, overflow: TextOverflow.ellipsis)),
                    const DropdownMenuItem(
                        value: 'original', child: Text('원래 이름으로 사용')),
                  ],
                  onChanged: (value) => setState(() => _choice = value),
                ),
                if (_choice == 'original')
                  TextField(
                      controller: _name,
                      decoration: const InputDecoration(labelText: '운동 이름')),
                const SizedBox(height: 12),
                TextField(
                    key: const Key('draft-sets'),
                    onChanged: (_) => setState(() {}),
                    controller: _sets,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: '세트수')),
                TextField(
                    key: const Key('draft-reps'),
                    controller: _reps,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                        labelText: _cardio
                            ? '시간 (분)'
                            : _base?.calendarDetails?.targetUnit == 'seconds'
                                ? '시간 (초)'
                                : '반복수')),
                if (!_cardio) ...[
                  TextField(
                      key: const Key('draft-weight'),
                      controller: _weight,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                          labelText: '중량 (kg)',
                          helperMaxLines: 4,
                          helperText: '미입력 중량은 0kg로 두고 운동할 때 설정할 수 있어요.')),
                  CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('맨몸 운동'),
                      value: _bodyweight,
                      onChanged: (value) =>
                          setState(() => _bodyweight = value ?? false)),
                ],
                if (_showActual) ...[
                  const Text('범위나 최대 반복 표시는 실제 수행 횟수가 아니에요. 실제 값을 확인해 주세요.'),
                  for (var i = 0;
                      i < (int.tryParse(_sets.text.trim()) ?? 0).clamp(0, 20);
                      i++)
                    TextField(
                        key: ValueKey('draft-actual-$i'),
                        controller: _actual[i],
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                            labelText:
                                '${i + 1}세트 실제 ${_cardio ? '시간 (분)' : _base?.calendarDetails?.targetUnit == 'seconds' ? '시간 (초)' : '횟수'}')),
                ],
                if (_error != null)
                  Text(_error!,
                      style: TextStyle(
                          color: Theme.of(context).colorScheme.error)),
              ],
            ))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('취소')),
          FilledButton(onPressed: _apply, child: const Text('적용')),
        ],
      );
}
