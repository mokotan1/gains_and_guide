import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/repository_providers.dart';
import '../application/activity_export_service.dart';
import '../application/activity_share_service.dart';
import '../domain/workout_export.dart';

typedef _WorkoutQuery = ({DateTime start, DateTime end, bool deviceRecords});

final _workoutExportProvider =
    FutureProvider.autoDispose.family<WorkoutExport, _WorkoutQuery>(
  (ref, query) => ref.watch(activityExportServiceProvider).loadWorkout(
        query.start,
        query.end,
        includeDeviceHistory: query.deviceRecords,
      ),
);

class WorkoutExportScreen extends ConsumerStatefulWidget {
  const WorkoutExportScreen.csv({super.key, this.start, this.end}) : day = null;

  const WorkoutExportScreen.day({super.key, required DateTime date})
      : day = date,
        start = null,
        end = null;

  final DateTime? day, start, end;

  @override
  ConsumerState<WorkoutExportScreen> createState() =>
      _WorkoutExportScreenState();
}

class _WorkoutExportScreenState extends ConsumerState<WorkoutExportScreen> {
  late DateTime _start, _end;
  int? _recentDays;
  bool _deviceRecords = false;
  bool _detailed = false;
  bool _includeWeight = true;
  bool _busy = false;

  bool get _isDay => widget.day != null;

  _WorkoutQuery get _query =>
      (start: _start, end: _end, deviceRecords: _deviceRecords);

  @override
  void initState() {
    super.initState();
    _end = DateUtils.dateOnly(widget.day ?? widget.end ?? DateTime.now());
    _start = DateUtils.dateOnly(widget.day ??
        widget.start ??
        DateTime(_end.year, _end.month, _end.day - 6));
    _recentDays = widget.start == null && !_isDay ? 7 : null;
    ref.listenManual(
      userIdentityProvider.select((identity) => identity.userId),
      (_, __) => setState(() {
        _deviceRecords = false;
        _includeWeight = false;
      }),
    );
  }

  void _recent(int days) {
    final today = DateUtils.dateOnly(DateTime.now());
    setState(() {
      _recentDays = days;
      _end = today;
      _start = DateTime(today.year, today.month, today.day - days + 1);
    });
  }

  Future<void> _chooseRange() async {
    final owner = ref.read(userIdentityProvider).userId;
    final chosen = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200, 12, 31),
      initialDateRange: DateTimeRange(start: _start, end: _end),
      helpText: '내보낼 기간 선택',
      saveText: '기간 적용',
      cancelText: '취소',
    );
    if (!mounted ||
        chosen == null ||
        owner != ref.read(userIdentityProvider).userId) {
      return;
    }
    final start = chosen.start, end = chosen.end;
    final days = DateTime.utc(end.year, end.month, end.day)
        .difference(DateTime.utc(start.year, start.month, start.day))
        .inDays;
    if (days >= 366) {
      _notice('한 번에 최대 366일까지 선택할 수 있어요.');
      return;
    }
    setState(() {
      _start = start;
      _end = end;
      _recentDays = null;
    });
  }

  void _notice(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _perform(
      WorkoutExport document, String owner, BuildContext anchor,
      {required bool primary}) async {
    final query = _query;
    if (_busy ||
        owner != ref.read(userIdentityProvider).userId ||
        !identical(
            ref.read(_workoutExportProvider(query)).asData?.value, document)) {
      return;
    }
    final box = anchor.findRenderObject();
    final origin = box is RenderBox && box.hasSize && !box.size.isEmpty
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    final share = ref.read(activityShareServiceProvider);
    setState(() => _busy = true);
    String? message;
    try {
      if (_isDay) {
        final text =
            document.dayText(sets: _detailed, includeWeight: _includeWeight);
        if (primary) {
          await Clipboard.setData(ClipboardData(text: text));
          message = '운동 기록을 복사했어요.';
        } else {
          message = _shareNotice(await share.shareWorkoutText(
            text,
            title: '${document.start} 운동 기록',
            origin: origin,
          ));
        }
      } else if (primary &&
          !kIsWeb &&
          defaultTargetPlatform == TargetPlatform.android) {
        if (await share.saveWorkoutCsv(document.csv)) {
          message = 'CSV 파일을 저장했어요.';
        }
      } else {
        message = _shareNotice(
            await share.shareWorkoutCsv(document.csv, origin: origin));
      }
    } catch (_) {
      message = '내보내기를 완료하지 못했어요. 다시 시도해 주세요.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted &&
        owner == ref.read(userIdentityProvider).userId &&
        query == _query &&
        message != null) {
      _notice(message);
    }
  }

  String? _shareNotice(ActivityShareOutcome outcome) => switch (outcome) {
        ActivityShareOutcome.opened => '공유할 앱 선택창을 열었어요.',
        ActivityShareOutcome.dismissed => null,
        ActivityShareOutcome.unavailable => '이 기기에서 공유를 시작할 수 없어요.',
      };

  @override
  Widget build(BuildContext context) {
    final owner = ref.watch(userIdentityProvider).userId;
    final result = ref.watch(_workoutExportProvider(_query));
    final document = result.asData?.value;
    final theme = Theme.of(context);
    final startLabel = workoutExportDate(_start);
    return Scaffold(
      appBar: AppBar(title: Text(_isDay ? '운동 기록 공유' : 'CSV 내보내기')),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              _isDay
                  ? '$startLabel (${workoutExportWeekday(startLabel)})'
                  : '내보낼 기간 선택',
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            if (!_isDay) ...[
              Text('근력·유산소 운동 기록을 CSV 한 장으로 저장하세요.',
                  style: theme.textTheme.bodySmall),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final days in [7, 30])
                  ChoiceChip(
                    label: Text('최근 $days일'),
                    selected: _recentDays == days,
                    onSelected: _busy ? null : (_) => _recent(days),
                  ),
                OutlinedButton(
                    onPressed: _busy ? null : _chooseRange,
                    child: const Text('직접 선택')),
              ]),
              const SizedBox(height: 10),
              Text('$startLabel ~ ${workoutExportDate(_end)}',
                  style: theme.textTheme.titleSmall),
            ] else
              Wrap(spacing: 8, runSpacing: 6, children: [
                ChoiceChip(
                  label: const Text('핵심 요약'),
                  selected: !_detailed,
                  onSelected:
                      _busy ? null : (_) => setState(() => _detailed = false),
                ),
                ChoiceChip(
                  label: const Text('세트별 기록'),
                  selected: _detailed,
                  onSelected:
                      _busy ? null : (_) => setState(() => _detailed = true),
                ),
              ]),
            const SizedBox(height: 16),
            result.when(
              skipLoadingOnReload: false,
              skipLoadingOnRefresh: false,
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (_, __) => OutlinedButton(
                onPressed: () => ref.invalidate(_workoutExportProvider(_query)),
                child: const Text('기록을 불러오지 못했어요. 다시 시도'),
              ),
              data: (data) => data.rows.isEmpty
                  ? Text(_isDay
                      ? '이 날짜에 완료한 운동 기록이 없어요.'
                      : '선택한 기간에 완료한 운동 기록이 없어요.')
                  : _isDay
                      ? _dayPreview(data)
                      : _csvPreview(data),
            ),
            const SizedBox(height: 12),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('포함할 정보'),
              children: [
                if (_isDay)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('세트 중량'),
                    value: _includeWeight,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() => _includeWeight = value),
                  ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('계정 미지정 기기 기록'),
                  subtitle: const Text('이 기기에 남은 이전 근력 기록을 포함해요.'),
                  value: _deviceRecords,
                  onChanged: _busy
                      ? null
                      : (value) => setState(() => _deviceRecords = value),
                ),
              ],
            ),
          ],
        ),
      ),
      bottomNavigationBar: Material(
        color: theme.colorScheme.surface,
        child: SafeArea(
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          top: false,
          child: LayoutBuilder(builder: (context, constraints) {
            final ready =
                !_busy && document != null && document.rows.isNotEmpty;
            final buttons = [
              Builder(
                  builder: (context) => FilledButton(
                        onPressed: ready
                            ? () => _perform(document, owner, context,
                                primary: true)
                            : null,
                        child: Text(_isDay
                            ? (_detailed ? '세트 기록 복사' : '요약 복사')
                            : 'CSV 저장'),
                      )),
              Builder(
                  builder: (context) => OutlinedButton(
                        onPressed: ready
                            ? () => _perform(document, owner, context,
                                primary: false)
                            : null,
                        child: Text(_isDay ? '텍스트 공유' : 'CSV 공유'),
                      )),
            ];
            if (constraints.maxWidth < 305 ||
                MediaQuery.textScalerOf(context).scale(1) > 1.4) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  buttons.first,
                  const SizedBox(height: 6),
                  buttons.last
                ],
              );
            }
            return Row(children: [
              Expanded(child: buttons.first),
              const SizedBox(width: 8),
              Expanded(child: buttons.last),
            ]);
          }),
        ),
      ),
    );
  }

  Widget _dayPreview(WorkoutExport data) => Card(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListTile(
            title: const Text('공유할 운동 기록'),
            subtitle: Text(
                '근력 ${data.strengthSets}세트 · 유산소 ${data.cardioRecords}건'
                '${data.cardioMinutes > 0 ? ' · ${workoutExportDuration(data.cardioMinutes)}' : ''}'),
          ),
          const Divider(),
          for (final group in data.strengthByExercise.entries)
            ListTile(
              title: Text(group.key),
              subtitle: Text([
                data.strengthSummary(group.value,
                    includeWeight: _includeWeight),
                if (_detailed)
                  for (final row in group.value)
                    row.setDetail(includeWeight: _includeWeight),
              ].join('\n')),
            ),
          for (final row in data.rows.where((row) => row.isCardio))
            ListTile(
              title: Text(row.name),
              subtitle: Text(row.performance(includeWeight: false)),
            ),
          if (data.deviceRecordCount > 0)
            ListTile(
                title: Text('계정 미지정 기기 기록 ${data.deviceRecordCount}세트 포함')),
        ]),
      );

  Widget _csvPreview(WorkoutExport data) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
              alignment: WrapAlignment.spaceAround,
              spacing: 12,
              runSpacing: 6,
              children: [
                _metric('기록한 날', '${data.days}일'),
                _metric('근력', '${data.strengthSets}세트'),
                _metric('유산소', '${data.cardioRecords}건'),
              ]),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ListTile(
            leading: const Icon(Icons.table_view_outlined),
            title: Text('workouts_${data.start}_${data.end}.csv'),
            subtitle: const Text('실제 운동 기록 · 파일 1개'),
          ),
          ExpansionTile(
            title: const Text('파일 내용 미리보기'),
            children: [
              for (final row in data.rows.take(5))
                ListTile(
                  title: Text(row.name),
                  subtitle: Text(
                      '${row.date} (${workoutExportWeekday(row.date)}) · ${row.performance(includeWeight: true)}'),
                ),
              if (data.rows.length > 5)
                const ListTile(title: Text('파일에는 선택한 기간의 전체 기록이 들어갑니다.')),
            ],
          ),
        ]),
      ),
    ]);
  }

  Widget _metric(String label, String count) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          Text(count, style: Theme.of(context).textTheme.titleMedium),
        ],
      );
}
