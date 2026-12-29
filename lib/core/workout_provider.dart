import 'dart:async';
import 'dart:convert';
import '../features/running/domain/run_record.dart';
import '../features/running/data/run_store.dart';

import 'package:uuid/uuid.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../features/deload/application/deload_service.dart';
import '../features/routine/domain/exercise.dart';
import '../features/routine/domain/routine_run.dart';
import '../features/routine/application/routine_flexibility.dart';
import '../features/routine/application/workout_service.dart';
import '../features/workout_review/application/session_review_providers.dart';
import '../features/weekly_report/application/workout_progress_providers.dart';
import 'auth/user_identity.dart';
import 'constants/cardio_source.dart';
import 'constants/deload_constants.dart';
import 'constants/workout_constants.dart';
import 'domain/health/workout_timing.dart';
import 'domain/models/deload_recommendation.dart';
import 'providers/repository_providers.dart';

/// A settlement pins the exact account, date and recorded values before any
/// confirmation/context lookup can yield to another screen.
class WorkoutSettlement {
  final String userId;
  final String sessionId;
  final String date;
  final List<Exercise> exercises;
  final bool isDeloadSession;
  final WorkoutTiming? timing;

  WorkoutSettlement._(this.userId, this.sessionId, this.date,
      List<Exercise> exercises, this.isDeloadSession,
      {this.timing})
      : exercises = List.unmodifiable([
          for (final ex in exercises)
            ex.copyWith(
              setStatus: List.unmodifiable(ex.setStatus),
              setRpe: List.unmodifiable(ex.setRpe),
              setWeights: List.unmodifiable(ex.setWeights),
              setReps: List.unmodifiable(ex.setReps),
              setFailed: List.unmodifiable(ex.setFailed),
              setActualReps: List.unmodifiable(ex.setActualReps),
            ),
        ]);
}

class WorkoutNotifier extends StateNotifier<List<Exercise>> {
  final WorkoutService _service;
  final DeloadService _deloadService;
  final String _userId;
  final DateTime Function() _now;
  final void Function()? _onHistorySaved;

  WorkoutNotifier(this._service, this._deloadService, UserIdentity userIdentity,
      {DateTime Function()? now, void Function()? onHistorySaved})
      : _userId = userIdentity.userId,
        _now = now ?? DateTime.now,
        _onHistorySaved = onHistorySaved,
        super([]) {
    _sessionDate = _todayYmd();
    ready = _loadAllData();
  }

  bool isFinished = false;
  String _sessionId = const Uuid().v4();
  late final Future<void> ready;
  DeloadRecommendation? deloadRecommendation;
  int _fatigueRevision = 0;
  int _cardioRevision = 0;
  List<Exercise>? _beforeDeload;
  bool _declinedDeload = false;
  bool _changingDeload = false;
  Future<bool>? _savingHistory;
  Future<void> _pendingSessionWrite = Future.value();
  late String _sessionDate;
  String get sessionDate => _sessionDate;
  WorkoutTimer? _timer;
  WorkoutTimer? get timer => _timer;
  bool _changingTimer = false;
  bool get changingTimer => _changingTimer;

  /// Planning stays editable, but a set result requires a running session.
  /// A restored timer is paused until the user explicitly resumes it.
  bool get canRecordSets =>
      _canEdit && !isFinished && !_changingTimer && _timer?.isRunning == true;
  WorkoutSettlement? _settlement;
  bool _changingRoutine = false;
  bool get isSettling => _settlement != null;
  bool get hasUnfinishedRecordedSets =>
      !isFinished && state.any(_hasRecordedValues);
  bool get _hasActiveSession => _timer != null || hasUnfinishedRecordedSets;
  bool get _canEdit =>
      mounted && !isSettling && _savingHistory == null && !_changingRoutine;
  bool get isDeloadActive => _beforeDeload != null;
  bool get declinedSessionDeload => _declinedDeload;
  bool get canChangeDeload =>
      !_changingDeload &&
      _canEdit &&
      _savingHistory == null &&
      !isFinished &&
      state.isNotEmpty &&
      !state.any((e) => e.calendarDetails?.isScheduledDeload == true) &&
      state.every((e) => !e.setStatus.contains(true));
  final Map<int, List<Exercise>> _currentWeeklyRoutine = {};
  List<Exercise>? _unmodifiedPrescription;

  // Keep the prescription intact until a session actually starts. A line
  // change can then restore the same exercises without undoing strength edits.
  List<(int, Exercise)> _deferredCardio = const [];
  ({String from, String through})? _restWindow;
  Future<void>? _restUpdate;
  bool get cardioDeferred => !isFinished && _deferredCardio.isNotEmpty;

  bool cardioRestOn(String date) {
    final window = _restWindow;
    return window != null &&
        date.compareTo(window.from) >= 0 &&
        date.compareTo(window.through) <= 0;
  }

  List<Exercise> previewPlan(String date, List<Exercise> plan) {
    if (!cardioRestOn(date) || plan.any(_hasRecordedValues)) return plan;
    if (date == _sessionDate && (isFinished || _hasActiveSession)) return plan;
    return plan.where((e) => !e.isCardio).toList();
  }

  List<Exercise> _withDeferred(List<Exercise> visible) {
    if (_deferredCardio.isEmpty) return visible;
    final full = [...visible];
    for (final (index, exercise) in _deferredCardio) {
      full.insert(index.clamp(0, full.length), exercise);
    }
    return full;
  }

  List<Exercise> _preparePlan(List<Exercise> plan) {
    _deferredCardio = const [];
    if (isFinished ||
        _timer != null ||
        !cardioRestOn(_sessionDate) ||
        plan.any(_hasRecordedValues)) {
      return plan;
    }
    _deferredCardio = plan.indexed.where((item) => item.$2.isCardio).toList();
    return plan.where((e) => !e.isCardio).toList();
  }

  void _reconcileCardio({bool notifyWindow = false}) {
    if (!mounted) return;
    final pristine = identical(state, _unmodifiedPrescription);
    if (!isFinished &&
        !_hasActiveSession &&
        !isSettling &&
        _savingHistory == null &&
        cardioRestOn(_sessionDate) != cardioDeferred &&
        (cardioDeferred || state.any((e) => e.isCardio))) {
      state = _preparePlan(_withDeferred(state));
    } else if (notifyWindow) {
      // Future dates in the calendar depend on the same decision.
      state = [...state];
    }
    if (pristine) _unmodifiedPrescription = state;
  }

  void _trackCardioRest(String today, Future<bool> decision) {
    late final Future<void> pending;
    pending = decision.then<void>((rest) {
      if (!mounted || pending != _restUpdate || today != _todayYmd()) return;
      final day = DateTime.parse(today);
      final sunday = DateTime(day.year, day.month, day.day + 7 - day.weekday);
      final next = rest ? (from: today, through: progressDate(sunday)) : null;
      if (_restWindow == next) return;
      _restWindow = next;
      _reconcileCardio(notifyWindow: true);
    }, onError: (Object _) {
      // A failed history read must not discard the current workout.
    });
    _restUpdate = pending;
  }

  /// 스트롱리프트 A/B: 직전 세션을 그대로 반복할지(한 번만 적용 후 해제)
  bool _strongliftsRepeatLastSession = false;

  static bool _isImportedPlan(List<Exercise>? exercises) =>
      exercises != null &&
      exercises.isNotEmpty &&
      exercises.any((e) => e.id.startsWith('calendar_import_'));

  static bool _hasRecordedValues(Exercise exercise) =>
      exercise.setStatus.contains(true) ||
      exercise.setFailed.contains(true) ||
      exercise.setRpe.any((value) => value != null) ||
      exercise.setActualReps.any((value) => value != null);

  Future<void> _loadAllData() async {
    final weeklyProgram = await _service.loadWeeklyProgram();
    await _restUpdate;
    if (!mounted) return;
    _currentWeeklyRoutine.addAll(weeklyProgram);

    final String? lastSavedDate = await _service.getLastDate();
    final String todayDate = _todayYmd();
    var session = await _service.loadCurrentSession();
    if (!mounted) return;
    final savedDate = session?.sessionDate ?? lastSavedDate ?? todayDate;
    // Preserve recorded earlier sessions, even after a process restart. An
    // untouched prescription can safely follow the new day's schedule.
    final hasRecorded = session?.timer != null ||
        (session?.exercises.any(_hasRecordedValues) ?? false);
    if (session != null &&
        savedDate == todayDate &&
        !hasRecorded &&
        await _service.hasCommittedWorkoutOnDate(_userId, todayDate)) {
      if (!mounted) return;
      // A calendar-history transaction can outlive clearing its untouched
      // prefs cache. Do not restore that cache as a new editable workout.
      session = null;
      try {
        await _service.clearSession();
      } catch (_) {/* recover next launch */}
    }
    // A transaction can finish just before the process exits, leaving an older
    // unstarted prefs cache. The owned imported day plan is authoritative then.
    if (session != null && savedDate == todayDate && !hasRecorded) {
      final ownedPlan = await _service.loadDayPlan(_userId, todayDate);
      if (!mounted) return;
      if (_isImportedPlan(ownedPlan) &&
          jsonEncode(ownedPlan!.map((e) => e.toJson()).toList()) !=
              jsonEncode(session.exercises.map((e) => e.toJson()).toList())) {
        session = WorkoutSessionSnapshot(ownedPlan, sessionDate: todayDate);
      }
    }
    if (session != null && (savedDate == todayDate || hasRecorded)) {
      _sessionDate = savedDate;
      isFinished = await _service.getIsFinished();
      if (!mounted) return;
      await _restoreSession(session);
      if (savedDate != todayDate && isFinished) await _refreshDate();
    } else if (await _service.hasCommittedWorkoutOnDate(_userId, todayDate)) {
      if (!mounted) return;
      isFinished = true;
      _sessionDate = todayDate;
      await _restoreFinishedMonitor();
      if (!mounted) return;
      state = [];
    } else {
      if (!mounted) return;
      isFinished = false;
      // A v20 day plan already has a definite owner and date, unlike the old
      // device-wide prefs cache. Recover recorded work before writing today's
      // fresh prescription over this attributable upgrade/recovery source.
      final ownedPlan = session == null
          ? await _service.loadDayPlan(_userId, todayDate)
          : null;
      if (!mounted) return;
      if (ownedPlan?.any(_hasRecordedValues) ?? false) {
        _sessionDate = todayDate;
        await _restoreSession(
            WorkoutSessionSnapshot(ownedPlan!, sessionDate: todayDate));
      } else {
        await updateRoutineByDay();
      }
    }
    if (mounted) await _service.updateLastDate(todayDate);
  }

  /// Called on resume as well as by a midnight UI timer. A recorded unfinished
  /// session keeps its start date until the user settles it explicitly.
  Future<void> refreshForCurrentDate() async {
    await ready;
    if (!_canEdit || _changingDeload) return;
    await _refreshDate();
  }

  Future<void> _refreshDate() async {
    if (!mounted) return;
    if (_sessionDate == _todayYmd()) return;
    if (!isFinished && _hasActiveSession) return;
    isFinished = false;
    await updateRoutineByDay();
    if (mounted) await _service.updateLastDate(_todayYmd());
  }

  Future<void> _restoreSession(WorkoutSessionSnapshot session) async {
    _sessionId = session.sessionId ?? const Uuid().v4();
    if (await _service.isWorkoutSessionCommitted(_userId, _sessionId)) {
      if (!mounted) return;
      // DB is authoritative even if the previous process could not clear prefs.
      isFinished = true;
      _timer = null;
      _beforeDeload = null;
      _declinedDeload = false;
      await _restoreFinishedMonitor();
      if (!mounted) return;
      state = [];
      try {
        await _service.clearSession();
      } catch (_) {/* retry on restore */}
      return;
    }
    final activeRec = await _deloadService.getActiveDeloadRecommendation();
    if (!mounted) return;
    var exercises = session.exercises;
    _timer = isFinished ? null : session.timer?.afterRestart();
    _beforeDeload = session.beforeDeload;
    _declinedDeload = session.declinedDeload;
    if (session.legacy) {
      // Older caches contain effective loads only. Keep already logged sets exactly
      // as entered. For an untouched session prefer a known ordinary working load.
      final started = exercises.any((e) => e.setStatus.contains(true));
      if (activeRec != null && started) {
        _beforeDeload = exercises;
      } else if (!started) {
        final restored = <Exercise>[];
        for (final ex in exercises) {
          if (ex.id.startsWith('calendar_import_')) {
            restored.add(ex);
            continue;
          }
          final ordinary = _currentWeeklyRoutine[_now().weekday]
              ?.where((item) => item.id == ex.id)
              .firstOrNull;
          final weight = ex.isCardio || ex.isBodyweight
              ? null
              : await _service.getLatestWeight(ex.name) ??
                  (activeRec != null && (ordinary?.weight ?? 0) > 0
                      ? ordinary!.weight
                      : null);
          restored.add(weight == null
              ? ex
              : ex.copyWith(weight: weight, setWeights: [
                  for (final value in ex.setWeights)
                    value == ex.weight ? weight : value
                ]));
        }
        exercises = restored;
      }
    }
    if (_beforeDeload == null && activeRec != null) {
      await _deloadService.endActiveDeload();
    }
    deloadRecommendation = isDeloadActive
        ? activeRec ??
            const DeloadRecommendation(
                shouldDeload: true,
                totalScore: 0,
                signals: [],
                reductionRatio: DeloadConstants.deloadWeightReductionRatio,
                cycleSessions: 1,
                summary: '저장된 회복 운동 회차를 이어갑니다.')
        : await _evaluateFatigue(exercises);
    if (!mounted) return;
    state = _preparePlan(exercises);
    if (session.legacy ||
        session.sessionId == null ||
        session.timer?.isRunning == true) {
      await _saveCurrentSession();
    }
  }

  Future<void> applyProgression(List<dynamic> progressions) async {
    if (!_canEdit || _changingDeload) return;
    _changingRoutine = true;
    try {
      await _pendingSessionWrite;
      if (!mounted) return;
      for (var p in progressions) {
        final String name = p['name'];
        final double increase = (p['increase'] as num).toDouble();

        _currentWeeklyRoutine.forEach((day, exercises) {
          for (int i = 0; i < exercises.length; i++) {
            if (exercises[i].name == name) {
              exercises[i] =
                  exercises[i].copyWith(weight: exercises[i].weight + increase);
            }
          }
        });
      }

      await _service.saveWeeklyProgram(_currentWeeklyRoutine);
      if (mounted) state = [...state];
    } finally {
      _changingRoutine = false;
    }
  }

  Future<void> _saveCurrentSession({bool saveDayPlan = true}) async {
    final snapshot =
        _hasActiveSession || isFinished ? state : _withDeferred(state);
    final exercises = WorkoutSettlement._(
            _userId, _sessionId, _sessionDate, snapshot, isDeloadActive)
        .exercises;
    final finished = isFinished;
    final beforeDeload = _beforeDeload;
    final declined = _declinedDeload;
    final id = _sessionId;
    final date = _sessionDate;
    final timer = _timer;
    final next = _pendingSessionWrite.then((_) async {
      await _service.saveCurrentSession(exercises, finished,
          beforeDeload: beforeDeload,
          declinedDeload: declined,
          sessionId: id,
          sessionDate: date,
          timer: timer);
      if (!finished && saveDayPlan) {
        await _service.saveDayPlan(_userId, date, exercises);
      }
    });
    // Keep the queue usable after a failed preference write; the awaited caller
    // still receives the failure and can retry.
    _pendingSessionWrite = next.catchError((Object _) {});
    await next;
  }

  Future<void> toggleWorkoutTimer() async {
    await ready;
    if (_timer == null) await _restUpdate;
    if (!_canEdit ||
        _changingTimer ||
        isFinished ||
        (state.isEmpty && _timer?.isRunning != true)) {
      return;
    }
    final now = _now();
    await _setWorkoutTimer(_timer?.toggleAt(now) ?? WorkoutTimer.start(now));
  }

  Future<void> resetWorkoutTimer() async {
    if (!_canEdit || _changingTimer || _timer == null) return;
    await _setWorkoutTimer(null);
    await _refreshDate();
    _reconcileCardio();
  }

  Future<void> checkpointWorkoutTimer() async {
    if (_canEdit && _timer?.isRunning == true) {
      try {
        await _saveCurrentSession(saveDayPlan: false);
      } catch (_) {
        // A later checkpoint or normal save can retry.
      }
    }
  }

  Future<void> _setWorkoutTimer(WorkoutTimer? next) async {
    final previous = _timer;
    _changingTimer = true;
    _timer = next;
    state = [...state];
    try {
      await _saveCurrentSession();
    } catch (_) {
      if (mounted && identical(_timer, next)) _timer = previous;
      rethrow;
    } finally {
      _changingTimer = false;
      if (mounted) state = [...state];
    }
  }

  Future<void> startSessionDeload() async {
    final rec = deloadRecommendation;
    if (!canChangeDeload ||
        _declinedDeload ||
        isDeloadActive ||
        rec == null ||
        !rec.shouldDeload) {
      return;
    }
    _changingDeload = true;
    final singleSession = DeloadRecommendation(
      shouldDeload: true,
      totalScore: rec.totalScore,
      signals: rec.signals,
      cardio: rec.cardio,
      restDays: rec.restDays,
      reductionRatio: rec.reductionRatio,
      cycleSessions: 1,
      summary: rec.summary,
    );
    try {
      await _deloadService.recordDeload(singleSession);
      if (!mounted) return;
      // A set may have been recorded while the database write was pending.
      if (state.isEmpty ||
          isFinished ||
          !identical(deloadRecommendation, rec) ||
          state.any((e) => e.setStatus.contains(true))) {
        await _deloadService.endActiveDeload();
        return;
      }
      final original = state;
      _beforeDeload = original;
      deloadRecommendation = singleSession;
      state = _deloadService.applyDeload(state, singleSession);
      await _saveCurrentSession();
      await _keepStartingWeights(original);
    } finally {
      _changingDeload = false;
      if (mounted) state = [...state];
    }
  }

  Future<void> _keepStartingWeights(List<Exercise> originals) async {
    final weights = <String, double>{};
    for (final ex in originals) {
      if (!ex.id.startsWith('beginner_') ||
          ex.isBodyweight ||
          ex.isCardio ||
          ex.weight > 0) {
        continue;
      }
      final entered = ex.setWeights.where((w) => w > 0).lastOrNull;
      if (entered != null) weights[ex.name] = entered;
    }
    if (weights.isEmpty) return;
    await _service.setMissingStartingWeights(weights);
    _currentWeeklyRoutine.updateAll((_, exercises) => [
          for (final ex in exercises)
            if (ex.id.startsWith('beginner_') &&
                ex.weight == 0 &&
                weights.containsKey(ex.name))
              ex.copyWith(weight: weights[ex.name])
            else
              ex,
        ]);
  }

  Future<void> skipSessionDeload() async {
    if (!canChangeDeload || deloadRecommendation?.shouldDeload != true) return;
    _changingDeload = true;
    try {
      final original = _beforeDeload;
      if (original != null) {
        // Restore the original prescription by ID so removing or adding another
        // exercise while previewing the deload does not replace the user's list.
        final byId = {for (final e in original) e.id: e};
        state = [for (final e in state) byId[e.id] ?? e];
      }
      _beforeDeload = null;
      _declinedDeload = true;
      await _saveCurrentSession();
      if (original != null) await _deloadService.endActiveDeload();
      if (mounted) await _refreshEditedMonitor();
    } finally {
      _changingDeload = false;
      if (mounted) state = [...state];
    }
  }

  Future<DeloadRecommendation?> _evaluateFatigue(
      List<Exercise> exercises) async {
    try {
      if (exercises.isEmpty) {
        final cardio = await _deloadService.recentCardio();
        return cardio == null
            ? null
            : DeloadRecommendation.none(cardio: cardio, cardioOnly: true);
      }
      return await _deloadService.evaluateDeloadNeed(exercises);
    } catch (_) {
      // A failed read must not block starting a session or retry a durable save.
      return null;
    }
  }

  Future<DeloadRecommendation?> _completedMonitor(
      List<Exercise> exercises) async {
    final recorded =
        exercises.where((e) => e.setStatus.contains(true)).toList();
    if (recorded.isEmpty ||
        exercises.any((e) => e.calendarDetails?.isScheduledDeload == true)) {
      return null;
    }
    final rec = await _evaluateFatigue(recorded);
    if (rec == null || rec.hasTrainingData) return rec;
    return rec.cardio == null
        ? null
        : DeloadRecommendation.none(cardio: rec.cardio, cardioOnly: true);
  }

  Future<void> _restoreFinishedMonitor() async {
    try {
      final plan = await _service.loadDayPlan(_userId, _sessionDate);
      deloadRecommendation =
          plan == null ? null : await _completedMonitor(plan);
    } catch (_) {
      deloadRecommendation = null;
    }
  }

  // Standalone runs and health sync can update cardio between workouts.
  Future<void> _refreshCardio() async {
    if (isSettling) return;
    await ready;
    if (!_canEdit || _changingDeload) return;
    final revision = ++_cardioRevision;
    final previous = deloadRecommendation;
    final cardio = await _deloadService.recentCardio();
    if (!_canEdit ||
        _changingDeload ||
        revision != _cardioRevision ||
        !identical(previous, deloadRecommendation)) {
      return;
    }
    if (previous == null && cardio == null) return;
    deloadRecommendation = previous?.withCardio(cardio) ??
        DeloadRecommendation.none(cardio: cardio, cardioOnly: true);
    final pristine = identical(state, _unmodifiedPrescription);
    state = [...state];
    if (pristine) _unmodifiedPrescription = state;
  }

  Future<void> _refreshEditedMonitor() async {
    final revision = ++_fatigueRevision;
    if (isFinished || isDeloadActive) return;
    final id = _sessionId;
    deloadRecommendation = null;
    final rec = await _evaluateFatigue(state);
    if (!mounted ||
        revision != _fatigueRevision ||
        id != _sessionId ||
        isFinished ||
        isDeloadActive) {
      return;
    }
    deloadRecommendation = rec;
    state = [...state];
  }

  void replaceRecommendedExercises(List<Exercise> newExercises) {
    if (!_canEdit) return;
    final coreState = state
        .where(
            (ex) => WorkoutConstants.coreExerciseNamesToKeep.contains(ex.name))
        .toList();
    state = [...coreState, ...newExercises];
    _refreshEditedMonitor();
    _saveCurrentSession();
  }

  Future<void> finishWorkout() async {
    if (!_canEdit) return;
    isFinished = true;
    _timer = null;
    state = [...state];
    await _saveCurrentSession();
  }

  void addExercise(Exercise ex) {
    if (!_canEdit) return;
    state = [...state, ex];
    _refreshEditedMonitor();
    _saveCurrentSession();
  }

  void removeExercise(String id) {
    if (!_canEdit) return;
    state = state.where((ex) => ex.id != id).toList();
    _refreshEditedMonitor();
    _saveCurrentSession();
  }

  Future<void> startProgram(
      String programId, String title, Map<int, List<Exercise>> weeklyRoutine) {
    final run = RoutineRun(const Uuid().v4(), programId, title, _todayYmd(),
        weeklyRoutine.keys.toList()..sort());
    return applyWeeklyProgram(weeklyRoutine.map((day, list) =>
        MapEntry(day, [for (final e in list) e.copyWith(run: run)])));
  }

  Future<void> applyWeeklyProgram(
      Map<int, List<Exercise>> weeklyRoutine) async {
    await ready;
    if (!_canEdit || _changingDeload) return;
    _changingRoutine = true;
    try {
      await _pendingSessionWrite;
      await _service.saveWeeklyProgram(weeklyRoutine);
      isFinished = false;
      _currentWeeklyRoutine.clear();
      _currentWeeklyRoutine.addAll(weeklyRoutine);

      await _service.clearSession();
      await _updateRoutineByDay(useImportedPlan: false);
    } finally {
      _changingRoutine = false;
    }
  }

  /// Commits a named routine and refreshes the schedule in one edit window.
  /// Returns false when the change was stored but the current round was kept
  /// or could not be refreshed.
  Future<bool> changeSavedRoutine(Future<void> Function() change) async {
    await ready;
    if (!_canEdit || _changingDeload) {
      throw StateError('운동을 저장 중입니다. 잠시 후 다시 시도해 주세요.');
    }
    _changingRoutine = true;
    try {
      await _pendingSessionWrite;
      final weekday = _now().weekday;
      final previous = _currentWeeklyRoutine[weekday] ?? const <Exercise>[];
      await change();
      try {
        final weekly = await _service.loadWeeklyProgram();
        if (!mounted) return false;
        _currentWeeklyRoutine
          ..clear()
          ..addAll(weekly);
        final next = weekly[weekday] ?? const <Exercise>[];
        if (_samePrescription(previous, next)) return true;

        final unmodified = _unmodifiedPrescription;
        final hasDraft = unmodified == null
            ? state.isNotEmpty
            : !identical(unmodified, state);
        if (isFinished ||
            _hasActiveSession ||
            isDeloadActive ||
            _declinedDeload ||
            hasDraft) {
          return false;
        }
        await _updateRoutineByDay();
        return true;
      } catch (_) {
        return false;
      }
    } finally {
      _changingRoutine = false;
    }
  }

  bool _samePrescription(List<Exercise> previous, List<Exercise> next) {
    if (previous.length != next.length) return false;
    for (var index = 0; index < previous.length; index++) {
      if (jsonEncode(previous[index].toDbRow(0, index)) !=
          jsonEncode(next[index].toDbRow(0, index))) {
        return false;
      }
    }
    return true;
  }

  Future<int> importCalendarDayPlans(Map<String, List<Exercise>> plans,
      {required Map<String, String?> expectedPlans}) async {
    final confirmedPlans = {
      for (final entry in plans.entries)
        entry.key:
            WorkoutSettlement._(_userId, '', entry.key, entry.value, false)
                .exercises
    };
    final expected = Map<String, String?>.of(expectedPlans);
    await ready;
    if (!_canEdit || _changingDeload) {
      throw StateError('운동을 저장 중입니다. 잠시 후 다시 시도해 주세요.');
    }
    final today = _todayYmd();
    if (confirmedPlans.keys.any((date) => date.compareTo(today) < 0)) {
      throw StateError('오늘 이후의 일정만 가져올 수 있습니다.');
    }
    if (confirmedPlans.containsKey(_sessionDate) &&
        (isFinished || _hasActiveSession)) {
      throw StateError('기록 중이거나 완료한 회차는 바꿀 수 없습니다.');
    }
    _changingRoutine = true;
    try {
      await _pendingSessionWrite;
      if (!mounted) throw StateError('운동 화면이 닫혔습니다. 다시 시도해 주세요.');
      // Midnight can pass while a queued session write is being persisted.
      if (confirmedPlans.keys.any((date) => date.compareTo(_todayYmd()) < 0)) {
        throw StateError('오늘 이후의 일정만 가져올 수 있습니다.');
      }
      final count = await _service.importDayPlans(_userId, confirmedPlans,
          expectedPlans: expected);
      if (mounted && count > 0 && confirmedPlans.containsKey(_sessionDate)) {
        isFinished = false;
        await _updateRoutineByDay(durableImport: true);
      } else if (mounted) {
        state = [...state];
      }
      return count;
    } finally {
      _changingRoutine = false;
    }
  }

  Future<int> importCalendarWorkouts(
    Map<String, List<Exercise>> planned,
    Map<String, List<Exercise>> completed, {
    required Map<String, String?> expectedPlans,
  }) async {
    Map<String, List<Exercise>> freeze(Map<String, List<Exercise>> values) => {
          for (final entry in values.entries)
            entry.key:
                WorkoutSettlement._(_userId, '', entry.key, entry.value, false)
                    .exercises,
        };
    final confirmedPlans = freeze(planned);
    final confirmedHistory = freeze(completed);
    final expected = Map<String, String?>.of(expectedPlans);
    final selected = {...confirmedPlans.keys, ...confirmedHistory.keys};
    await ready;
    if (!_canEdit || _changingDeload) {
      throw StateError('운동을 저장 중입니다. 잠시 후 다시 시도해 주세요.');
    }
    void protectCurrentSession() {
      if (selected.contains(_sessionDate) &&
          (_hasActiveSession ||
              (isFinished && confirmedPlans.containsKey(_sessionDate)))) {
        throw StateError('기록 중이거나 완료한 회차는 바꿀 수 없습니다.');
      }
    }

    protectCurrentSession();
    _changingRoutine = true;
    try {
      await _pendingSessionWrite;
      if (!mounted) throw StateError('운동 화면이 닫혔습니다. 다시 시도해 주세요.');
      protectCurrentSession();
      final count = await _service.importCalendarWorkouts(
          _userId, confirmedPlans, confirmedHistory,
          expectedPlans: expected);
      if (mounted && count > 0 && confirmedHistory.isNotEmpty) {
        _onHistorySaved?.call();
      }
      if (mounted && selected.contains(_sessionDate) && count > 0) {
        if (confirmedHistory.containsKey(_sessionDate)) {
          // Completion is durable. Avoid settling the active recovery cycle or
          // advancing the live routine when importing a historical workout.
          isFinished = true;
          _timer = null;
          _beforeDeload = null;
          _declinedDeload = false;
          deloadRecommendation =
              await _completedMonitor(confirmedHistory[_sessionDate]!);
          if (!mounted) return count;
          state = [];
          try {
            await _service.clearSession();
          } catch (_) {/* DB wins on restart */}
        } else {
          final plan = await _service.loadDayPlan(_userId, _sessionDate);
          if (mounted && plan != null) {
            // Keep the exact source loads and scheduled recovery metadata.
            _sessionId = const Uuid().v4();
            _timer = null;
            isFinished = false;
            _beforeDeload = null;
            _declinedDeload = false;
            deloadRecommendation = await _evaluateFatigue(plan);
            if (!mounted) return count;
            state = _preparePlan(plan);
            try {
              await _saveCurrentSession();
            } catch (_) {/* DB wins on restart */}
          }
        }
      } else if (mounted) {
        state = [...state];
      }
      return count;
    } finally {
      _changingRoutine = false;
    }
  }

  void toggleSet(int exIdx, int sIdx, int? rpe) {
    if (!canRecordSets) return;
    final newState = [...state];
    final ex = newState[exIdx];
    final newStatus = [...ex.setStatus];
    final newRpe = [...ex.setRpe];
    newStatus[sIdx] = !newStatus[sIdx];
    newRpe[sIdx] = newStatus[sIdx] ? rpe : null;
    final newFailed = [...ex.setFailed];
    final actualReps = [...ex.setActualReps];
    final cardioIntervals = [...ex.cardioIntervals];
    if (!newStatus[sIdx]) {
      actualReps[sIdx] = null;
      cardioIntervals[sIdx] = null;
    } else if (!ex.isCardio) {
      // A successful strength-set confirmation means the planned reps were
      // performed; failure and cardio use their explicit actual-value inputs.
      actualReps[sIdx] = ex.setReps[sIdx];
    }
    newFailed[sIdx] = false;
    newState[exIdx] = ex.copyWith(
        setStatus: newStatus,
        setEndedMs: [...ex.setEndedMs]..[sIdx] =
            newStatus[sIdx] && !ex.isCardio ? _now().millisecondsSinceEpoch : null,
        setRpe: newRpe,
        setFailed: newFailed,
        runRecords: [...ex.runRecords]..[sIdx] = null,
        cardioIntervals: cardioIntervals,
        setActualReps: actualReps);
    state = newState;
    _saveCurrentSession();
  }

  /// Confirm the actual count while preserving the source target/range.
  void completeSet(int exIdx, int sIdx, int actualReps, {int? rpe}) {
    if (!canRecordSets) return;
    if (actualReps < 0 ||
        actualReps > 1000000 ||
        exIdx < 0 ||
        exIdx >= state.length ||
        sIdx < 0 ||
        sIdx >= state[exIdx].sets) {
      throw ArgumentError('실제 반복수/시간과 세트를 확인해 주세요.');
    }
    final ex = state[exIdx];
    if (actualReps < ex.setReps[sIdx]) {
      failSet(exIdx, sIdx, actualReps, rpe: rpe);
      return;
    }
    state = [...state]..[exIdx] = ex.copyWith(
        setStatus: [...ex.setStatus]..[sIdx] = true,
        setEndedMs: _confirmTime(ex, sIdx),
        setFailed: [...ex.setFailed]..[sIdx] = false,
        setActualReps: [...ex.setActualReps]..[sIdx] = actualReps,
        setRpe: [...ex.setRpe]..[sIdx] = rpe,
      );
    _saveCurrentSession();
  }

  List<int?> _confirmTime(Exercise ex, int index) {
    final ends = [...ex.setEndedMs];
    if (!ex.isCardio && !ex.setStatus[index]) {
      ends[index] = _now().millisecondsSinceEpoch;
    }
    return ends;
  }

  /// Failure and perceived intensity are independent observations.
  void failSet(int exIdx, int sIdx, int actualReps, {int? rpe}) {
    if (!canRecordSets) return;
    final newState = [...state];
    final ex = newState[exIdx];
    final newFailed = [...ex.setFailed];
    final newStatus = [...ex.setStatus];
    final newRpe = [...ex.setRpe];
    final newReps = [...ex.setActualReps];
    newFailed[sIdx] = true;
    newStatus[sIdx] = true;
    newRpe[sIdx] = rpe;
    newReps[sIdx] = actualReps;
    newState[exIdx] = ex.copyWith(
      setFailed: newFailed,
      setEndedMs: _confirmTime(ex, sIdx),
      setStatus: newStatus,
      setRpe: newRpe,
      setActualReps: newReps,
    );
    state = newState;
    _saveCurrentSession();
  }

  String get workoutId => _sessionId;

  void updateRunPlan(int exIdx, int sIdx, RunRecord plan) {
    _editPrescription(
        exIdx,
        (ex) => ex.copyWith(
              runPlans: [...ex.runPlans]..[sIdx] = plan,
              setReps: [...ex.setReps]..[sIdx] = (plan.seconds / 60).ceil(),
            ));
  }

  Future<void> recordCardioSet(int exIdx, int sIdx, int actualMinutes,
      {int? rpe, WorkoutInterval? interval, RunRecord? run}) async {
    if (!canRecordSets) return;
    final ex = state[exIdx];
    if (!ex.isCardio || actualMinutes < 1) {
      throw ArgumentError('유산소 실제 운동 시간은 1분 이상이어야 합니다.');
    }
    final actual = [...ex.setActualReps]..[sIdx] = actualMinutes;
    final status = [...ex.setStatus]..[sIdx] = true;
    final failed = [...ex.setFailed]..[sIdx] = false;
    final intensity = [...ex.setRpe]..[sIdx] = rpe;
    state = [...state]..[exIdx] = ex.copyWith(
        setActualReps: actual,
        setStatus: status,
        setFailed: failed,
        setRpe: intensity,
        runRecords: [...ex.runRecords]..[sIdx] = run,
        cardioIntervals: [...ex.cardioIntervals]..[sIdx] = interval);
    await _saveCurrentSession();
  }

  // Keep explicit edits on both versions so cancelling a deload restores the
  // original loads while retaining the user's set additions, removals and edits.
  void _editPrescription(int index, Exercise Function(Exercise) edit) {
    if (!_canEdit) return;
    final exercise = state[index];
    final original = _beforeDeload;
    if (original != null) {
      _beforeDeload = [
        for (final e in original) e.id == exercise.id ? edit(e) : e
      ];
    }
    state = [...state]..[index] = edit(exercise);
    _saveCurrentSession();
  }

  void updateSetWeight(int exIdx, int sIdx, double newWeight,
      {bool applyToRemaining = false}) {
    if (!_canEdit) return;
    final previous = state[exIdx].setWeights;
    _editPrescription(exIdx, (ex) {
      final weights = [...ex.setWeights];
      for (var i = sIdx; i < (applyToRemaining ? ex.sets : sIdx + 1); i++) {
        if (previous[i] != newWeight) weights[i] = newWeight;
      }
      return ex.copyWith(setWeights: weights);
    });
  }

  void updateSetReps(int exIdx, int sIdx, int newReps,
      {bool applyToRemaining = false}) {
    if (!_canEdit) return;
    final previous = state[exIdx].setReps;
    _editPrescription(exIdx, (ex) {
      final reps = [...ex.setReps];
      for (var i = sIdx; i < (applyToRemaining ? ex.sets : sIdx + 1); i++) {
        if (previous[i] != newReps) reps[i] = newReps;
      }
      return ex.copyWith(setReps: reps);
    });
  }

  void addSetToExercise(int exIdx) {
    _editPrescription(
        exIdx,
        (ex) => ex.copyWith(
              sets: ex.sets + 1,
              setStatus: [...ex.setStatus, false],
              setRpe: [...ex.setRpe, null],
              setWeights: [...ex.setWeights, ex.setWeights.last],
              setReps: [...ex.setReps, ex.setReps.last],
              runPlans: [...ex.runPlans, ex.runPlans.last],
              setFailed: [...ex.setFailed, false],
              setActualReps: [...ex.setActualReps, null],
            ));
  }

  void removeSetFromExercise(int exIdx, int sIdx) {
    if (!_canEdit) return;
    if (state[exIdx].sets <= 1) return;
    _editPrescription(
        exIdx,
        (ex) => ex.copyWith(
              sets: ex.sets - 1,
              setStatus: [...ex.setStatus]..removeAt(sIdx),
              setRpe: [...ex.setRpe]..removeAt(sIdx),
              setWeights: [...ex.setWeights]..removeAt(sIdx),
              setReps: [...ex.setReps]..removeAt(sIdx),
              setFailed: [...ex.setFailed]..removeAt(sIdx),
              setActualReps: [...ex.setActualReps]..removeAt(sIdx),
              setEndedMs: [...ex.setEndedMs]..removeAt(sIdx),
              runRecords: [...ex.runRecords]..removeAt(sIdx),
              runPlans: [...ex.runPlans]..removeAt(sIdx),
              cardioIntervals: [...ex.cardioIntervals]..removeAt(sIdx),
            ));
  }

  Future<void> updateRoutineByDay() async {
    if (!_canEdit || _changingDeload) return;
    _changingRoutine = true;
    try {
      await _pendingSessionWrite;
      await _updateRoutineByDay();
    } finally {
      _changingRoutine = false;
    }
  }

  Future<void> _updateRoutineByDay(
      {bool useImportedPlan = true, bool durableImport = false}) async {
    if (!mounted) return;
    _sessionId = const Uuid().v4();
    _timer = null;
    _sessionDate = _todayYmd();
    final weekday = _now().weekday;
    List<Exercise> routine = _currentWeeklyRoutine[weekday] ?? [];
    final savedPlan = useImportedPlan
        ? await _service.loadDayPlan(_userId, _sessionDate)
        : null;
    if (!mounted) return;
    final imported = _isImportedPlan(savedPlan);
    if (imported) routine = savedPlan!;

    if (!imported && WorkoutConstants.isStrongliftsTemplateDay(routine)) {
      final run = routine.first.run;
      routine = await _getSmartStrongliftsRoutine(
        routine,
        repeatLastSession: _strongliftsRepeatLastSession,
      );
      if (run != null) {
        routine = [for (final e in routine) e.copyWith(run: run)];
      }
    }
    if (!mounted) return;

    // A choice belongs to one session. A new day or a replacement program
    // starts with ordinary loads, including after upgrading a multi-day cycle.
    final inDeload = await _deloadService.isCurrentlyInDeload();
    if (!mounted) return;
    if (inDeload) {
      await _deloadService.endActiveDeload();
    }
    if (!mounted) return;
    _beforeDeload = null;
    _declinedDeload = false;
    if (routine.isNotEmpty) {
      final List<Exercise> updatedRoutine = [];
      for (var ex in routine) {
        final w = imported || ex.isCardio || ex.isBodyweight
            ? ex.weight
            : await _service.getLatestWeight(ex.name) ?? ex.weight;
        updatedRoutine.add(ex.copyWith(
          weight: w,
          setWeights:
              imported ? List.of(ex.setWeights) : List.filled(ex.sets, w),
          setReps:
              imported ? List.of(ex.setReps) : List.filled(ex.sets, ex.reps),
          setStatus: List.filled(ex.sets, false),
          setRpe: List.filled(ex.sets, null),
          setFailed: List.filled(ex.sets, false),
          setActualReps: List.filled(ex.sets, null),
          runRecords: const [],
          cardioIntervals: const [],
        ));
      }

      deloadRecommendation = await _evaluateFatigue(updatedRoutine);
      if (!mounted) return;
      state = _preparePlan(updatedRoutine);
    } else {
      if (!mounted) return;
      deloadRecommendation = await _evaluateFatigue(const []);
      if (!mounted) return;
      state = _preparePlan([]);
    }
    _unmodifiedPrescription = state;
    try {
      await _saveCurrentSession();
    } catch (_) {
      // The confirmed import already committed every date atomically. An older
      // prefs cache is repaired from the owned day plan on the next launch.
      if (!durableImport) rethrow;
    }
  }

  String _todayYmd() => _now().toString().split(' ').first;

  /// 직장인 주 N회 등: 예정일이 여러 번 비어 A/B가 애매해질 때 안내 다이얼로그 표시 권장 여부
  Future<bool> shouldOfferRoutineFlexDialog() async {
    final weekday = _now().weekday;
    final todayList = _currentWeeklyRoutine[weekday];
    if (!WorkoutConstants.isStrongliftsTemplateDay(todayList ?? [])) {
      return false;
    }

    if (await _service.getRoutineFlexPromptDate() == _todayYmd()) {
      return false;
    }

    final last = await _service.getLatestWorkoutHistoryDate();
    if (last == null) return false;

    final lastNorm = DateTime(last.year, last.month, last.day);
    final now = _now();
    final todayNorm = DateTime(now.year, now.month, now.day);

    final scheduled = _currentWeeklyRoutine.entries
        .where((e) => e.value.isNotEmpty)
        .map((e) => e.key)
        .toSet();
    if (scheduled.isEmpty) return false;

    return shouldSuggestRoutineFlexibility(
      latestHistoryDay: lastNorm,
      today: todayNorm,
      scheduledWeekdays: scheduled,
    );
  }

  Future<void> markRoutineFlexPromptShown() async {
    await _service.setRoutineFlexPromptDate(_todayYmd());
  }

  /// [repeatLastSession]: true면 마지막으로 기록된 A/B와 **같은** 메인 루틴
  Future<void> applyRoutineFlexChoice({required bool repeatLastSession}) async {
    if (!_canEdit || _changingDeload) return;
    _strongliftsRepeatLastSession = repeatLastSession;
    await updateRoutineByDay();
    _strongliftsRepeatLastSession = false;
  }

  /// A/B 양쪽 메인 운동 이름 (보조 운동 필터링에 사용)
  static final Set<String> _allStrongliftsMainNames = {
    ...WorkoutConstants.strongliftsMainA,
    ...WorkoutConstants.strongliftsMainB,
  };

  /// 기록 기반 Stronglifts 5x5 A/B 코스 교차 로직
  /// - workout_history는 date DESC로 조회되므로 첫 행이 가장 최근 날짜
  /// - 날짜는 항상 YYYY-MM-DD로 정규화해 비교 (DB/시간대 차이 대비)
  /// - A-key(벤치) 또는 B-key(OHP) 외에 데드리프트도 B 판별에 사용
  Future<List<Exercise>> _getSmartStrongliftsRoutine(
    List<Exercise> defaultRoutine, {
    bool repeatLastSession = false,
  }) async {
    final history = await _service.getAllHistory();
    if (history.isEmpty) return defaultRoutine;

    final lastDate = _normalizeDateString(history.first['date']);
    if (lastDate.isEmpty) return defaultRoutine;

    final lastExercises = history
        .where((h) => _normalizeDateString(h['date']) == lastDate)
        .map((h) => (h['name']?.toString() ?? '').trim())
        .where((s) => s.isNotEmpty)
        .toSet();

    final routineA = [
      Exercise.initial(id: 's1_a', name: '백 스쿼트', sets: 5, reps: 5, weight: 0),
      Exercise.initial(
          id: 's2_a', name: '플랫 벤치 프레스', sets: 5, reps: 5, weight: 0),
      Exercise.initial(
          id: 's3_a', name: '펜들레이 로우', sets: 5, reps: 5, weight: 0),
    ];
    final routineB = [
      Exercise.initial(id: 's1_b', name: '백 스쿼트', sets: 5, reps: 5, weight: 0),
      Exercise.initial(
          id: 's4_b', name: '오버헤드 프레스 (OHP)', sets: 5, reps: 5, weight: 0),
      Exercise.initial(
          id: 's5_b', name: '컨벤셔널 데드리프트', sets: 1, reps: 5, weight: 0),
    ];

    final bool lastWasA = lastExercises
        .any((e) => WorkoutConstants.strongliftsRoutineAKeys.contains(e));
    final bool lastWasB = lastExercises.any((e) =>
        WorkoutConstants.strongliftsRoutineBKeys.contains(e) ||
        e == '컨벤셔널 데드리프트');

    if (repeatLastSession) {
      if (lastWasA && !lastWasB) {
        return _mergeWithAccessories(routineA, defaultRoutine);
      }
      if (lastWasB && !lastWasA) {
        return _mergeWithAccessories(routineB, defaultRoutine);
      }
      return defaultRoutine;
    }

    if (lastWasA && !lastWasB) {
      return _mergeWithAccessories(routineB, defaultRoutine);
    }
    if (lastWasB && !lastWasA) {
      return _mergeWithAccessories(routineA, defaultRoutine);
    }

    return defaultRoutine;
  }

  /// 메인 루틴(A 또는 B) 뒤에, 사용자가 직접 추가한 보조 운동만 붙임
  /// A/B 양쪽 메인 운동은 모두 제외하여 교차 오염을 방지
  static List<Exercise> _mergeWithAccessories(
    List<Exercise> mainRoutine,
    List<Exercise> dayRoutine,
  ) {
    final accessories = dayRoutine
        .where((e) => !_allStrongliftsMainNames.contains(e.name))
        .toList();
    if (accessories.isEmpty) return mainRoutine;
    return [...mainRoutine, ...accessories];
  }

  /// DB/SharedPreferences 등에서 오는 날짜 값을 YYYY-MM-DD로 통일
  static String _normalizeDateString(dynamic value) {
    if (value == null) return '';
    final s = value.toString().trim();
    if (s.isEmpty) return '';
    final part = s.split(' ').first;
    return part.length >= 10 ? part.substring(0, 10) : part;
  }

  WorkoutSettlement? beginSettlement() {
    if (!_canEdit ||
        _changingTimer ||
        _changingDeload ||
        isFinished ||
        !state.any((e) => e.setStatus.contains(true))) {
      return null;
    }
    final timer = _timer;
    final end = _now();
    final seconds = timer?.elapsedAt(end).inSeconds ?? 0;
    final timing = timer != null && seconds > 0 && end.isAfter(timer.startedAt)
        ? WorkoutTiming(
            start: timer.startedAt,
            end: end,
            elapsedSeconds: seconds,
            intervals: timer.intervalsAt(end))
        : null;
    final settlement = WorkoutSettlement._(
        _userId, _sessionId, _sessionDate, state, isDeloadActive,
        timing: timing);
    _settlement = settlement;
    state = [...state];
    return settlement;
  }

  void endSettlement(WorkoutSettlement settlement) {
    if (!identical(_settlement, settlement) || _savingHistory != null) return;
    _settlement = null;
    if (mounted) state = [...state];
  }

  Future<bool> settleWorkout(WorkoutSettlement settlement) {
    if (!identical(_settlement, settlement)) return Future.value(false);
    return _savingHistory ??=
        _saveHistory(settlement).whenComplete(() => _savingHistory = null);
  }

  Future<void> saveCurrentWorkoutToHistory() async {
    if (_savingHistory != null) {
      await _savingHistory;
      return;
    }
    final settlement = beginSettlement();
    if (settlement == null) return;
    try {
      await settleWorkout(settlement);
    } finally {
      endSettlement(settlement);
    }
  }

  Future<bool> _saveHistory(WorkoutSettlement settlement) async {
    if (settlement.exercises.isEmpty) return false;
    // Persist the id before the SQL commit. Old/legacy caches are upgraded here.
    await _saveCurrentSession();
    final now = settlement.date;
    final List<Map<String, dynamic>> weightHistory = [];
    final List<Map<String, dynamic>> cardioRows = [];
    final measuredCardio = <WorkoutInterval>[];
    var untimedCardioSeconds = 0;
    final progressions = <String, double>{};
    final isDeloadSession = settlement.isDeloadSession;

    for (var ex in settlement.exercises) {
      if (ex.isCardio) {
        for (int i = 0; i < ex.sets; i++) {
          if (!ex.setStatus[i]) continue;
          final int? rpe = ex.setRpe[i];
          final run = ex.runRecords[i];
          final double durationMinutes = run != null
              ? run.seconds / 60
              : (ex.setActualReps[i] ?? ex.setReps[i]).toDouble();
          if (durationMinutes <= 0) {
            throw StateError('완료한 유산소의 실제 운동 시간을 입력해 주세요.');
          }
          if (ex.cardioIntervals[i] case final interval?) {
            measuredCardio.add(interval);
          } else {
            untimedCardioSeconds += (durationMinutes * 60).round();
          }
          if (run != null) {
            cardioRows.add(runHistoryRow(run, ex.name, now, _userId));
            continue;
          }
          cardioRows.add({
            'user_id': _userId,
            'cardio_name': ex.name,
            'duration_minutes': durationMinutes,
            'distance_km': null,
            'calories': null,
            'rpe': rpe?.toDouble(),
            'date': now,
            'source': kCardioSourceManual,
            'external_id': null,
            'synced_at': null,
          });
        }
        continue;
      }

      int successSets = 0;
      int countBelow3 = 0;
      int countBelow8 = 0;

      for (int i = 0; i < ex.sets; i++) {
        if (!ex.setStatus[i]) continue;

        final bool failed = ex.setFailed[i];
        int rpe = ex.setRpe[i] ?? WorkoutConstants.defaultRpe;

        if (!failed) {
          successSets++;
          if (rpe < WorkoutConstants.rpeThresholdForFullIncrement) {
            countBelow3++;
          }
          if (rpe < WorkoutConstants.rpeThresholdForHalfIncrement) {
            countBelow8++;
          }
        }

        weightHistory.add({
          if (ex.setEndedMs[i] != null) '_ended_ms': ex.setEndedMs[i],
          'name': ex.name,
          'sets': i + 1,
          'reps': ex.setActualReps[i] ?? ex.setReps[i],
          'weight': ex.setWeights[i],
          // Keep missing intensity unknown for daily/weekly assessments.
          'rpe': ex.setRpe[i],
          'date': now,
          'is_deload':
              isDeloadSession || ex.calendarDetails?.isScheduledDeload == true
                  ? 1
                  : 0,
          'is_failed': failed ? 1 : 0,
          'is_bodyweight': ex.isBodyweight ? 1 : 0,
        });
      }

      final hasFailures = ex.failedSetCount > 0;
      if (successSets > 0 &&
          !isDeloadSession &&
          ex.calendarDetails?.isScheduledDeload != true &&
          !hasFailures &&
          !ex.isBodyweight) {
        final double maxSetWeight = ex.setWeights
            .asMap()
            .entries
            .where((e) => ex.setStatus[e.key] && !ex.setFailed[e.key])
            .fold(0.0, (prev, e) => e.value > prev ? e.value : prev);
        double newWeight = maxSetWeight > 0 ? maxSetWeight : ex.weight;
        if (ex.id.startsWith('beginner_') ||
            ex.id.startsWith('calendar_import_')) {
          // Starter plans let the athlete choose when to progress. Carry the
          // successful working load forward, including their first entered load.
          if (maxSetWeight > 0 && successSets == ex.sets) {
            progressions[ex.name] = maxSetWeight;
          }
        } else if (countBelow3 >= successSets) {
          newWeight += WorkoutConstants.weightIncrementFull;
          progressions[ex.name] = newWeight;
        } else if (countBelow8 >= successSets) {
          newWeight += WorkoutConstants.weightIncrementHalf;
          progressions[ex.name] = newWeight;
        }
      }
    }

    if (weightHistory.isNotEmpty || cardioRows.isNotEmpty) {
      final timing = WorkoutTiming.fromActivities(
        timer: settlement.timing,
        cardio: measuredCardio,
        untimedCardioSeconds: untimedCardioSeconds,
        hasStrength: weightHistory.any((row) => (row['reps'] as int) > 0),
      );
      final committed = await _service.commitWorkoutSession(
        userId: _userId,
        sessionId: settlement.sessionId,
        date: now,
        exercises: settlement.exercises,
        weightHistory: weightHistory,
        cardioRows: cardioRows,
        progressions: progressions,
        completeDeload: isDeloadSession,
        timing: timing,
      );
      if (!committed &&
          !await _service.isWorkoutSessionCommitted(
              _userId, settlement.sessionId)) {
        return false;
      }
      // The day's history is available before cleanup or review generation.
      if (mounted) _onHistorySaved?.call();
      // The transaction is durable. Cleanup cannot turn this into a failed save:
      // a stale prefs snapshot is recognized by its marker on the next launch.
      try {
        await _service.clearSession();
      } catch (_) {
        // Keep the committed ID in prefs for recovery instead of resaving history.
      }
      _beforeDeload = null;
      _declinedDeload = false;
      isFinished = true;
      deloadRecommendation = isDeloadSession
          ? const DeloadRecommendation.none()
          : await _completedMonitor(settlement.exercises);
      _timer = null;
      if (mounted) state = [];
      return true;
    }
    return false;
  }
}

final workoutProvider =
    StateNotifierProvider<WorkoutNotifier, List<Exercise>>((ref) {
  final service = ref.watch(workoutServiceProvider);
  final deloadService = ref.watch(deloadServiceProvider);
  final userIdentity = ref.watch(userIdentityProvider);
  final notifier = WorkoutNotifier(service, deloadService, userIdentity,
      onHistorySaved: () => ref.invalidate(weeklyWorkoutDaysProvider));
  ref.listen(
      sessionReviewRevisionProvider, (_, __) => notifier._refreshCardio());
  return notifier;
});

// Listen separately so a load update never recreates the workout notifier or
// resets its timer. The session date changes on the app's normal day refresh.
final workoutCardioRestSyncProvider = Provider.autoDispose<void>((ref) {
  final workout = ref.watch(workoutProvider.notifier);
  final today = ref.watch(workoutProvider.select((_) => workout._todayYmd()));
  // The workout tab (and its own day timer) may never have been opened.
  final now = workout._now();
  final midnight = DateTime(now.year, now.month, now.day + 1);
  final timer = Timer(midnight.difference(now), () {
    ref.invalidateSelf();
    workout.refreshForCurrentDate().catchError((Object _) {});
  });
  ref.onDispose(timer.cancel);
  ref.listen(cardioRestProvider(today).future,
      (_, next) => workout._trackCardioRest(today, next),
      fireImmediately: true);
});
