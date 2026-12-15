import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/models/user_profile.dart';
import '../../../core/providers/repository_providers.dart';
import '../../../core/presentation/app_card.dart';
import '../../nutrition/application/energy_budget_providers.dart';
import '../../nutrition/application/nutrition_providers.dart';
import '../../nutrition/presentation/daily_activity_cards.dart';
import '../../nutrition/presentation/diary_date_bar.dart';
import '../../nutrition/presentation/energy_burn_chart.dart';
import '../../workout_review/domain/session_volume.dart';
import '../application/workout_progress_providers.dart';
import '../domain/cardio_progress.dart';
import 'weekly_report_screen.dart';
import 'widgets/cardio_progress_panel.dart';
import 'widgets/progress_charts.dart';
import 'widgets/strength_progress_panel.dart';

enum _ReportMode { strength, endurance, energy }

class WorkoutProgressScreen extends ConsumerStatefulWidget {
  const WorkoutProgressScreen(
      {super.key, this.through, this.openSteps = false});

  final bool openSteps;

  final DateTime? through;

  @override
  ConsumerState<WorkoutProgressScreen> createState() =>
      _WorkoutProgressScreenState();
}

class _WorkoutProgressScreenState extends ConsumerState<WorkoutProgressScreen> {
  late _ReportMode? _mode =
      widget.openSteps && widget.through == null ? _ReportMode.energy : null;
  late final _end = progressDate(widget.through ?? DateTime.now());

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(userIdentityProvider).userId;
    final day = nutritionDateKey(ref.watch(selectedDiaryDateProvider));
    final goal = ref.watch(onboardingProfileProvider).asData?.value?.goal;
    final mode = _mode ??
        (goal == TrainingGoal.generalFitness
            ? _ReportMode.endurance
            : _ReportMode.strength);
    return Scaffold(
      appBar: AppBar(
        title: const Text('리포트'),
        actions: [
          IconButton(
            tooltip: '기록 새로고침',
            icon: const Icon(Icons.refresh),
            onPressed: () => _refresh(mode),
          ),
          IconButton(
            tooltip: '주간 운동 평가',
            icon: const Icon(Icons.calendar_view_week),
            onPressed: () {
              final date = DateTime.parse(_end);
              final monday =
                  DateTime(date.year, date.month, date.day - date.weekday + 1);
              Navigator.of(context).push<void>(MaterialPageRoute(
                builder: (_) => WeeklyReportScreen(weekStart: monday),
              ));
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _refresh(mode),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Wrap(
              spacing: 8,
              children: [
                for (final option in _ReportMode.values)
                  if (option != _ReportMode.energy || widget.through == null)
                    ChoiceChip(
                      showCheckmark: false,
                      labelStyle: Theme.of(context)
                          .textTheme
                          .labelLarge
                          ?.copyWith(fontSize: 14),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 8),
                      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                      label: Text(switch (option) {
                        _ReportMode.strength => '루틴 총볼륨',
                        _ReportMode.endurance => '심폐 지구력',
                        _ReportMode.energy => '소모 열량',
                      }),
                      selected: mode == option,
                      onSelected: (_) => setState(() => _mode = option),
                    ),
              ],
            ),
            const SizedBox(height: 10),
            if (mode == _ReportMode.energy) ...[
              const DiaryDateBar(),
              const SizedBox(height: 8),
              DailyActivityCards(
                  date: day,
                  showEnergyBudget: true,
                  stepsFirst: widget.openSteps),
            ] else ...[
              if (widget.through == null)
                _ReportEnergyPreview(
                    date: day,
                    onOpen: () => setState(() => _mode = _ReportMode.energy)),
              KeyedSubtree(
                key: ValueKey((user, mode)),
                child:
                    mode == _ReportMode.strength ? _strength() : _cardio(user),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _strength() => ref.watch(sessionVolumeHistoryProvider(_end)).when(
        skipLoadingOnRefresh: false,
        data: (history) => history.isEmpty
            ? const ProgressPanel(
                '근력 훈련량', [Text('근력 운동을 저장하면 실제 수행과 회차별 훈련량을 볼 수 있어요.')])
            : _StrengthSelector(history: history),
        loading: _loading,
        error: (_, __) => _error(_ReportMode.strength),
      );

  Widget _cardio(String user) => ref.watch(cardioReportProvider(_end)).when(
        skipLoadingOnRefresh: false,
        data: (report) => CardioProgressPanel(
          data: report,
          end: _end,
          onEdit: (record) => _editCardio(record, user),
        ),
        loading: _loading,
        error: (_, __) => _error(_ReportMode.endurance),
      );

  Widget _loading() => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(
            child: CircularProgressIndicator(semanticsLabel: '운동 기록 불러오는 중')),
      );

  Widget _error(_ReportMode mode) => ProgressPanel('기록을 불러오지 못했어요', [
        TextButton(onPressed: () => _refresh(mode), child: const Text('다시 시도')),
      ]);

  Future<void> _refresh(_ReportMode mode) async {
    try {
      final day = nutritionDateKey(ref.read(selectedDiaryDateProvider));
      if (widget.through == null) refreshEnergyBudget(ref, day);
      if (mode == _ReportMode.energy) {
        await ref.read(energyBudgetProvider(day).future);
        return;
      }
      final reload = mode == _ReportMode.strength
          ? ref.refresh(sessionVolumeHistoryProvider(_end).future)
          : ref.refresh(cardioReportProvider(_end).future);
      await reload;
    } catch (_) {
      // The active panel owns the retry state.
    }
  }

  Future<void> _editCardio(CardioMeasurement record, String owner) async {
    final result = await showDialog<_ComparisonInput>(
      context: context,
      builder: (_) => Consumer(builder: (dialogContext, ref, _) {
        if (ref.watch(userIdentityProvider).userId == owner) {
          return _CardioDetailDialog(record: record);
        }
        return AlertDialog(
          content: const Text('계정이 변경되었어요.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('닫기'),
            ),
          ],
        );
      }),
    );
    if (!mounted ||
        result == null ||
        ref.read(userIdentityProvider).userId != owner) {
      return;
    }
    try {
      await ref.read(cardioComparisonRepositoryProvider).save(
            record,
            course: result.course,
            distance: result.distance,
            rpe: result.rpe,
          );
      if (mounted && ref.read(userIdentityProvider).userId == owner) {
        await _refresh(_ReportMode.endurance);
      }
    } catch (_) {
      if (mounted && ref.read(userIdentityProvider).userId == owner) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('비교 조건을 저장하지 못했어요.')));
      }
    }
  }
}

class _ReportEnergyPreview extends ConsumerWidget {
  const _ReportEnergyPreview({required this.date, required this.onOpen});
  final String date;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budget = ref.watch(energyBudgetProvider(date)).valueOrNull;
    if (budget == null || budget.totalBurnFullDayKcal == null) {
      return const SizedBox.shrink();
    }
    final through = ref.watch(dayHealthProvider(date)).valueOrNull?.$1.end;
    return AppCard(
      margin: const EdgeInsets.only(bottom: 16),
      onTap: onOpen,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
              child:
                  Text(date, style: Theme.of(context).textTheme.labelMedium)),
          const Icon(Icons.chevron_right, semanticLabel: '소모 내역 보기'),
        ]),
        EnergyBurnChart(
            budget: budget,
            through: through,
            compact: true,
            compareIntake: true),
      ]),
    );
  }
}

class _StrengthSelector extends StatefulWidget {
  const _StrengthSelector({required this.history});

  final List<SessionVolume> history;

  @override
  State<_StrengthSelector> createState() => _StrengthSelectorState();
}

class _StrengthSelectorState extends State<_StrengthSelector> {
  String? _date;

  @override
  Widget build(BuildContext context) {
    final recent = widget.history.take(30).toList();
    final selected = recent.firstWhere(
      (item) => item.date == _date,
      orElse: () => recent.first,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey(selected.date),
          initialValue: selected.date,
          isExpanded: true,
          decoration: const InputDecoration(labelText: '근력 회차'),
          items: [
            for (final item in recent)
              DropdownMenuItem(
                value: item.date,
                child: Text(
                  '${progressDay(item.date)} · ${item.routineName ?? item.exercises.first.name}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (date) => setState(() => _date = date),
        ),
        const SizedBox(height: 12),
        StrengthProgressPanel(session: selected, history: widget.history),
      ],
    );
  }
}

typedef _ComparisonInput = ({String? course, double? distance, double? rpe});

class _CardioDetailDialog extends StatefulWidget {
  const _CardioDetailDialog({required this.record});

  final CardioMeasurement record;

  @override
  State<_CardioDetailDialog> createState() => _CardioDetailDialogState();
}

class _CardioDetailDialogState extends State<_CardioDetailDialog> {
  final _form = GlobalKey<FormState>();
  late final _course = TextEditingController(text: widget.record.course);
  late final _distance =
      TextEditingController(text: widget.record.distance?.toString());
  late final _effort =
      TextEditingController(text: widget.record.rpe?.toString());

  @override
  void dispose() {
    _course.dispose();
    _distance.dispose();
    _effort.dispose();
    super.dispose();
  }

  double? _readNumber(String? raw) =>
      double.tryParse(raw?.trim().replaceAll(',', '.') ?? '');

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    return AlertDialog(
      title: const Text('유산소 비교 조건'),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${progressDay(record.date)} · ${record.activity}'),
              const SizedBox(height: 8),
              const Text('같은 코스나 기구는 같은 이름을 적어 주세요. 실제로 확인한 값만 입력하세요.'),
              TextFormField(
                controller: _course,
                maxLength: 100,
                decoration: const InputDecoration(labelText: '코스 또는 기구 이름'),
              ),
              if (record.reportedDistance != null)
                Text('기록된 거리 ${progressNumber(record.reportedDistance!)} km')
              else
                TextFormField(
                  controller: _distance,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: '실제 거리 (km)'),
                  validator: (value) {
                    if (value?.trim().isEmpty ?? true) return null;
                    final distance = _readNumber(value);
                    return distance == null ||
                            !distance.isFinite ||
                            distance <= 0
                        ? '0보다 큰 거리를 입력해 주세요.'
                        : null;
                  },
                ),
              if (record.reportedRpe != null)
                Text('기록된 체감 강도 ${progressNumber(record.reportedRpe!)}')
              else
                TextFormField(
                  controller: _effort,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: '체감 강도 (1~10)'),
                  validator: (value) {
                    if (value?.trim().isEmpty ?? true) return null;
                    final effort = _readNumber(value);
                    return effort == null ||
                            !effort.isFinite ||
                            effort < 1 ||
                            effort > 10
                        ? '1~10 사이의 강도를 입력해 주세요.'
                        : null;
                  },
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('취소')),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop<_ComparisonInput>(context, (
              course: _course.text,
              distance: record.reportedDistance == null
                  ? _readNumber(_distance.text)
                  : null,
              rpe:
                  record.reportedRpe == null ? _readNumber(_effort.text) : null,
            ));
          },
          child: const Text('저장'),
        ),
      ],
    );
  }
}
