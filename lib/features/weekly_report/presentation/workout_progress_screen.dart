import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/repository_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../application/routine_progress_provider.dart';
import 'widgets/routine_progress_panel.dart';
import '../../nutrition/application/energy_budget_providers.dart';
import '../../nutrition/application/nutrition_providers.dart';
import '../../nutrition/presentation/daily_activity_cards.dart';
import '../../nutrition/presentation/diary_date_bar.dart';
import '../../workout_review/application/session_review_providers.dart';
import '../application/workout_progress_providers.dart';
import '../application/weekly_activity_view.dart';
import '../domain/cardio_progress.dart';
import 'weekly_activity_settings.dart';
import 'widgets/weekly_activity_card.dart';
import 'widgets/cardio_progress_panel.dart';
import 'widgets/progress_charts.dart';

enum _ReportMode {
  routine('루틴 성장'),
  endurance('심폐 지구력'),
  energy('소모 열량');

  const _ReportMode(this.label);
  final String label;
}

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
  late _ReportMode _mode = widget.openSteps && widget.through == null
      ? _ReportMode.energy
      : _ReportMode.routine;
  late final _end = progressDate(widget.through ?? DateTime.now());
  late final _visited = {_mode};

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(userIdentityProvider).userId;
    final modes = [
      for (final option in _ReportMode.values)
        if (widget.through == null || option != _ReportMode.energy) option
    ];
    return Scaffold(
      appBar: AppBar(
        backgroundColor: AppTheme.navy,
        foregroundColor: Colors.white,
        titleTextStyle: Theme.of(context)
            .textTheme
            .titleMedium
            ?.copyWith(color: Colors.white, fontSize: 20),
        title: const Text('운동 리포트'),
        actions: [
          IconButton(
            tooltip: '기록 새로고침',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _refresh(_mode),
          ),
        ],
      ),
      body: Column(children: [
        ColoredBox(
          color: AppTheme.navy,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: LayoutBuilder(
                builder: (context, constraints) =>
                    _reportMenu(modes, constraints.maxWidth)),
          ),
        ),
        Expanded(
            child: IndexedStack(
          key: ValueKey(user),
          index: modes.indexOf(_mode),
          children: [
            for (final option in modes)
              if (!_visited.contains(option))
                const SizedBox.shrink()
              else
                TickerMode(
                  enabled: option == _mode,
                  child: RefreshIndicator(
                    onRefresh: () => _refresh(option),
                    child: ListView(
                      primary: false,
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: option == _ReportMode.routine
                          ? const EdgeInsets.only(bottom: 32)
                          : const EdgeInsets.fromLTRB(16, 16, 16, 32),
                      children: [
                        switch (option) {
                          _ReportMode.routine => _routine(user),
                          _ReportMode.endurance => _cardio(user),
                          _ReportMode.energy => _energy(),
                        },
                      ],
                    ),
                  ),
                ),
          ],
        )),
      ]),
    );
  }

  Widget _reportMenu(List<_ReportMode> modes, double width) {
    final splitLabels = width / modes.length <
        MediaQuery.textScalerOf(context).scale(15) * 5.6 + 12;
    return Row(children: [
      for (final option in modes)
        Expanded(
            child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: ChoiceChip(
            showCheckmark: false,
            selected: _mode == option,
            selectedColor: AppTheme.mint,
            backgroundColor: const Color(0xff244447),
            side: BorderSide.none,
            padding: const EdgeInsets.symmetric(vertical: 10),
            labelPadding: const EdgeInsets.symmetric(horizontal: 2),
            labelStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: _mode == option ? AppTheme.navy : Colors.white,
                fontSize: 15,
                fontWeight: FontWeight.w700),
            label: SizedBox(
                width: double.infinity,
                child: Text(
                    splitLabels
                        ? option.label.replaceFirst(' ', '\n')
                        : option.label,
                    semanticsLabel: option.label,
                    textAlign: TextAlign.center,
                    softWrap: true,
                    maxLines: 2,
                    overflow: TextOverflow.visible)),
            onSelected: (_) => setState(() {
              _visited.add(option);
              _mode = option;
            }),
          ),
        )),
    ]);
  }

  Widget _energy() {
    final day = nutritionDateKey(ref.watch(selectedDiaryDateProvider));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const DiaryDateBar(),
      const SizedBox(height: 12),
      DailyActivityCards(
          date: day, showEnergyBudget: true, stepsFirst: widget.openSteps),
    ]);
  }

  Widget _routine(String user) => ref.watch(routineProgressProvider(_end)).when(
        data: (data) => RoutineProgressPanel(
            book: data,
            end: _end,
            onLink: (edit) async {
              if (!mounted || ref.read(userIdentityProvider).userId != user) {
                return false;
              }
              try {
                await ref
                    .read(cycleRepositoryProvider)
                    .save(edit.entry, edit.link);
                if (!mounted || ref.read(userIdentityProvider).userId != user) {
                  return false;
                }

                ref.invalidate(routineProgressProvider(_end));
                return true;
              } catch (_) {
                if (context.mounted &&
                    mounted &&
                    ref.read(userIdentityProvider).userId == user) {
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
                      content: Text('연결을 저장하지 못했어요. 이미 등록한 단계인지 확인해 주세요.')));
                }
                return false;
              }
            }),
        loading: _loading,
        error: (_, __) => Padding(
            padding: const EdgeInsets.all(16),
            child: _error(_ReportMode.routine)),
      );

  Widget _cardio(String user) => ref.watch(cardioReportProvider(_end)).when(
        skipLoadingOnRefresh: true,
        data: (report) =>
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          CardioProgressPanel(
            data: report,
            end: _end,
            restLine: ref.watch(cardioRestLineProvider).asData?.value,
            onSaveLine: (value) async {
              if (!mounted || ref.read(userIdentityProvider).userId != user) {
                return;
              }
              await ref.read(cardioRestLineProvider.notifier).save(value);
            },
            onEdit: (record) => _editCardio(record, user),
          ),
          if (report.weeks.isNotEmpty)
            WeeklyActivityCard(
              view: ref.watch(weeklyActivityViewProvider).asData?.value ??
                  WeeklyActivityView.summary,
              weeks: report.weeks,
              end: DateTime.parse(_end),
              onConfigure: () => openWeeklyActivitySettings(context),
            ),
        ]),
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
      if (mode == _ReportMode.energy) {
        final day = nutritionDateKey(ref.read(selectedDiaryDateProvider));
        refreshEnergyBudget(ref, day);
        await ref.read(energyBudgetProvider(day).future);
      } else {
        ref.invalidate(progressReviewsProvider(_end));
        if (mode == _ReportMode.routine) {
          ref.invalidate(routineProgressProvider(_end));
          await ref.read(routineProgressProvider(_end).future);
        } else {
          ref.invalidate(recentCardioProvider);
          ref.invalidate(cardioReportProvider(_end));
          await ref.read(cardioReportProvider(_end).future);
        }
      }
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
        ref.invalidate(recordedActivityEnergyProvider(record.date));
        ref.read(sessionReviewRevisionProvider.notifier).state++;
      }
    } catch (_) {
      if (mounted && ref.read(userIdentityProvider).userId == owner) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('비교 조건을 저장하지 못했어요.')));
      }
    }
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
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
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
