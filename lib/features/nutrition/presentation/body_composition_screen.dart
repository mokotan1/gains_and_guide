import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/providers/repository_providers.dart';
import '../application/nutrition_providers.dart';
import '../domain/daily_energy.dart';

class BodyCompositionScreen extends ConsumerStatefulWidget {
  const BodyCompositionScreen({
    super.key,
    required this.date,
    required this.owner,
    this.initial,
    this.birthYear,
  });

  final DateTime date;
  final String owner;
  final BodyCompositionMeasurement? initial;
  final int? birthYear;

  @override
  ConsumerState<BodyCompositionScreen> createState() =>
      _BodyCompositionScreenState();
}

class _BodyCompositionScreenState extends ConsumerState<BodyCompositionScreen> {
  final _weight = TextEditingController();
  final _muscle = TextEditingController();
  final _value = TextEditingController();
  final _height = TextEditingController();
  final _age = TextEditingController();
  late DateTime _date;
  BodyCompositionKind? _kind;
  RestingEnergyEquationSex? _equationSex;
  bool _saving = false;
  String? _error;

  bool get _usingHeightWeight => _kind == BodyCompositionKind.heightWeight;

  @override
  void initState() {
    super.initState();
    _date = DateUtils.dateOnly(widget.date);
    final initial = widget.initial;
    _kind = initial?.kind ?? BodyCompositionKind.heightWeight;
    _weight.text = initial?.weightKg?.toString() ?? '';
    _muscle.text = initial?.muscleKg?.toString() ?? '';
    _value.text = initial?.value?.toString() ?? '';
    _height.text = initial?.heightCm?.toString() ?? '';
    _age.text = initial?.ageYears?.toString() ?? _suggestedAge(_date);
    _equationSex = initial?.equationSex;
  }

  @override
  void dispose() {
    _weight.dispose();
    _muscle.dispose();
    _value.dispose();
    _height.dispose();
    _age.dispose();
    super.dispose();
  }

  String _suggestedAge(DateTime date) {
    final birthYear = widget.birthYear;
    if (birthYear == null || birthYear < 1900) return '';
    final age = date.year - birthYear;
    return age >= 19 ? '$age' : '';
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(1900),
      lastDate: DateUtils.dateOnly(ref.read(diaryClockProvider)()),
    );
    if (date != null && mounted) {
      setState(() {
        if (widget.initial?.ageYears == null &&
            _age.text == _suggestedAge(_date)) {
          _age.text = _suggestedAge(date);
        }
        _date = date;
      });
    }
  }

  double? _number(TextEditingController controller) {
    final text = controller.text.trim();
    return text.isEmpty ? null : double.tryParse(text) ?? double.nan;
  }

  BodyCompositionMeasurement _measurement() => BodyCompositionMeasurement(
        date: nutritionDateKey(_date),
        weightKg: _number(_weight),
        muscleKg: _number(_muscle),
        kind: _kind,
        value: _kind?.unit == null ? null : _number(_value),
        heightCm: _usingHeightWeight ? _number(_height) : null,
        ageYears: _usingHeightWeight ? int.tryParse(_age.text.trim()) : null,
        equationSex: _usingHeightWeight ? _equationSex : null,
      );

  Future<void> _save() async {
    final owner = ref.read(userIdentityProvider).userId;
    if (_saving || owner != widget.owner) return;
    final result = _measurement();
    if (!result.isValid ||
        (result.kind != null && !(result.dailyBmr?.isFinite ?? false)) ||
        (result.weightKg == null &&
            result.muscleKg == null &&
            result.kind == null)) {
      setState(() => _error = switch (_kind) {
            BodyCompositionKind.heightWeight =>
              '키와 체중, 만 19세 이상 나이와 계산 기준을 확인해 주세요. 골격근량을 입력했다면 체중 이하여야 해요.',
            BodyCompositionKind.bodyFatPercent =>
              '같은 측정일의 체중과 0~100% 사이의 체지방률을 확인해 주세요.',
            _ => '양수인 측정값을 입력해 주세요. 제지방량과 골격근량은 체중보다 클 수 없어요.',
          });
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final today = nutritionDateKey(ref.read(diaryClockProvider)());
    final revision = ref.read(nutritionRevisionProvider.notifier);
    try {
      await ref
          .read(bodyCompositionRepositoryProvider)
          .saveAndSyncProfile(owner, result, today: today);
      revision.state++;
      if (!mounted || ref.read(userIdentityProvider).userId != owner) return;
      Navigator.of(context).pop(result);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '체성분을 저장하지 못했어요. 다시 시도해 주세요.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final owner = ref.watch(userIdentityProvider).userId;
    if (owner != widget.owner) {
      return Scaffold(
        appBar: AppBar(title: const Text('기초대사량 계산기')),
        body: const Center(child: Text('사용자가 변경됐어요. 프로필에서 다시 열어 주세요.')),
      );
    }
    final enabled = !_saving;
    const numberKeyboard = TextInputType.numberWithOptions(decimal: true);
    return Scaffold(
      appBar: AppBar(title: const Text('기초대사량 계산기')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          OutlinedButton.icon(
            onPressed: enabled ? _pickDate : null,
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text('측정일 · ${nutritionDateKey(_date)}'),
          ),
          const SizedBox(height: 20),
          Text('기초대사량 계산 방법', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final kind in BodyCompositionKind.values)
                ChoiceChip(
                  label: Text(kind == BodyCompositionKind.measuredBmr
                      ? '기초대사량 직접 입력'
                      : kind.label),
                  selected: _kind == kind,
                  onSelected: enabled
                      ? (selected) {
                          setState(() {
                            _kind = selected ? kind : null;
                            _value.clear();
                            _error = null;
                          });
                        }
                      : null,
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _weight,
            enabled: enabled,
            keyboardType: numberKeyboard,
            decoration: const InputDecoration(labelText: '체중 (kg)'),
          ),
          if (_usingHeightWeight) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _height,
              enabled: enabled,
              keyboardType: numberKeyboard,
              decoration: const InputDecoration(labelText: '키 (cm)'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _age,
              enabled: enabled,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: '측정일의 만 나이 (세)',
                helperText: widget.initial?.ageYears == null &&
                        _suggestedAge(_date).isNotEmpty
                    ? '출생연도로 채운 나이를 확인해 주세요.'
                    : null,
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<RestingEnergyEquationSex>(
              initialValue: _equationSex,
              decoration: const InputDecoration(labelText: '공식의 성별 기준'),
              items: [
                for (final sex in RestingEnergyEquationSex.values)
                  DropdownMenuItem(value: sex, child: Text(sex.label)),
              ],
              onChanged:
                  enabled ? (sex) => setState(() => _equationSex = sex) : null,
            ),
          ],
          if (_kind?.unit case final unit?) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _value,
              enabled: enabled,
              keyboardType: numberKeyboard,
              decoration: InputDecoration(
                labelText: '${_kind!.label} ($unit)',
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _muscle,
            enabled: enabled,
            keyboardType: numberKeyboard,
            decoration: const InputDecoration(labelText: '골격근량 (kg, 선택)'),
          ),
          if (_kind != null)
            ListenableBuilder(
              listenable:
                  Listenable.merge([_weight, _muscle, _height, _age, _value]),
              builder: (context, _) {
                final bmr = _measurement().dailyBmr;
                return Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    bmr != null && bmr.isFinite
                        ? '기초대사량 ${NumberFormat.decimalPattern('ko_KR').format(bmr.round())} kcal/일'
                        : '필수 값을 입력하면 기초대사량이 표시돼요.',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                );
              },
            ),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: enabled ? _save : null,
            child: Text(_saving ? '저장 중' : '체성분 저장'),
          ),
        ],
      ),
    );
  }
}
