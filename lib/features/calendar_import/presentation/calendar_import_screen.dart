import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/providers/repository_providers.dart';
import '../../../core/presentation/app_card.dart';
import '../../../core/workout_provider.dart';
import '../../calendar/application/calendar_providers.dart';
import '../../nutrition/application/nutrition_providers.dart';
import '../../workout_review/application/session_review_providers.dart';
import '../../routine/data/routine_repository.dart';
import '../../routine/domain/exercise.dart';
import '../application/calendar_import_providers.dart';
import '../data/device_calendar_repository.dart';
import '../domain/calendar_catalog_matcher.dart';
import '../domain/calendar_event_parser.dart';
import '../domain/device_calendar.dart';
import 'calendar_draft_editor.dart';
import 'calendar_exercise_labels.dart';

class CalendarImportScreen extends ConsumerStatefulWidget {
  const CalendarImportScreen({super.key});
  @override
  ConsumerState<CalendarImportScreen> createState() =>
      _CalendarImportScreenState();
}

class _CalendarImportScreenState extends ConsumerState<CalendarImportScreen> {
  List<DeviceCalendarSource> _sources = [];
  List<DeviceCalendarEvent> _events = [];
  CalendarCatalogMatcher? _matcher;
  final _parsed = <String, ParsedCalendarEvent>{};
  final _edits = <String, String>{};
  final _resolved = <String, Exercise>{};
  final _excluded = <String>{}, _selected = <String>{}, _expanded = <String>{};
  final _history = <String>{}, _planAsPerformed = <String>{};
  final _expected = <String, String?>{}, _blocked = <String, String>{};
  final _existingCounts = <String, int>{};
  String? _sourceId, _error;
  late String _owner;
  late DateTime _start, _endExclusive;
  bool _customRange = false;
  bool _permission = false, _busy = true, _saving = false;
  bool _reviewing = false;
  bool _editingSource = false;
  int _generation = 0;

  DateTime get _today =>
      DateUtils.dateOnly(ref.read(diaryClockProvider)().toLocal());

  void _useDefaultRange() {
    _customRange = false;
    _start = _today;
    _endExclusive = DateTime(_start.year, _start.month, _start.day + 30);
  }

  @override
  void initState() {
    super.initState();
    _owner = ref.read(userIdentityProvider).userId;
    _useDefaultRange();
    ref.listenManual(userIdentityProvider.select((identity) => identity.userId),
        (_, next) {
      if (next == _owner || !mounted) return;
      _owner = next;
      _useDefaultRange();
      _generation++;
      _saving = false;
      _clearEvents();
      _sources = [];
      _sourceId = null;
      _editingSource = false;
      _initialise();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _initialise());
  }

  bool _current(int generation, String owner) =>
      mounted &&
      generation == _generation &&
      owner == _owner &&
      ref.read(userIdentityProvider).userId == owner;

  void _clearEvents() {
    _reviewing = false;
    _events = [];
    _matcher = null;
    _parsed.clear();
    _edits.clear();
    _resolved.clear();
    _excluded.clear();
    _selected.clear();
    _expanded.clear();
    _history.clear();
    _planAsPerformed.clear();
    _expected.clear();
    _blocked.clear();
    _existingCounts.clear();
  }

  String _errorMessage(Object error) {
    if (error is DeviceCalendarException) {
      return switch (error.code) {
        DeviceCalendarErrorCode.permissionDenied =>
          '캘린더 읽기 권한이 필요합니다. 권한을 허용한 뒤 다시 연결해 주세요.',
        DeviceCalendarErrorCode.unsupported =>
          '삼성·구글 캘린더 가져오기는 Android 휴대폰에서 사용할 수 있습니다.',
        DeviceCalendarErrorCode.tooManyEvents => '일정이 많습니다. 가져올 기간을 줄여 주세요.',
        DeviceCalendarErrorCode.sourceUnavailable =>
          '선택한 캘린더를 찾을 수 없습니다. 목록을 새로 불러와 주세요.',
        _ => '캘린더를 읽지 못했습니다. 동기화 상태와 권한을 확인한 뒤 다시 시도해 주세요.',
      };
    }
    return error is StateError
        ? error.message.toString()
        : '가져오지 못했습니다. 내용을 확인하고 다시 시도해 주세요.';
  }

  Future<void> _initialise({bool request = false}) async {
    if (!mounted) return;
    final generation = ++_generation, owner = _owner;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = ref.read(deviceCalendarRepositoryProvider);
      final allowed =
          request ? await repo.requestPermission() : await repo.hasPermission();
      if (!_current(generation, owner)) return;
      final sources =
          allowed ? await repo.listCalendars() : <DeviceCalendarSource>[];
      if (!_current(generation, owner)) return;
      setState(() {
        _permission = allowed;
        _sources = sources;
        if (_sourceId != null && !sources.any((s) => s.id == _sourceId)) {
          _sourceId = null;
          _clearEvents();
        }
        if (!allowed && request) {
          _error = '캘린더 읽기 권한이 필요합니다. 다시 허용하거나 앱 설정에서 변경해 주세요.';
        }
      });
    } catch (error) {
      if (_current(generation, owner)) {
        setState(() {
          _error = _errorMessage(error);
          if (error is DeviceCalendarException &&
              error.code == DeviceCalendarErrorCode.permissionDenied) {
            _permission = false;
            _clearEvents();
          }
        });
      }
    } finally {
      if (_current(generation, owner)) setState(() => _busy = false);
    }
  }

  Future<void> _openSettings() async {
    try {
      await ref.read(deviceCalendarRepositoryProvider).openSettings();
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    }
  }

  List<Exercise> _decodePlan(String? value) => value == null
      ? []
      : (jsonDecode(value) as List)
          .map(
              (row) => Exercise.fromJson(Map<String, dynamic>.from(row as Map)))
          .toList();

  Future<void> _fetch() async {
    final source = _sourceId;
    if (source == null) return;
    final generation = ++_generation, owner = _owner;
    setState(() {
      if (!_customRange) _useDefaultRange();
      _busy = true;
      _error = null;
      _clearEvents();
    });
    try {
      final first = nutritionDateKey(_start);
      final end = nutritionDateKey(_endExclusive);
      final results = await ref
          .read(deviceCalendarRepositoryProvider)
          .listEvents(
              calendarId: source, start: _start, endExclusive: _endExclusive);
      if (!_current(generation, owner)) return;
      // Android returns overlapping events. Import only dates on which a
      // workout starts, using the original calendar date for all-day events.
      final events = results.where((event) {
        final day = event.dateKey;
        return day.compareTo(first) >= 0 && day.compareTo(end) < 0;
      }).toList();
      final matcher = await ref.read(calendarCatalogMatcherProvider.future);
      if (!_current(generation, owner)) return;
      await ref.read(workoutProvider.notifier).ready;
      final repo = ref.read(routineRepositoryProvider);
      final expected = <String, String?>{},
          blocked = <String, String>{},
          counts = <String, int>{};
      for (final date in events.map((e) => e.dateKey).toSet()) {
        final json = await repo.getDayPlanJson(owner, date);
        expected[date] = json;
        final plan = _decodePlan(json);
        counts[date] = plan.length;
        if (await repo.hasCommittedWorkoutOnDate(owner, date)) {
          blocked[date] = '완료한 운동이 있어 계획을 바꿀 수 없습니다.';
        } else if (plan.any((e) =>
            e.setStatus.contains(true) ||
            e.setFailed.contains(true) ||
            e.setRpe.any((v) => v != null) ||
            e.setActualReps.any((v) => v != null))) {
          blocked[date] = '기록 중인 운동이 있어 바꿀 수 없습니다.';
        }
      }
      if (!_current(generation, owner)) return;
      final parser = CalendarEventParser(matcher);
      final today = nutritionDateKey(_today);
      setState(() {
        _matcher = matcher;
        _events = events;
        for (final event in events) {
          final parsed = parser.parse(
              title: event.title,
              description: event.description,
              sourceId: event.sourceKey);
          _parsed[event.sourceKey] = parsed;
          if (parsed.performedDrafts.isNotEmpty &&
              event.dateKey.compareTo(today) <= 0) {
            _history.add(event.sourceKey);
          }
        }
        _expected.addAll(expected);
        _blocked.addAll(blocked);
        _existingCounts.addAll(counts);
      });
    } catch (error) {
      if (_current(generation, owner)) {
        setState(() => _error = _errorMessage(error));
      }
    } finally {
      if (_current(generation, owner)) setState(() => _busy = false);
    }
  }

  List<CalendarExerciseDraft> _drafts(DeviceCalendarEvent event) {
    final parsed = _parsed[event.sourceKey]!;
    return _history.contains(event.sourceKey) &&
            parsed.performedDrafts.isNotEmpty
        ? parsed.performedDrafts
        : parsed.planDrafts;
  }

  Map<String, List<DeviceCalendarEvent>> _eventsByDay(
      Iterable<DeviceCalendarEvent> events) {
    final ordered = events.toList()
      ..sort((a, b) {
        final dateOrder = a.dateKey.compareTo(b.dateKey);
        return dateOrder != 0 ? dateOrder : a.start.compareTo(b.start);
      });
    final days = <String, List<DeviceCalendarEvent>>{};
    for (final event in ordered) {
      days.putIfAbsent(event.dateKey, () => []).add(event);
    }
    return days;
  }

  String _weekDay(String dateKey) {
    const names = ['월', '화', '수', '목', '금', '토', '일'];
    return names[DateTime.parse(dateKey).weekday - 1];
  }

  String _eventTitle(DeviceCalendarEvent event) =>
      event.title.isEmpty ? '제목 없는 일정' : event.title;

  String _sourceLabel(DeviceCalendarSource source) {
    final account = source.accountName?.trim() ?? '';
    return account.isEmpty ? source.name : '${source.name} · $account';
  }

  bool _hasActual(Exercise exercise) =>
      List.generate(exercise.sets, (i) => i).every((i) =>
          (exercise.setStatus[i] || exercise.setFailed[i]) &&
          exercise.setActualReps[i] != null);

  bool _variableTarget(Exercise exercise) {
    final metadata = exercise.calendarDetails;
    return metadata != null &&
        (metadata.amrap.any((v) => v) ||
            metadata.repMax.asMap().entries.any((entry) =>
                entry.value != null &&
                entry.key < exercise.setReps.length &&
                entry.value != exercise.setReps[entry.key]));
  }

  Exercise? _value(CalendarExerciseDraft draft) {
    final value =
        _resolved[draft.id] ?? (draft.needsReview ? null : draft.exercise);
    if (value == null) return null;
    final details = value.calendarDetails;
    if (details != null &&
        _history.contains(details.sourceKey) &&
        (details.section == 'performed' || _variableTarget(value)) &&
        !_hasActual(value)) {
      return null;
    }
    return value;
  }

  Future<void> _pickRange() async {
    final owner = _owner, today = _today;
    final range = await showDateRangePicker(
        context: context,
        currentDate: today,
        firstDate: DateTime(today.year - 10),
        lastDate: DateTime(today.year + 1, today.month, today.day),
        initialDateRange: DateTimeRange(
            start: _start,
            end: DateTime(_endExclusive.year, _endExclusive.month,
                _endExclusive.day - 1)),
        helpText: '가져올 일정 기간 (최대 93일)',
        saveText: '선택',
        cancelText: '취소');
    if (!mounted || owner != _owner || range == null) return;
    final days = DateTime.utc(range.end.year, range.end.month, range.end.day)
            .difference(DateTime.utc(
                range.start.year, range.start.month, range.start.day))
            .inDays +
        1;
    if (days > 93) {
      setState(() => _error = '한 번에 최대 93일까지 선택할 수 있습니다.');
      return;
    }
    setState(() {
      _customRange = true;
      _start = range.start;
      _endExclusive =
          DateTime(range.end.year, range.end.month, range.end.day + 1);
    });
    if (_sourceId != null) await _fetch();
  }

  Future<void> _edit(DeviceCalendarEvent event) async {
    final owner = _owner, generation = _generation;
    final text = await showDialog<String>(
        context: context,
        builder: (_) => _DescriptionEditor(
            text: _edits[event.sourceKey] ?? event.description));
    if (!_current(generation, owner) || text == null || _matcher == null) {
      return;
    }
    final previous = _parsed[event.sourceKey]!;
    final ids = [...previous.planDrafts, ...previous.performedDrafts]
        .map((d) => d.id)
        .toSet();
    setState(() {
      _edits[event.sourceKey] = text;
      _resolved.removeWhere((id, _) => ids.contains(id));
      _excluded.removeAll(ids);
      _parsed[event.sourceKey] = CalendarEventParser(_matcher!).parse(
          title: event.title, description: text, sourceId: event.sourceKey);
      _error = null;
    });
  }

  Future<void> _resolve(CalendarExerciseDraft draft,
      {bool asCompleted = false}) async {
    if (_matcher == null) return;
    final owner = _owner, generation = _generation;
    final result = await showDialog<Exercise>(
        context: context,
        builder: (_) => CalendarDraftEditor(
            draft: draft,
            matcher: _matcher!,
            current: _resolved[draft.id],
            requireActuals: asCompleted));
    if (result == null || !_current(generation, owner)) return;
    final normalized = CalendarCatalogMatcher.normalize(draft.rawName),
        details = result.calendarDetails;
    setState(() {
      _resolved[draft.id] = result;
      _excluded.remove(draft.id);
      _error = null;
      if (details?.catalogId != null) {
        for (final parsed in _parsed.values) {
          for (final other in [
            ...parsed.planDrafts,
            ...parsed.performedDrafts
          ]) {
            if (other.id == draft.id ||
                _resolved.containsKey(other.id) ||
                CalendarCatalogMatcher.normalize(other.rawName) != normalized) {
              continue;
            }
            for (final candidate in other.candidates) {
              if (candidate.entry.catalogId == details!.catalogId &&
                  candidate.entry.isCardio == details.catalogIsCardio) {
                final value = other.resolve(catalog: candidate.entry);
                if (value != null) _resolved[other.id] = value;
              }
            }
          }
        }
      }
    });
    if (details?.catalogId == null) return;
    try {
      await ref.read(calendarAliasRepositoryProvider).remember(
          owner, draft.rawName,
          catalogId: details!.catalogId!, isCardio: details.catalogIsCardio);
      if (_current(generation, owner)) {
        ref.invalidate(calendarCatalogMatcherProvider);
      }
    } catch (_) {
      /* Optional preference storage cannot discard this confirmation. */
    }
  }

  Exercise _linkPlan(Exercise actual, ParsedCalendarEvent parsed) {
    final details = actual.calendarDetails;
    if (details == null) return actual;
    bool same(CalendarExerciseDraft draft) {
      final candidate = _resolved[draft.id] ?? draft.exercise;
      final metadata = candidate?.calendarDetails;
      return (details.catalogId != null &&
              details.catalogId == metadata?.catalogId &&
              details.catalogIsCardio == metadata?.catalogIsCardio) ||
          CalendarCatalogMatcher.normalize(details.rawName) ==
              CalendarCatalogMatcher.normalize(draft.rawName);
    }

    final plans = parsed.planDrafts.where(same).toList();
    final actuals = parsed.performedDrafts.where(same).toList();
    final ordinal = actuals.indexWhere((draft) => draft.id == actual.id);
    if (plans.isEmpty ||
        (plans.length > 1 && (ordinal < 0 || ordinal >= plans.length))) {
      return actual;
    }
    if (plans.length == 1 && ordinal > 0) return actual;
    final draft = plans[plans.length == 1 ? 0 : ordinal];
    final plan = _resolved[draft.id] ?? draft.exercise;
    if (plan == null) return actual;
    final pd = plan.calendarDetails;
    final targets = plan.sets == actual.sets ? plan.setReps : actual.setReps;
    return actual.copyWith(
      reps: targets.first,
      setReps: targets,
      setFailed: [
        for (var i = 0; i < actual.sets; i++)
          actual.setFailed[i] ||
              (actual.setActualReps[i] != null &&
                  actual.setActualReps[i]! < targets[i])
      ],
      calendarDetails: details.copyWith(
          plannedWeights: plan.setWeights,
          cycleWeek: pd?.cycleWeek,
          repMax: pd?.repMax,
          amrap: pd?.amrap,
          minWeights: pd?.minWeights,
          maxWeights: pd?.maxWeights,
          perHand: details.perHand || pd?.perHand == true),
    );
  }

  Exercise _performed(Exercise exercise, ParsedCalendarEvent parsed) {
    final linked = _linkPlan(exercise, parsed);
    if (_hasActual(linked)) {
      return linked;
    }
    if (linked.calendarDetails?.section == 'performed' ||
        _variableTarget(linked)) {
      throw StateError('범위나 최대 반복 표시는 실제 수행 횟수가 아닙니다. 각 세트의 실제 값을 확인해 주세요.');
    }
    return linked.copyWith(
        setStatus: List.filled(linked.sets, true),
        setActualReps: [...linked.setReps],
        calendarDetails:
            linked.calendarDetails?.copyWith(section: 'performed'));
  }

  String _sourcePrefix(String key) {
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash +
              (hash << 1) +
              (hash << 4) +
              (hash << 7) +
              (hash << 8) +
              (hash << 24)) &
          0xffffffff;
    }
    return 'calendar_import_${hash.toRadixString(16).padLeft(8, '0')}_';
  }

  Future<void> _import() async {
    if (_saving || _busy || _selected.isEmpty) return;
    final owner = _owner, generation = _generation;
    final selected = _events
        .where((e) => _selected.contains(e.sourceKey))
        .toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    final planned = <String, List<Exercise>>{},
        completed = <String, List<Exercise>>{};
    final sourcesByDate = <String, Set<String>>{};
    final today = nutritionDateKey(_today);
    String? problem;
    for (final event in selected) {
      final parsed = _parsed[event.sourceKey]!,
          history = _history.contains(event.sourceKey);
      final drafts =
          _drafts(event).where((d) => !_excluded.contains(d.id)).toList();
      if (parsed.fatalError != null) {
        problem = parsed.fatalError;
        break;
      }
      if (drafts.isEmpty) {
        problem = '${event.title}: 가져올 운동이 없습니다. 내용을 확인하거나 선택을 해제해 주세요.';
        break;
      }
      if (drafts.any((d) => _value(d) == null)) {
        problem = '확인이 필요한 운동이 있습니다. 해당 카드에서 운동을 선택하거나 이번 가져오기에서 제외해 주세요.';
        break;
      }
      if (drafts.fold<int>(0, (sum, d) => sum + _value(d)!.sets) > 200) {
        problem = '한 일정에서 최대 200세트까지 가져올 수 있습니다. 일부 항목을 제외해 주세요.';
        break;
      }
      if (history &&
          parsed.performedDrafts.isEmpty &&
          !_planAsPerformed.contains(event.sourceKey) &&
          drafts.any((draft) => !_hasActual(_value(draft)!))) {
        problem = '실제 수행값이 없는 일정입니다. 계획값을 실제 기록으로 사용할지 확인해 주세요.';
        break;
      }
      if (history && event.dateKey.compareTo(today) > 0) {
        problem = '미래 날짜는 완료 기록으로 가져올 수 없습니다. 운동계획으로 선택해 주세요.';
        break;
      }
      if (!history && _blocked.containsKey(event.dateKey)) {
        problem = _blocked[event.dateKey];
        break;
      }
      final target = history ? completed : planned;
      target.putIfAbsent(event.dateKey, () => []).addAll(drafts.map((d) {
        final exercise = _value(d)!;
        return history ? _performed(exercise, parsed) : exercise;
      }));
      sourcesByDate.putIfAbsent(event.dateKey, () => {}).add(event.sourceKey);
    }
    if (planned.keys.any(completed.containsKey)) {
      problem = '같은 날짜의 운동은 계획 또는 완료 기록 중 한 방식으로 선택해 주세요.';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    for (final date in {...planned.keys, ...completed.keys}) {
      final sources = sourcesByDate[date]!,
          prefixes = sourcesByDate[date]!.map(_sourcePrefix).toList();
      final retained = _decodePlan(_expected[date])
          .where((e) =>
              !sources.contains(e.calendarDetails?.sourceKey) &&
              !prefixes.any(e.id.startsWith))
          .toList();
      if (planned.containsKey(date)) {
        planned[date] = [...retained, ...planned[date]!];
      } else {
        completed[date] = [...retained, ...completed[date]!];
      }
    }
    final dates = {...planned.keys, ...completed.keys};
    final versions = {for (final date in dates) date: _expected[date]};
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final replaces = planned.keys
          .where((d) =>
              (_existingCounts[d] ?? 0) > 0 &&
              jsonEncode(planned[d]!.map((e) => e.toJson()).toList()) !=
                  jsonEncode(_decodePlan(_expected[d])
                      .map((e) => e.toJson())
                      .toList()))
          .length;
      if (replaces > 0) {
        final accept = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
                    title: const Text('가져온 운동 계획을 반영할까요?'),
                    content: Text(
                        '$replaces일의 미시작 계획에 반영합니다. 선택하지 않은 운동과 기존 기록은 유지합니다.'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('취소')),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('가져오기'))
                    ]));
        if (accept != true) return;
      }
      if (!_current(generation, owner)) return;
      final saveDate = nutritionDateKey(_today);
      if (!_customRange && dates.any((d) => d.compareTo(saveDate) < 0)) {
        setState(() => _error = '날짜가 바뀌었습니다. 일정을 새로고침하거나 이전 날짜를 직접 선택해 주세요.');
        return;
      }
      final count = await ref
          .read(workoutProvider.notifier)
          .importCalendarWorkouts(planned, completed, expectedPlans: versions);
      if (!mounted || !_current(generation, owner)) return;
      // Already committed dates in a successful import are unchanged replays.
      if (count > 0 &&
          completed.keys.any((date) => !_blocked.containsKey(date))) {
        ref.read(nutritionRevisionProvider.notifier).state++;
        ref.read(sessionReviewRevisionProvider.notifier).state++;
      }
      ref.invalidate(calendarDayProvider);
      ref.invalidate(calendarImportedDatesProvider);
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(SnackBar(
            content: Text(count == 0
                ? '이미 같은 내용으로 가져온 일정입니다.'
                : '$count일의 운동을 가져왔습니다.')));
      await _fetch();
    } catch (error) {
      if (_current(generation, owner)) {
        setState(() => _error = _errorMessage(error));
      }
    } finally {
      if (mounted && owner == _owner) setState(() => _saving = false);
    }
  }

  String _plannedWeightLabel(Exercise exercise) {
    final details = exercise.calendarDetails!;
    return List.generate(details.plannedWeights.length, (i) {
      final min = i < details.minWeights.length ? details.minWeights[i] : null;
      final max = i < details.maxWeights.length ? details.maxWeights[i] : null;
      if (min != null && max != null) return '$min~${max}kg';
      final value = details.plannedWeights[i];
      return value == null || value == 0
          ? exercise.isBodyweight
              ? '맨몸'
              : '중량 미입력'
          : '${value}kg';
    }).join(' / ');
  }

  Widget _draftCard(
      DeviceCalendarEvent event, CalendarExerciseDraft draft, bool enabled) {
    final excluded = _excluded.contains(draft.id), value = _value(draft);
    final shown = value ?? draft.exercise;
    final preview = shown == null
        ? null
        : _history.contains(event.sourceKey)
            ? _linkPlan(shown, _parsed[event.sourceKey]!)
            : shown;
    final needsReview = value == null && !excluded;
    return AppCard(
      key: ValueKey('draft-${draft.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      title: preview?.name ?? draft.rawName,
      trailing: AppStatusChip(
          excluded
              ? '이번 가져오기에서 제외'
              : needsReview
                  ? '확인 필요'
                  : preview?.setFailed.contains(true) == true
                      ? '실패 기록 포함'
                      : '가져올 운동',
          tone: needsReview || preview?.setFailed.contains(true) == true
              ? AppStatusTone.warning
              : AppStatusTone.neutral),
      footer: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          TextButton(
              onPressed: enabled
                  ? () => _resolve(draft,
                      asCompleted: _history.contains(event.sourceKey))
                  : null,
              child: Text(needsReview ? '운동 확인' : '운동 수정')),
          FilterChip(
              label: const Text('제외'),
              selected: excluded,
              onSelected: enabled
                  ? (value) => setState(() {
                        value
                            ? _excluded.add(draft.id)
                            : _excluded.remove(draft.id);
                      })
                  : null),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (preview != null)
            CalendarExerciseNumbers(exercise: preview)
          else
            const Text('세트와 수행 수치를 확인해 주세요.'),
          if (preview?.calendarDetails?.isScheduledDeload == true) ...[
            const SizedBox(height: 12),
            const AppStatusChip('캘린더에 정해진 디로드', tone: AppStatusTone.warning),
          ],
          if (needsReview) ...[
            const SizedBox(height: 12),
            for (final issue in draft.problems)
              Text(issue,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (_history.contains(event.sourceKey) &&
                preview != null &&
                !_hasActual(preview))
              const Text('실제 수행값을 확인해 주세요.'),
          ],
          const SizedBox(height: 12),
          ExpansionTile(
            key: ValueKey('draft-details-${draft.id}'),
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: const Text('상세'),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('원문', style: Theme.of(context).textTheme.bodySmall),
                  Text(draft.rawText),
                  if (preview != null) ...[
                    const SizedBox(height: 12),
                    for (var i = 0; i < preview.sets; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(calendarSetLabel(preview, i)),
                      ),
                  ],
                  if (!needsReview)
                    for (final issue in draft.problems) Text(issue),
                  if (_history.contains(event.sourceKey) &&
                      preview?.calendarDetails?.plannedWeights.isNotEmpty ==
                          true)
                    Text(
                        '원래 계획 ${preview!.calendarDetails!.plannedWeights.length}세트 · ${_plannedWeightLabel(preview)}'),
                  if (preview?.calendarDetails?.isScheduledDeload == true)
                    const Text('가져온 중량을 유지합니다.'),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _eventCard(DeviceCalendarEvent event, {bool review = false}) {
    final parsed = _parsed[event.sourceKey]!, enabled = !_busy && !_saving;
    final history = _history.contains(event.sourceKey), drafts = _drafts(event);
    final tileKey = review ? 'review-${event.sourceKey}' : event.sourceKey;
    final included = drafts.where((d) => !_excluded.contains(d.id)).length;
    final pending = drafts
        .where((d) => !_excluded.contains(d.id) && _value(d) == null)
        .length;
    final colors = Theme.of(context).colorScheme;
    final selected = _selected.contains(event.sourceKey);
    final time = event.allDay ? '종일' : DateFormat('HH:mm').format(event.start);
    final settings = <String>[
      if (review) ...[
        if (!history && _blocked.containsKey(event.dateKey))
          _blocked[event.dateKey]!
        else if (!history && (_existingCounts[event.dateKey] ?? 0) > 0)
          '기존 계획에 반영',
      ] else ...[
        time,
        '$included종목',
        if (pending > 0) '$pending종목 확인 필요',
      ],
    ];
    return Card(
        color: !review && selected ? colors.primaryContainer : null,
        margin: const EdgeInsets.only(bottom: 6),
        child: ExpansionTile(
          shape: const Border(),
          collapsedShape: const Border(),
          tilePadding: EdgeInsets.symmetric(horizontal: review ? 12 : 4),
          childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          minTileHeight: 56,
          key: ValueKey(tileKey),
          initiallyExpanded: _expanded.contains(tileKey),
          leading: review
              ? null
              : Checkbox(
                  semanticLabel: '${_eventTitle(event)} 선택',
                  value: selected,
                  onChanged: enabled
                      ? (value) => setState(() {
                            value == true
                                ? _selected.add(event.sourceKey)
                                : _selected.remove(event.sourceKey);
                            _error = null;
                          })
                      : null),
          title: Text(_eventTitle(event),
              style: Theme.of(context).textTheme.titleSmall),
          subtitle: review
              ? Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      AppStatusChip(history ? '완료 기록' : '운동계획',
                          tone: history
                              ? AppStatusTone.success
                              : AppStatusTone.neutral),
                      if (settings.isNotEmpty) Text(settings.join(' · ')),
                    ],
                  ),
                )
              : Text(settings.join(' · ')),
          onExpansionChanged: (open) => setState(() {
            open ? _expanded.add(tileKey) : _expanded.remove(tileKey);
          }),
          children: [
            if (_expanded.contains(tileKey))
              Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          ChoiceChip(
                              label: const Text('운동계획'),
                              selected: !history,
                              onSelected: enabled
                                  ? (_) => setState(() {
                                        _history.remove(event.sourceKey);
                                        _error = null;
                                      })
                                  : null),
                          ChoiceChip(
                              label: const Text('완료 기록'),
                              selected: history,
                              onSelected: enabled
                                  ? (_) => setState(() {
                                        _history.add(event.sourceKey);
                                        _error = null;
                                      })
                                  : null),
                        ]),
                        if (!history && _blocked.containsKey(event.dateKey))
                          Text(_blocked[event.dateKey]!),
                        if (history && parsed.performedDrafts.isEmpty)
                          CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('계획값을 실제 수행한 기록으로 확인합니다.'),
                              subtitle:
                                  const Text('완료 표시만으로 실제 수행값을 추정하지 않아요.'),
                              value: _planAsPerformed.contains(event.sourceKey),
                              onChanged: enabled
                                  ? (value) => setState(() {
                                        value == true
                                            ? _planAsPerformed
                                                .add(event.sourceKey)
                                            : _planAsPerformed
                                                .remove(event.sourceKey);
                                      })
                                  : null),
                        if (parsed.reportedFatigue != null)
                          Text('일정에 기록한 피로도: ${parsed.reportedFatigue}/100'),
                        if (parsed.fatalError != null)
                          Text(parsed.fatalError!,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error)),
                        if (drafts.isEmpty)
                          const Text('운동을 찾지 못했어요. 원문을 확인하거나 다른 일정을 선택해 주세요.'),
                        const SizedBox(height: 12),
                        for (final draft in drafts)
                          _draftCard(event, draft, enabled),
                        for (final warning in parsed.warnings) Text(warning),
                        if (parsed.notes.isNotEmpty)
                          ExpansionTile(
                              title: Text('운동 외 메모 ${parsed.notes.length}개'),
                              children: [
                                Padding(
                                    padding: const EdgeInsets.all(8),
                                    child: Text(parsed.notes.join('\n')))
                              ]),
                        TextButton(
                            onPressed: enabled ? () => _edit(event) : null,
                            child: const Text('가져올 내용 수정')),
                      ]))
          ],
        ));
  }

  Widget _dayHeading(String day) {
    final shortDate = day.substring(5).replaceFirst('-', '.');
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 5),
      child: Text('$shortDate ${_weekDay(day)}요일',
          style: Theme.of(context).textTheme.titleSmall),
    );
  }

  Widget _selectionDay(String day, List<DeviceCalendarEvent> events) {
    final text = Theme.of(context).textTheme;
    final cards = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [for (final event in events) _eventCard(event)],
    );
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: LayoutBuilder(builder: (context, constraints) {
        if (constraints.maxWidth < 275 ||
            MediaQuery.textScalerOf(context).scale(1) > 1.2) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [_dayHeading(day), cards],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 55,
              child: Padding(
                padding: const EdgeInsets.only(top: 9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(day.substring(5).replaceFirst('-', '.'),
                        style: text.titleSmall),
                    Text(_weekDay(day), style: text.bodySmall),
                  ],
                ),
              ),
            ),
            Expanded(child: cards),
          ],
        );
      }),
    );
  }

  Widget _pendingCard(
      DeviceCalendarEvent event, CalendarExerciseDraft draft, bool enabled) {
    final history = _history.contains(event.sourceKey);
    final caption = draft.requiresCatalogChoice
        ? '운동명 확인'
        : history && (draft.exercise != null || _resolved[draft.id] != null)
            ? '실제 수행값 확인'
            : '세트·반복수 확인';
    final action = draft.requiresCatalogChoice
        ? '운동 선택'
        : caption == '실제 수행값 확인'
            ? '실제값 입력'
            : '운동 확인';
    return Card(
      key: ValueKey('pending-${draft.id}'),
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        title:
            Text(draft.rawName, style: Theme.of(context).textTheme.titleSmall),
        subtitle: Text('${event.dateKey.substring(5).replaceFirst('-', '.')} '
            '${_eventTitle(event)} · $caption'),
        trailing: TextButton(
          onPressed:
              enabled ? () => _resolve(draft, asCompleted: history) : null,
          child: Text(action),
        ),
      ),
    );
  }

  void _backToSelection() {
    if (_saving) return;
    setState(() {
      _reviewing = false;
      _error = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_busy && !_saving;
    final source =
        _sources.where((source) => source.id == _sourceId).firstOrNull;
    final pickStage = _permission && source != null;
    final showSourceSettings = !pickStage || _editingSource;
    final rangeLabel = '${DateFormat('yyyy.MM.dd').format(_start)} ~ '
        '${DateFormat('MM.dd').format(DateTime(_endExclusive.year, _endExclusive.month, _endExclusive.day - 1))}';
    final stage = _reviewing
        ? 3
        : pickStage
            ? 2
            : 1;
    final pending = <(DeviceCalendarEvent, CalendarExerciseDraft)>[];
    final selected = _events.where((e) => _selected.contains(e.sourceKey));
    final plannedDays = <String>{};
    final historyDays = <String>{};
    var excluded = 0;
    for (final event in selected) {
      (_history.contains(event.sourceKey) ? historyDays : plannedDays)
          .add(event.dateKey);
      for (final draft in _drafts(event)) {
        if (_excluded.contains(draft.id)) {
          excluded++;
        } else if (_value(draft) == null) {
          pending.add((event, draft));
        }
      }
    }
    final textTheme = Theme.of(context).textTheme;
    final reviewSummary = [
      if (plannedDays.isNotEmpty) '운동계획 ${plannedDays.length}일',
      if (historyDays.isNotEmpty) '완료 기록 ${historyDays.length}일',
      if (excluded > 0) '$excluded종목 제외',
    ].join(' · ');
    final days = _eventsByDay(_reviewing ? selected : _events);
    return PopScope(
      canPop: !_reviewing && !_saving,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _reviewing) _backToSelection();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: _reviewing
              ? IconButton(
                  icon: const BackButtonIcon(),
                  tooltip: '일정 선택으로 돌아가기',
                  onPressed: _saving ? null : _backToSelection,
                )
              : null,
          title: Text(_reviewing ? '운동 검토·저장' : '삼성·구글 캘린더 가져오기'),
          actions: [
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 14),
              child: Center(
                  child: Semantics(
                label: '$stage단계, 전체 3단계',
                excludeSemantics: true,
                child: Text('$stage / 3', style: textTheme.bodySmall),
              )),
            ),
          ],
        ),
        body: ListView(
            key: ValueKey(_reviewing),
            padding: const EdgeInsets.all(16),
            children: [
              if (_reviewing) ...[
                if (pending.isNotEmpty) ...[
                  Text('확인할 운동 ${pending.length}개',
                      style: textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text('표시된 항목을 확인하면 저장할 수 있어요.', style: textTheme.bodySmall),
                  const SizedBox(height: 8),
                  for (final (event, draft) in pending)
                    _pendingCard(event, draft, enabled),
                  const SizedBox(height: 12),
                ],
                Text('저장할 날짜', style: textTheme.titleMedium),
                for (final day in days.entries) ...[
                  _dayHeading(day.key),
                  for (final event in day.value)
                    _eventCard(event, review: true),
                ],
              ] else ...[
                if (pickStage) ...[
                  Text('가져올 일정 선택', style: textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text('가져올 일정을 체크하고, 제목을 눌러 내용을 확인하세요.',
                      style: textTheme.bodySmall),
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.calendar_month_outlined),
                      title: Text(_sourceLabel(source),
                          style: textTheme.titleSmall),
                      subtitle: Text(rangeLabel),
                      onTap: enabled
                          ? () =>
                              setState(() => _editingSource = !_editingSource)
                          : null,
                      trailing: Icon(_editingSource
                          ? Icons.expand_less
                          : Icons.expand_more),
                    ),
                  ),
                  const SizedBox(height: 8),
                ] else if (!_permission && !_busy) ...[
                  const Text(
                      '제목과 설명에서 운동을 찾아 날짜별 계획이나 완료 기록으로 가져옵니다. 원본 캘린더는 변경하지 않습니다.'),
                  const SizedBox(height: 12),
                ],
                if (!_permission && !_busy)
                  AppCard(
                      title: '캘린더 연결',
                      footer: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            FilledButton(
                                onPressed: enabled
                                    ? () => _initialise(request: true)
                                    : null,
                                child: const Text('캘린더 읽기 허용')),
                            TextButton(
                                onPressed: enabled ? _openSettings : null,
                                child: const Text('앱 권한 설정')),
                          ]),
                      child: const Text('운동 일정을 보려면 캘린더 읽기 권한을 허용해 주세요.')),
                if (_permission && showSourceSettings) ...[
                  DropdownButtonFormField<String>(
                      key: const Key('externalCalendarSource'),
                      initialValue: _sourceId,
                      isExpanded: true,
                      itemHeight: null,
                      decoration: const InputDecoration(labelText: '가져올 캘린더'),
                      items: [
                        for (final source in _sources)
                          DropdownMenuItem(
                              value: source.id,
                              child: Text(_sourceLabel(source),
                                  maxLines: 2, overflow: TextOverflow.ellipsis))
                      ],
                      onChanged: enabled
                          ? (value) {
                              setState(() {
                                _sourceId = value;
                                _editingSource = false;
                              });
                              _fetch();
                            }
                          : null),
                  if (_sources.isEmpty && !_busy)
                    const Text('캘린더가 없습니다. 삼성·구글 계정의 캘린더 동기화를 확인해 주세요.'),
                  Wrap(spacing: 8, children: [
                    TextButton(
                        onPressed: enabled ? _pickRange : null,
                        child: Text(rangeLabel)),
                    TextButton(
                        onPressed: enabled && _sourceId != null ? _fetch : null,
                        child: const Text('일정 새로고침')),
                    TextButton(
                        onPressed: enabled ? _initialise : null,
                        child: const Text('캘린더 목록 새로고침')),
                  ]),
                ],
                if (_error != null)
                  Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(_error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error))),
                if (_busy)
                  const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator())),
                if (_permission &&
                    !_busy &&
                    _sourceId != null &&
                    _events.isEmpty &&
                    _error == null)
                  const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('선택한 기간에 일정이 없습니다. 동기화 상태나 기간을 확인해 주세요.')),
                for (final day in days.entries)
                  _selectionDay(day.key, day.value),
              ],
            ]),
        bottomNavigationBar: SafeArea(
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (_reviewing && _error != null)
                        Semantics(
                            liveRegion: true,
                            child: Text(_error!,
                                style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.error))),
                      if (_selected.isNotEmpty)
                        Text(
                            _reviewing
                                ? reviewSummary
                                : '${_selected.length}개 일정 선택됨',
                            style: textTheme.bodySmall),
                      FilledButton.icon(
                          key: const Key('calendarImportAction'),
                          onPressed: enabled && _selected.isNotEmpty
                              ? () {
                                  if (!_reviewing) {
                                    setState(() {
                                      _reviewing = true;
                                      _error = null;
                                    });
                                  } else if (pending.isNotEmpty) {
                                    final (event, draft) = pending.first;
                                    _resolve(draft,
                                        asCompleted:
                                            _history.contains(event.sourceKey));
                                  } else {
                                    _import();
                                  }
                                }
                              : null,
                          icon: _saving
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2))
                              : Icon(_reviewing && pending.isEmpty
                                  ? Icons.download
                                  : Icons.arrow_forward),
                          label: Text(_saving
                              ? '운동 저장 중'
                              : !_reviewing
                                  ? _selected.isEmpty
                                      ? '선택한 일정 검토'
                                      : '선택한 ${_selected.length}개 일정 검토'
                                  : pending.isNotEmpty
                                      ? '확인할 운동 ${pending.length}개 보기'
                                      : '선택한 ${_selected.length}개 일정 가져오기')),
                    ]))),
      ),
    );
  }
}

class _DescriptionEditor extends StatefulWidget {
  const _DescriptionEditor({required this.text});
  final String text;
  @override
  State<_DescriptionEditor> createState() => _DescriptionEditorState();
}

class _DescriptionEditorState extends State<_DescriptionEditor> {
  late final _controller = TextEditingController(text: widget.text);
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        title: const Text('가져올 운동 내용 수정'),
        content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('이번 가져오기에만 반영합니다. 중량을 생략하면 0kg로 가져옵니다.'),
              TextField(
                  controller: _controller,
                  minLines: 5,
                  maxLines: 12,
                  maxLength: 20000,
                  decoration: const InputDecoration(
                      hintText: '스쿼트 3세트 10회 60kg\n푸쉬업 3세트 12회 맨몸\n걷기 20분')),
            ]))),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.pop(context, _controller.text),
              child: const Text('미리보기'))
        ],
      );
}
