import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/repository_providers.dart';
import '../../../core/presentation/app_card.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/workout_provider.dart';
import '../../exercise_search/presentation/exercise_search_bottom_sheet.dart';
import '../domain/next_set_load_suggestion.dart';
import 'cardio_record_dialog.dart';
import 'next_set_load_dialog.dart';
import 'perceived_effort_picker.dart';
import 'workout_timer_controls.dart';
import 'workout_set_progress.dart';
import '../../deload/presentation/deload_banner_widget.dart';
import '../../deload/presentation/deload_prediction_card.dart';
import '../../routine/domain/exercise.dart';
import '../../routine/application/workout_service.dart';
import '../../routine/presentation/program_selection_screen.dart';
import '../../weekly_report/application/weekly_report_service.dart';
import '../../weekly_report/presentation/weekly_report_screen.dart';
import '../../weekly_report/presentation/workout_progress_screen.dart';
import '../../../core/domain/models/user_profile.dart';
import '../../../core/domain/models/deload_recommendation.dart';
import '../../deload/application/deload_service.dart';
import '../../nutrition/application/nutrition_providers.dart';
import '../../workout_review/application/session_review_providers.dart';
import '../../workout_review/domain/session_review.dart';
import '../../workout_review/domain/session_review_generator.dart';
import '../../workout_review/presentation/session_review_screen.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  Timer? _restTimer;
  Timer? _dayTimer;
  int _remainingSeconds = 0;
  int _selectedRestTime = 180;
  DateTime? _weeklyReportWeek;
  bool _settling = false;
  bool _confirmingFinish = false;
  SessionReview? _recentReview;
  String? _reviewUserId;
  bool _reviewSaved = true;
  final Map<String, bool> _exerciseExpansion = {};
  final _offeredSecondSetLoads =
      <({String owner, String date, String exercise})>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scheduleDayRefresh();
    _checkWeeklyReport();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _maybeOfferRoutineFlexibility());
  }

  /// 주 N회·직장인: 예정일이 여러 번 비어 간 뒤, 스트롱리프트 A/B를 어떻게 잡을지 확인
  Future<void> _maybeOfferRoutineFlexibility() async {
    if (!mounted) return;
    final notifier = ref.read(workoutProvider.notifier);
    try {
      if (!await notifier.shouldOfferRoutineFlexDialog()) return;
    } catch (_) {
      return;
    }
    if (!mounted) return;

    final last =
        await ref.read(workoutServiceProvider).getLatestWorkoutHistoryDate();
    final lastLabel = last != null
        ? '${last.year}-${last.month.toString().padLeft(2, '0')}-${last.day.toString().padLeft(2, '0')}'
        : '';

    if (!mounted) return;
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        title: const Text('오늘의 루틴'),
        content: Text(lastLabel.isEmpty
            ? '다음 루틴을 진행할까요, 직전 루틴을 반복할까요?'
            : '마지막 운동은 $lastLabel이에요. 다음 루틴으로 이어갈까요?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'later'),
            child: const Text('나중에'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'repeat'),
            child: const Text('직전과 동일'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'continue'),
            child: const Text('이어서'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (choice == 'repeat') {
      await notifier.applyRoutineFlexChoice(repeatLastSession: true);
    } else if (choice == 'continue') {
      await notifier.applyRoutineFlexChoice(repeatLastSession: false);
    }
    await notifier.markRoutineFlexPromptShown();
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _restTimer?.cancel();
    _dayTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshDate();
      _checkWeeklyReport();
    } else if (state == AppLifecycleState.paused) {
      unawaited(ref.read(workoutProvider.notifier).checkpointWorkoutTimer());
    }
  }

  void _scheduleDayRefresh() {
    _dayTimer?.cancel();
    final now = DateTime.now();
    final next = DateTime(now.year, now.month, now.day + 1);
    _dayTimer = Timer(next.difference(now), () async {
      await _refreshDate();
      if (mounted) _scheduleDayRefresh();
    });
  }

  Future<void> _refreshDate() async {
    try {
      final notifier = ref.read(workoutProvider.notifier);
      await notifier.ready;
      if (!mounted) return;
      await notifier.refreshForCurrentDate();
    } catch (_) {
      // Keep the existing session on disk if refreshing its date fails.
    }
  }

  Future<void> _checkWeeklyReport() async {
    final userId = ref.read(userIdentityProvider).userId;
    final now = DateTime.now();
    final lastMonday = DateTime(now.year, now.month, now.day)
        .subtract(Duration(days: now.weekday - 1 + 7));
    try {
      final report = await ref
          .read(weeklyReportServiceProvider)
          .getOrGenerateReport(weekStart: lastMonday);
      if (!mounted || ref.read(userIdentityProvider).userId != userId) return;
      setState(() => _weeklyReportWeek = report.metrics.totalSessions > 0 ||
              report.metrics.totalCardioSessions > 0
          ? lastMonday
          : null);
    } catch (_) {
      if (mounted && ref.read(userIdentityProvider).userId == userId) {
        setState(() => _weeklyReportWeek = null);
      }
    }
  }

  bool _checkIsBodyweight(String name) {
    const keywords = ['풀업', '턱걸이', '푸쉬업', '팔굽혀펴기', '딥스', '맨몸', '플랭크'];
    return keywords.any((k) => name.contains(k));
  }

  Future<void> _completeWorkout(List<Exercise> currentExercises) async {
    if (_settling || currentExercises.isEmpty) return;
    final notifier = ref.read(workoutProvider.notifier);
    final settlement = notifier.beginSettlement();
    if (settlement == null) return;
    final snapshot = settlement.exercises;
    final recorded = snapshot.fold<int>(
      0,
      (sum, ex) => sum + ex.setStatus.where((done) => done).length,
    );
    final planned = snapshot.fold<int>(0, (sum, ex) => sum + ex.sets);
    // Lock before awaiting confirmation as well, so rapid taps cannot save twice.
    setState(() {
      _settling = true;
      _confirmingFinish = recorded < planned;
    });
    var historySaved = false;
    try {
      if (recorded < planned) {
        final finish = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('기록한 운동으로 종료할까요?'),
            content: Text(
                '${planned - recorded}세트는 미기록으로 남습니다. 수행한 기록만 저장하고 평가합니다.'),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('계속 운동하기')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('종료하고 평가 보기')),
            ],
          ),
        );
        if (finish != true || !mounted) return;
      }
      setState(() => _confirmingFinish = false);
      final userId = settlement.userId;
      final date = settlement.date;
      final wasDeload = settlement.isDeloadSession;
      // Missing profile/comparison data must not prevent saving actual exercise.
      final contextData = await Future.wait<Object?>([
        ref
            .read(workoutHistoryRepositoryProvider)
            .getAllHistory()
            .catchError((_) => <Map<String, dynamic>>[]),
        ref.read(onboardingProfileProvider.future).catchError((_) => null),
        if (snapshot.any((exercise) => exercise.isCardio))
          ref
              .read(cardioHistoryRepositoryProvider)
              .getHistoryForDateRange('1900-01-01', date)
              .catchError((_) => <Map<String, dynamic>>[])
        else
          Future.value(<Map<String, dynamic>>[]),
      ]);
      if (!mounted || ref.read(userIdentityProvider).userId != userId) return;
      if (!await notifier.settleWorkout(settlement)) {
        throw StateError('정산할 운동 기록이 없습니다.');
      }
      historySaved = true;
      // Refresh calendar markers as soon as the actual records are saved.
      ref.read(nutritionRevisionProvider.notifier).state++;
      ref.invalidate(weeklyReportServiceProvider);
      DeloadRecommendation? fatigue;
      if (!wasDeload) {
        try {
          fatigue = await ref
              .read(deloadServiceProvider)
              .evaluateDeloadNeed(snapshot);
        } catch (_) {
          // The evaluation will explicitly show insufficient fatigue data.
        }
      }
      final review = SessionReviewGenerator.generate(
        date: date,
        exercises: snapshot,
        goal: (contextData[1] as UserProfile?)?.goal,
        fatigue: fatigue,
        isDeloadSession: wasDeload,
        previousHistory: [
          for (final row in contextData[0] as List<Map<String, dynamic>>)
            if (row['user_id'] == userId) row,
          ...contextData[2] as List<Map<String, dynamic>>,
        ],
      );
      var saved = true;
      try {
        await ref.read(sessionReviewRepositoryProvider).save(userId, review);
        ref.read(sessionReviewRevisionProvider.notifier).state++;
      } catch (_) {
        // History is already saved. Do not offer a duplicate history write.
        saved = false;
      }
      if (!mounted || ref.read(userIdentityProvider).userId != userId) return;
      _restTimer?.cancel();
      setState(() {
        _recentReview = review;
        _reviewUserId = userId;
        _reviewSaved = saved;
        _remainingSeconds = 0;
      });
      await Navigator.of(context).push<void>(MaterialPageRoute(
        builder: (_) =>
            SessionReviewScreen(review: review, saved: saved, ownerId: userId),
      ));
      _checkWeeklyReport();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          showCloseIcon: true,
          content: Text(historySaved
              ? '운동 기록은 저장됐지만 평가를 표시하지 못했습니다. 상세 운동 기록을 확인해 주세요.'
              : '운동 기록을 저장하지 못했습니다. 입력한 기록을 확인하고 다시 시도해 주세요.'),
        ));
      }
    } finally {
      notifier.endSettlement(settlement);
      if (historySaved &&
          mounted &&
          ref.read(workoutProvider.notifier) == notifier) {
        await _refreshDate();
      }
      if (mounted) {
        setState(() {
          _settling = false;
          _confirmingFinish = false;
        });
      }
    }
  }

  // --- 운동 추가 및 제어 로직 ---
  Future<void> _showAddExerciseBottomSheet() async {
    final result = await ExerciseSearchBottomSheet.show(context);
    if (result == null || !mounted) return;

    final toAdd = _checkIsBodyweight(result.name)
        ? result.copyWith(
            isBodyweight: true,
            weight: 0,
            setWeights: List.filled(result.sets, 0))
        : result;
    ref.read(workoutProvider.notifier).addExercise(toAdd);
  }

  void _toggleSetStatus(int exIdx, int sIdx, List<Exercise> exercises) {
    if (!ref.read(workoutProvider.notifier).canRecordSets) return;
    final ex = exercises[exIdx];
    if (ex.setStatus[sIdx]) {
      ref.read(workoutProvider.notifier).toggleSet(exIdx, sIdx, null);
    } else {
      if (ex.isCardio) {
        _showCardioTimerPopup(exIdx, sIdx, ex);
      } else {
        _showSetResultChoice(exIdx, sIdx, exercises);
      }
    }
  }

  _SetDialogSession _captureSetDialog(Exercise exercise, int setIndex) {
    final notifier = ref.read(workoutProvider.notifier);
    return _SetDialogSession(notifier, ref.read(userIdentityProvider).userId,
        notifier.sessionDate, exercise, setIndex);
  }

  int? _currentDialogSet(_SetDialogSession session,
      {bool allowRecorded = false}) {
    if (!mounted ||
        ref.read(userIdentityProvider).userId != session.owner ||
        ref.read(workoutProvider.notifier) != session.notifier ||
        session.notifier.sessionDate != session.date ||
        (!allowRecorded && !session.notifier.canRecordSets) ||
        session.notifier.isFinished) {
      return null;
    }
    final current = ref.read(workoutProvider);
    final index = current.indexWhere((ex) => ex.id == session.exercise.id);
    if (index < 0 ||
        !identical(current[index], session.exercise) ||
        session.setIndex >= current[index].sets ||
        (!allowRecorded && current[index].setStatus[session.setIndex])) {
      return null;
    }
    return index;
  }

  String _targetUnit(Exercise exercise) => exercise.targetUnitLabel;

  bool _needsActualCount(Exercise exercise, int setIndex) {
    final details = exercise.calendarDetails;
    if (details == null) return false;
    return (setIndex < details.amrap.length && details.amrap[setIndex]) ||
        (setIndex < details.repMax.length &&
            (details.repMax[setIndex] ?? exercise.setReps[setIndex]) >
                exercise.setReps[setIndex]);
  }

  String _setLoadLabel(Exercise exercise, int setIndex) {
    final details = exercise.calendarDetails;
    final fixed = '${exercise.setWeights[setIndex].toStringAsFixed(1)}kg';
    final perHand = details?.perHand == true ? '한 손 ' : '';
    final minimum = details != null && setIndex < details.minWeights.length
        ? details.minWeights[setIndex]
        : null;
    final maximum = details != null && setIndex < details.maxWeights.length
        ? details.maxWeights[setIndex]
        : null;
    if (minimum == null || maximum == null) return '$perHand$fixed';
    String number(double value) => value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toString();
    final lower =
        minimum == 0 && exercise.isBodyweight ? '맨몸' : number(minimum);
    return '$perHand$lower~${number(maximum)}kg · 설정 $fixed';
  }

  void _showSetResultChoice(int exIdx, int sIdx, List<Exercise> exercises) {
    final ex = exercises[exIdx];
    final session = _captureSetDialog(ex, sIdx);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text('세트 ${sIdx + 1} 결과'),
        content: Text(
            '${_setLoadLabel(ex, sIdx)} × ${ex.targetRepsLabel(sIdx)}${_targetUnit(ex)}를 수행했나요?'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              if (_currentDialogSet(session) == null) return;
              _showFailedRepsDialog(exIdx, sIdx, exercises, session: session);
            },
            child: const Text('실패',
                style:
                    TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              if (_currentDialogSet(session) == null) return;
              if (_needsActualCount(ex, sIdx)) {
                _showCompletedRepsDialog(exIdx, sIdx, exercises, session);
              } else {
                _showRpeAndTimerSequence(exIdx, sIdx, exercises,
                    session: session);
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.successGreen,
              foregroundColor: Colors.white,
            ),
            child:
                const Text('성공', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Future<void> _showCompletedRepsDialog(int exIdx, int sIdx,
      List<Exercise> exercises, _SetDialogSession session) async {
    final ex = exercises[exIdx];
    final actual = await showDialog<int>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ActualSetCountDialog(
        target: '${ex.targetRepsLabel(sIdx)}${_targetUnit(ex)}',
        unit: _targetUnit(ex),
      ),
    );
    if (actual == null || _currentDialogSet(session) == null) return;
    _showRpeAndTimerSequence(exIdx, sIdx, exercises,
        completedReps: actual, session: session);
  }

  void _showFailedRepsDialog(int exIdx, int sIdx, List<Exercise> exercises,
      {_SetDialogSession? session}) {
    final ex = exercises[exIdx];
    final interaction = session ?? _captureSetDialog(ex, sIdx);
    final unit = _targetUnit(ex);
    int actualReps = (ex.setReps[sIdx] - 1).clamp(0, ex.setReps[sIdx]);

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          scrollable: true,
          title: Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.red.shade400),
              const SizedBox(width: 8),
              const Expanded(child: Text('실패 기록')),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '목표: ${ex.targetRepsLabel(sIdx)}$unit',
                style: const TextStyle(color: Colors.black54),
              ),
              const SizedBox(height: 16),
              Text(unit == '회' ? '실제 완료 횟수' : '실제 완료 시간 ($unit)',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    onPressed: () => setDialogState(
                        () => actualReps = (actualReps - 1).clamp(0, 1000000)),
                    icon: const Icon(Icons.remove_circle_outline,
                        color: AppTheme.primaryBlue),
                  ),
                  const SizedBox(width: 16),
                  Text('$actualReps',
                      style: const TextStyle(
                          fontSize: 32, fontWeight: FontWeight.bold)),
                  const SizedBox(width: 16),
                  IconButton(
                    onPressed: () => setDialogState(
                        () => actualReps = (actualReps + 1).clamp(0, 1000000)),
                    icon: const Icon(Icons.add_circle_outline,
                        color: AppTheme.primaryBlue),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('취소')),
            ElevatedButton(
              onPressed: () {
                Navigator.pop(context);
                if (_currentDialogSet(interaction) == null) return;
                _showRpeAndTimerSequence(exIdx, sIdx, exercises,
                    failedReps: actualReps, session: interaction);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.red.shade400,
                foregroundColor: Colors.white,
              ),
              child: const Text('실패 기록'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showCardioTimerPopup(int exIdx, int sIdx, Exercise ex) async {
    final session = _captureSetDialog(ex, sIdx);
    final result = await showDialog<CardioRecord>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          CardioRecordDialog(name: ex.name, plannedMinutes: ex.setReps[sIdx]),
    );
    if (result == null) return;
    final index = _currentDialogSet(session);
    if (index == null) return;
    session.notifier.recordCardioSet(index, sIdx, result.minutes,
        rpe: result.rpe, interval: result.interval);
  }

  void _showRpeAndTimerSequence(int exIdx, int sIdx, List<Exercise> exercises,
      {int? failedReps, int? completedReps, _SetDialogSession? session}) {
    final interaction = session ?? _captureSetDialog(exercises[exIdx], sIdx);
    if (_currentDialogSet(interaction) == null) return;
    final notifier = interaction.notifier;
    final prompt = _targetUnit(interaction.exercise) == '회'
        ? EffortPrompt.repetitions
        : EffortPrompt.hold;
    void record(int? rpe) {
      if (!mounted) return;
      Navigator.pop(context);
      final index = _currentDialogSet(interaction);
      if (index == null) return;
      if (failedReps != null) {
        notifier.failSet(index, sIdx, failedReps, rpe: rpe);
      } else if (completedReps != null) {
        notifier.completeSet(index, sIdx, completedReps, rpe: rpe);
      } else {
        notifier.toggleSet(index, sIdx, rpe);
      }
      final current = ref.read(workoutProvider);
      if (index >= current.length ||
          current[index].id != interaction.exercise.id) {
        return;
      }
      if (sIdx == 0 &&
          canSuggestSecondSetLoad(current[index],
              isDeload: notifier.isDeloadActive) &&
          _offeredSecondSetLoads.add((
            owner: interaction.owner,
            date: interaction.date,
            exercise: current[index].id,
          ))) {
        unawaited(_offerSecondSetLoad(_captureSetDialog(current[index], 1)));
        return;
      }
      if (sIdx < current[index].sets - 1) {
        _showRestTimerPopup(session: _captureSetDialog(current[index], sIdx));
      }
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(
            failedReps == null ? '${exercises[exIdx].name} 완료!' : '실패 세트 강도'),
        content: PerceivedEffortPicker(
          prompt: prompt,
          onSelected: record,
        ),
        actions: [
          TextButton(
              onPressed: () => record(null), child: const Text('강도 입력 건너뛰기'))
        ],
      ),
    );
  }

  Future<void> _offerSecondSetLoad(_SetDialogSession next) async {
    final weight = await showDialog<double>(
      context: context,
      builder: (_) =>
          NextSetLoadDialog(plannedWeight: next.exercise.setWeights[1]),
    );
    final index = _currentDialogSet(next);
    if (index == null ||
        !canSuggestSecondSetLoad(next.exercise,
            isDeload: next.notifier.isDeloadActive)) {
      return;
    }
    if (weight != null) next.notifier.updateSetWeight(index, 1, weight);
    final current = ref.read(workoutProvider)[index];
    _showRestTimerPopup(session: _captureSetDialog(current, 0));
  }

  void _showRestTimerPopup({_SetDialogSession? session}) {
    _remainingSeconds = _selectedRestTime;
    Timer? dialogTimer;
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          dialogTimer?.cancel();
          _restTimer =
              dialogTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
            if (!mounted ||
                !context.mounted ||
                (session != null &&
                    _currentDialogSet(session, allowRecorded: true) == null)) {
              timer.cancel();
              if (context.mounted) Navigator.pop(context);
              return;
            }
            if (_remainingSeconds > 0) {
              if (mounted) setDialogState(() => _remainingSeconds--);
            } else {
              timer.cancel();
              Navigator.pop(context);
            }
          });
          return AlertDialog(
            scrollable: true,
            title: const Center(child: Text('휴식 타이머')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${_remainingSeconds ~/ 60}:${(_remainingSeconds % 60).toString().padLeft(2, '0')}',
                    style: const TextStyle(
                        fontSize: 60,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primaryBlue),
                  ),
                ),
                const SizedBox(height: 20),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  runSpacing: 12,
                  children: [
                    _restOption(setDialogState, '2분', 120),
                    _restOption(setDialogState, '3분', 180),
                    _restOption(setDialogState, '5분', 300),
                  ],
                ),
              ],
            ),
            actions: [
              Center(
                child: TextButton(
                  onPressed: () {
                    _restTimer?.cancel();
                    Navigator.pop(context);
                  },
                  child:
                      const Text('건너뛰기', style: TextStyle(color: Colors.red)),
                ),
              )
            ],
          );
        },
      ),
    ).whenComplete(() => dialogTimer?.cancel());
  }

  Widget _restOption(StateSetter setDialogState, String label, int seconds) {
    bool isSel = _selectedRestTime == seconds;
    return InkWell(
      onTap: () => setDialogState(() {
        _selectedRestTime = seconds;
        _remainingSeconds = seconds;
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: isSel ? AppTheme.primaryBlue : Colors.grey[200],
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(label,
            style: TextStyle(
                color: isSel ? Colors.white : Colors.black,
                fontWeight: FontWeight.bold)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(userIdentityProvider, (previous, next) {
      if (previous?.userId != next.userId) {
        setState(() => _weeklyReportWeek = null);
        _checkWeeklyReport();
      }
    });
    final exercises = ref.watch(workoutProvider);
    final notifier = ref.watch(workoutProvider.notifier);
    final isFinished = notifier.isFinished;
    final deloadRec = notifier.deloadRecommendation;
    final scheduledDeload =
        exercises.any((ex) => ex.calendarDetails?.isScheduledDeload == true);
    final userId = ref.watch(userIdentityProvider).userId;
    final latestReview = ref.watch(latestSessionReviewProvider);
    final review = _reviewUserId == userId && _recentReview != null
        ? _recentReview
        : latestReview.isLoading
            ? null
            : latestReview.valueOrNull;

    final progress = WorkoutSetProgress(exercises);
    final showFinish = !isFinished && progress.recorded > 0;
    // Keep enough room for editing a set in landscape and split screen.
    final pinFinish = showFinish &&
        progress.complete &&
        MediaQuery.sizeOf(context).height >= 540;

    return Scaffold(
      appBar: AppBar(
        title: const Text('내 운동'),
        actions: [
          IconButton(
            tooltip: '루틴 설정',
            icon: const Icon(Icons.list_alt),
            onPressed: _settling
                ? null
                : () => Navigator.of(context).push(MaterialPageRoute<void>(
                      builder: (_) => const ProgramSelectionScreen(),
                    )),
          ),
          IconButton(
            onPressed: _settling
                ? null
                : () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const WorkoutProgressScreen()),
                    ),
            icon: const Icon(Icons.bar_chart_rounded),
            tooltip: '운동 리포트',
          ),
          if (!isFinished)
            IconButton(
                tooltip: '운동 추가',
                onPressed: _settling ? null : _showAddExerciseBottomSheet,
                icon:
                    const Icon(Icons.add_circle, color: AppTheme.primaryBlue)),
        ],
      ),
      bottomNavigationBar: pinFinish
          ? SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: _buildFinishButton(exercises),
              ),
            )
          : null,
      body: AbsorbPointer(
        absorbing: _settling,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16.0),
          child: Column(
            children: [
              if (exercises.isNotEmpty || notifier.timer != null) ...[
                _buildProgressCard(progress, notifier),
                const SizedBox(height: 12),
              ],
              if (exercises.isNotEmpty &&
                  notifier.sessionDate !=
                      DateTime.now().toIso8601String().split('T').first)
                AppCard(
                  title: '이전 회차 이어하기',
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Text(
                      '${notifier.sessionDate}에 시작한 미완료 회차입니다. 종료하면 해당 날짜의 기록으로 저장합니다.'),
                ),
              if (review != null && isFinished)
                _buildReviewEntry(review,
                    ownerId: userId,
                    saved: _reviewUserId != userId || _reviewSaved),
              if (!scheduledDeload &&
                  deloadRec != null &&
                  deloadRec.shouldDeload &&
                  !notifier.declinedSessionDeload)
                DeloadBannerWidget(
                  recommendation: deloadRec,
                  isActive: notifier.isDeloadActive,
                  canChange: notifier.canChangeDeload,
                  onAccept: () async => notifier.startSessionDeload(),
                  onSkip: () async => notifier.skipSessionDeload(),
                ),
              _buildExerciseList(exercises, isFinished, progress.nextIndex),
              if (exercises.isEmpty && !isFinished)
                _buildRestDayBanner()
              else if (isFinished && review == null)
                _buildFinishedBanner()
              else if (showFinish && !pinFinish)
                _buildFinishButton(exercises)
              else if (!isFinished && progress.recorded == 0)
                _buildIncompleteMessage(),
              if (!scheduledDeload &&
                  deloadRec != null &&
                  !deloadRec.shouldDeload &&
                  !notifier.declinedSessionDeload)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: DeloadPredictionCard(recommendation: deloadRec),
                ),
              if (_weeklyReportWeek != null) _buildWeeklyReportBanner(),
              if (review != null && !isFinished)
                _buildReviewEntry(review,
                    ownerId: userId,
                    saved: _reviewUserId != userId || _reviewSaved),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProgressCard(
      WorkoutSetProgress progress, WorkoutNotifier notifier) {
    final comp = progress.recorded;
    final tot = progress.total;
    final complete = progress.complete;
    return AppCard(
      title: '$comp / $tot 세트 기록',
      trailing: AppStatusChip(
        notifier.isFinished
            ? '운동 완료'
            : complete
                ? '기록 완료'
                : notifier.timer?.isRunning == false
                    ? '일시정지 중'
                    : notifier.timer == null
                        ? '시작 전'
                        : '${tot - comp}세트 남음',
        tone: complete ? AppStatusTone.success : AppStatusTone.neutral,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          progress.bar(context),
          if (!notifier.isFinished) ...[
            const SizedBox(height: 8),
            WorkoutTimerControls(
              timer: notifier.timer,
              onCheckpoint: notifier.checkpointWorkoutTimer,
              onToggle: _settling ||
                      notifier.changingTimer ||
                      (tot == 0 && notifier.timer?.isRunning != true)
                  ? null
                  : () => _updateWorkoutTimer(notifier.toggleWorkoutTimer),
              onReset: _settling || notifier.changingTimer
                  ? null
                  : () => _updateWorkoutTimer(notifier.resetWorkoutTimer),
            ),
            if (tot > 0 &&
                !complete &&
                !notifier.changingTimer &&
                notifier.timer?.isRunning != true) ...[
              const SizedBox(height: 10),
              Row(children: [
                Icon(Icons.lock_outline_rounded,
                    size: 18,
                    color: Theme.of(context).colorScheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(
                  notifier.timer == null
                      ? '‘운동 시작’을 눌러 세트를 체크하세요.'
                      : '‘운동 계속’을 눌러 세트를 체크하세요.',
                  style: Theme.of(context).textTheme.bodySmall,
                )),
              ]),
            ],
          ],
        ],
      ),
    );
  }

  Future<void> _updateWorkoutTimer(Future<void> Function() update) async {
    try {
      await update();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('운동 타이머를 저장하지 못했어요. 다시 시도해 주세요.')),
        );
      }
    }
  }

  void _showSetEditDialog(int exIdx, int sIdx, Exercise ex) {
    final session = _captureSetDialog(ex, sIdx);
    double weight = ex.setWeights[sIdx];
    int reps = ex.setReps[sIdx];
    bool applyToRemaining = sIdx < ex.sets - 1;

    showDialog(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          Widget counter(String label, String valueStr, VoidCallback onDec,
              VoidCallback onInc) {
            return Column(
              children: [
                Text(label, style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 4),
                Text(valueStr,
                    style: const TextStyle(
                        fontSize: 22, fontWeight: FontWeight.bold)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: '$label 줄이기',
                      onPressed: onDec,
                      icon: const Icon(Icons.remove_circle_outline,
                          color: AppTheme.primaryBlue),
                    ),
                    IconButton(
                      tooltip: '$label 늘리기',
                      onPressed: onInc,
                      icon: const Icon(Icons.add_circle_outline,
                          color: AppTheme.primaryBlue),
                    ),
                  ],
                ),
              ],
            );
          }

          return AlertDialog(
            scrollable: true,
            title: Text('세트 ${sIdx + 1} 조정'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!ex.isCardio &&
                    (!ex.isBodyweight || ex.calendarDetails != null))
                  counter(
                    ex.calendarDetails?.perHand == true
                        ? '한 손 무게 (kg)'
                        : '무게 (kg)',
                    weight.toStringAsFixed(1),
                    () => setDialogState(
                        () => weight = (weight - 2.5).clamp(0.0, 500.0)),
                    () => setDialogState(() => weight += 2.5),
                  ),
                const SizedBox(height: 16),
                counter(
                  _targetUnit(ex) == '회' ? '횟수' : '시간 (${_targetUnit(ex)})',
                  '$reps',
                  () => setDialogState(() => reps = (reps - 1).clamp(1, 100)),
                  () => setDialogState(() => reps += 1),
                ),
                if (sIdx < ex.sets - 1) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Checkbox(
                        value: applyToRemaining,
                        onChanged: (v) =>
                            setDialogState(() => applyToRemaining = v ?? false),
                      ),
                      const Expanded(child: Text('이후 세트에도 적용')),
                    ],
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('취소')),
              ElevatedButton(
                onPressed: () {
                  final index = _currentDialogSet(session, allowRecorded: true);
                  if (index == null) {
                    Navigator.pop(context);
                    return;
                  }
                  final notifier = session.notifier;
                  if (!ex.isCardio &&
                      (!ex.isBodyweight || ex.calendarDetails != null)) {
                    notifier.updateSetWeight(index, sIdx, weight,
                        applyToRemaining: applyToRemaining);
                  }
                  notifier.updateSetReps(index, sIdx, reps,
                      applyToRemaining: applyToRemaining);
                  Navigator.pop(context);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
                  foregroundColor: Colors.white,
                ),
                child: const Text('확인'),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildSetRow(Exercise ex, int exIdx, int sIdx, bool isFinished) {
    final setRep = ex.setReps[sIdx];
    final isDone = ex.setStatus[sIdx];
    final isFailed = ex.setFailed[sIdx];
    final actual = ex.setActualReps[sIdx] ?? setRep;
    final target = '${ex.targetRepsLabel(sIdx)}${_targetUnit(ex)}';
    final load = _setLoadLabel(ex, sIdx);
    final canDelete = !isFinished && ex.sets > 1;
    final theme = Theme.of(context);
    final tile = LayoutBuilder(builder: (context, constraints) {
      if (_useCompactSets(context, constraints)) {
        return _buildCompactSetRow(ex, exIdx, sIdx, isFinished);
      }
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('${sIdx + 1}세트',
                          style: theme.textTheme.bodyLarge
                              ?.copyWith(fontWeight: FontWeight.bold)),
                      AppStatusChip(
                        isFailed
                            ? '목표 미달'
                            : isDone
                                ? '완료'
                                : '미기록',
                        tone: isFailed
                            ? AppStatusTone.danger
                            : isDone
                                ? AppStatusTone.success
                                : AppStatusTone.neutral,
                      ),
                      if (ex.setRpe[sIdx] != null)
                        Text('RPE ${ex.setRpe[sIdx]}',
                            style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                if (!isFinished)
                  IconButton(
                    key: ValueKey('set_edit_${ex.id}_$sIdx'),
                    tooltip: '${ex.name} ${sIdx + 1}세트 조정',
                    onPressed: () => _showSetEditDialog(exIdx, sIdx, ex),
                    icon: const Icon(Icons.edit_outlined, size: 20),
                  ),
                _setCheckbox(ex, exIdx, sIdx),
              ],
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap:
                  isFinished ? null : () => _showSetEditDialog(exIdx, sIdx, ex),
              borderRadius: BorderRadius.circular(8),
              child: Semantics(
                button: !isFinished,
                label: isFinished ? null : '${ex.name} ${sIdx + 1}세트 조정',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!ex.isCardio) _buildSetMetric('무게', load),
                    _buildSetMetric('목표', target),
                    if (isDone || isFailed)
                      _buildSetMetric('실제', '$actual${_targetUnit(ex)}',
                          emphasized: true, failed: isFailed),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    });

    if (!canDelete) return tile;

    return Dismissible(
      key: ValueKey('${ex.id}_set_$sIdx'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        color: Colors.red.shade400,
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      onDismissed: (_) {
        ref.read(workoutProvider.notifier).removeSetFromExercise(exIdx, sIdx);
      },
      child: tile,
    );
  }

  Widget _setCheckbox(Exercise ex, int exIdx, int sIdx) {
    final notifier = ref.read(workoutProvider.notifier);
    return Checkbox(
      key: ValueKey('set_result_${ex.id}_$sIdx'),
      semanticLabel: '${ex.name} ${sIdx + 1}세트 결과 기록',
      value: ex.setStatus[sIdx],
      onChanged: notifier.canRecordSets
          ? (_) => _toggleSetStatus(exIdx, sIdx, ref.read(workoutProvider))
          : null,
    );
  }

  bool _useCompactSets(BuildContext context, BoxConstraints constraints) =>
      constraints.maxWidth >= 306 &&
      MediaQuery.textScalerOf(context).scale(1) <= 1.15;

  Widget _compactSetColumns({
    required Widget number,
    required Widget load,
    required Widget reps,
    required Widget actions,
  }) =>
      Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(width: 36, child: Center(child: number)),
          const SizedBox(width: 8),
          Expanded(child: load),
          const SizedBox(width: 12),
          Expanded(child: reps),
          SizedBox(width: 96, child: actions),
        ],
      );

  Widget _buildCompactSetHeader(Exercise ex) => LayoutBuilder(
        builder: (context, constraints) {
          if (!_useCompactSets(context, constraints)) {
            return const SizedBox.shrink();
          }
          final style = Theme.of(context).textTheme.bodySmall;
          return Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: _compactSetColumns(
              number: Text('세트', style: style),
              load: Text(ex.isCardio ? '유형' : '중량', style: style),
              reps: Text(ex.isCardio ? '시간' : '횟수', style: style),
              actions: Text('기록', style: style, textAlign: TextAlign.center),
            ),
          );
        },
      );

  Widget _buildCompactSetRow(
      Exercise ex, int exIdx, int sIdx, bool isFinished) {
    final theme = Theme.of(context);
    final done = ex.setStatus[sIdx];
    final failed = ex.setFailed[sIdx];
    final recorded = done || failed;
    final actual = ex.setActualReps[sIdx] ?? ex.setReps[sIdx];
    final target = '${ex.targetRepsLabel(sIdx)}${_targetUnit(ex)}';
    final value = recorded ? '$actual${_targetUnit(ex)}' : target;
    final details = ex.calendarDetails;
    final weight = ex.setWeights[sIdx];
    final weightLabel = weight == weight.roundToDouble()
        ? weight.toInt().toString()
        : weight.toString();
    final hasLoadDetails = details?.perHand == true ||
        (details != null &&
            sIdx < details.minWeights.length &&
            sIdx < details.maxWeights.length &&
            details.minWeights[sIdx] != null &&
            details.maxWeights[sIdx] != null);
    final valueStyle = theme.textTheme.bodyLarge?.copyWith(
        fontWeight: recorded ? FontWeight.bold : FontWeight.w500,
        color: failed ? theme.colorScheme.error : null);
    return Padding(
      key: ValueKey('compact_set_${ex.id}_$sIdx'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _compactSetColumns(
            number: Text('${sIdx + 1}',
                key: ValueKey('set_number_${ex.id}_$sIdx'),
                style: theme.textTheme.bodyLarge),
            load: Text(ex.isCardio ? '유산소' : '${weightLabel}kg',
                key: ValueKey('set_load_${ex.id}_$sIdx'),
                style: theme.textTheme.bodyLarge),
            reps: Semantics(
              label: '${recorded ? '실제' : '목표'} $value',
              child: Text(value,
                  key: ValueKey('set_reps_${ex.id}_$sIdx'), style: valueStyle),
            ),
            actions: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isFinished)
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: IconButton(
                      key: ValueKey('set_edit_${ex.id}_$sIdx'),
                      tooltip: '${ex.name} ${sIdx + 1}세트 조정',
                      padding: EdgeInsets.zero,
                      onPressed: () => _showSetEditDialog(exIdx, sIdx, ex),
                      icon: const Icon(Icons.edit_outlined, size: 20),
                    ),
                  )
                else
                  const SizedBox(width: 48),
                SizedBox(
                  width: 48,
                  height: 48,
                  child: _setCheckbox(ex, exIdx, sIdx),
                ),
              ],
            ),
          ),
          if (recorded || ex.setRpe[sIdx] != null || hasLoadDetails)
            Padding(
              padding: const EdgeInsets.only(left: 44, top: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(children: [
                      if (recorded) ...[
                        TextSpan(
                            text: failed ? '목표 미달' : '완료',
                            style: TextStyle(
                                color: failed
                                    ? theme.colorScheme.error
                                    : theme.colorScheme.secondary,
                                fontWeight: FontWeight.w600)),
                        TextSpan(text: ' · 목표 $target'),
                      ],
                      if (ex.setRpe[sIdx] != null)
                        TextSpan(
                            text:
                                '${recorded ? ' · ' : ''}RPE ${ex.setRpe[sIdx]}'),
                    ]),
                    style: theme.textTheme.bodySmall,
                  ),
                  if (hasLoadDetails)
                    Text(_setLoadLabel(ex, sIdx),
                        style: theme.textTheme.bodySmall),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSetMetric(String label, String value,
      {bool emphasized = false, bool failed = false}) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: MediaQuery.textScalerOf(context).scale(40),
            child: Text(label, style: theme.textTheme.bodySmall),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(value,
                style: theme.textTheme.bodyLarge?.copyWith(
                    fontWeight: emphasized ? FontWeight.bold : FontWeight.w500,
                    color: failed ? theme.colorScheme.error : null)),
          ),
        ],
      ),
    );
  }

  /// Consecutive identical prescriptions share one summary line. Different
  /// weights, rep ranges and AMRAP targets remain separate and explicit.
  List<Widget> _buildPrescriptionSummary(Exercise ex) {
    final groups = <({int count, String prescription})>[];
    for (var index = 0; index < ex.sets; index++) {
      final target = '${ex.targetRepsLabel(index)}${_targetUnit(ex)}';
      final prescription =
          ex.isCardio ? target : '${_setLoadLabel(ex, index)} · $target';
      if (groups.isNotEmpty && groups.last.prescription == prescription) {
        final previous = groups.removeLast();
        groups.add((count: previous.count + 1, prescription: prescription));
      } else {
        groups.add((count: 1, prescription: prescription));
      }
    }
    return groups
        .map((group) => Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${group.count}세트',
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(width: 12),
                  Expanded(child: Text(group.prescription)),
                ],
              ),
            ))
        .toList();
  }

  Widget? _buildExerciseDetails(Exercise ex) {
    final details = ex.calendarDetails;
    final notes = <String>[
      if (details?.amrap.any((value) => value) == true)
        '목표의 + 표시는 가능한 만큼 반복하는 AMRAP입니다.',
      if (details?.perHand == true) '무게는 한 손 기준입니다.',
      if (details?.distanceKm != null) '목표 거리 ${details!.distanceKm}km',
      if (details?.rawText.trim().isNotEmpty == true) details!.rawText,
    ];
    if (notes.isEmpty) return null;
    return ExpansionTile(
      key: ValueKey('exercise_details_${ex.id}'),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(top: 8, bottom: 12),
      title: Text('운동 설명 · 원문', style: Theme.of(context).textTheme.bodySmall),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Text(notes.join('\n\n')),
        ),
      ],
    );
  }

  Future<void> _removeExercise(Exercise exercise) async {
    final notifier = ref.read(workoutProvider.notifier);
    final date = notifier.sessionDate;
    final recorded = Iterable<int>.generate(exercise.sets)
        .where((i) =>
            exercise.setStatus[i] ||
            exercise.setFailed[i] ||
            exercise.setActualReps[i] != null ||
            exercise.setRpe[i] != null)
        .length;
    if (recorded > 0) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('운동을 삭제할까요?'),
          content: Text('${exercise.name} 운동을 삭제하면 기록한 $recorded세트도 삭제됩니다.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('취소'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
                foregroundColor: Theme.of(context).colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('삭제'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    if (ref.read(workoutProvider.notifier) == notifier &&
        notifier.sessionDate == date &&
        ref.read(workoutProvider).any((item) => identical(item, exercise))) {
      notifier.removeExercise(exercise.id);
    }
  }

  Widget _buildExerciseList(
      List<Exercise> exercises, bool isFinished, int firstPending) {
    final activeIndex = exercises.length == 1 ? 0 : firstPending;
    final notifier = ref.read(workoutProvider.notifier);
    final owner = ref.read(userIdentityProvider).userId;
    final profile = ref.watch(onboardingProfileProvider).asData?.value;
    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: exercises.length,
      itemBuilder: (context, idx) {
        final ex = exercises[idx];
        final expansionKey = '$owner:${notifier.sessionDate}:${ex.id}';
        final recorded = ex.completedSetCount;
        final nextSet = notifier.canRecordSets && idx == firstPending
            ? ex.setStatus.indexOf(false)
            : -1;
        final done = recorded == ex.sets;
        final expanded = _exerciseExpansion[expansionKey] ??
            (idx == activeIndex || (recorded > 0 && !done));
        if (!expanded &&
            done &&
            ex.failedSetCount == 0 &&
            ex.calendarDetails?.isScheduledDeload != true) {
          final theme = Theme.of(context);
          return AppCard(
            key: ValueKey('exercise_${ex.id}'),
            margin: const EdgeInsets.only(bottom: 12),
            onTap: () =>
                setState(() => _exerciseExpansion[expansionKey] = true),
            child: Tooltip(
              message: '${ex.name} 세트 펼치기',
              child: Row(children: [
                Icon(Icons.check_circle_outline_rounded,
                    color: theme.colorScheme.secondary),
                const SizedBox(width: 10),
                Expanded(
                    child: Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(ex.name, style: theme.textTheme.titleSmall),
                    Text('$recorded세트 기록', style: theme.textTheme.bodySmall),
                  ],
                )),
                const Icon(Icons.expand_more),
              ]),
            ),
          );
        }
        final details = _buildExerciseDetails(ex);
        return AppCard(
          key: ValueKey('exercise_${ex.id}'),
          margin: const EdgeInsets.only(bottom: 12),
          title: ex.name,
          trailing: IconButton(
            tooltip: '${ex.name} 세트 ${expanded ? '접기' : '펼치기'}',
            onPressed: () =>
                setState(() => _exerciseExpansion[expansionKey] = !expanded),
            icon: Icon(expanded ? Icons.expand_less : Icons.expand_more),
          ),
          footer: !isFinished && expanded
              ? Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.add),
                      label: const Text('세트 추가'),
                      onPressed: () => ref
                          .read(workoutProvider.notifier)
                          .addSetToExercise(idx),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.delete_outline),
                      label: const Text('운동 삭제'),
                      style: TextButton.styleFrom(
                          foregroundColor: Theme.of(context).colorScheme.error),
                      onPressed: () => _removeExercise(ex),
                    ),
                  ],
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('$recorded / ${ex.sets}세트 기록',
                      style: Theme.of(context).textTheme.bodySmall),
                  if (ex.calendarDetails?.isScheduledDeload == true)
                    const AppStatusChip('일정 디로드', tone: AppStatusTone.warning),
                  if (ex.failedSetCount > 0)
                    AppStatusChip('${ex.failedSetCount}세트 미달',
                        tone: AppStatusTone.danger),
                ],
              ),
              if (profile?.level == TrainingLevel.beginner &&
                  !isFinished &&
                  expanded &&
                  recorded == 0 &&
                  ex.calendarDetails == null &&
                  !notifier.isDeloadActive)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    ex.isCardio
                        ? profile?.goal == TrainingGoal.generalFitness
                            ? '목표 강도 · 편안하게 대화할 수 있는 속도'
                            : '목표 강도 · 문장으로 대화할 수 있는 속도'
                        : _targetUnit(ex) == '회'
                            ? '목표 강도 · 같은 자세로 약 3회 더 할 수 있는 여유'
                            : '목표 강도 · 자세를 유지하며 조금 더 버틸 수 있는 여유',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (!expanded && !done) ..._buildPrescriptionSummary(ex),
              if (expanded) ...[
                const SizedBox(height: 12),
                _buildCompactSetHeader(ex),
                for (var sIdx = 0; sIdx < ex.sets; sIdx++) ...[
                  if (sIdx > 0) const Divider(height: 1),
                  if (sIdx == nextSet)
                    Semantics(
                      label: '다음 기록',
                      child: DecoratedBox(
                        key: ValueKey('next_set_${ex.id}_$sIdx'),
                        decoration: BoxDecoration(
                          color:
                              Theme.of(context).colorScheme.secondaryContainer,
                          border: Border(
                              left: BorderSide(
                                  width: 3,
                                  color:
                                      Theme.of(context).colorScheme.secondary)),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: _buildSetRow(ex, idx, sIdx, isFinished),
                      ),
                    )
                  else
                    _buildSetRow(ex, idx, sIdx, isFinished),
                ],
                if (details != null) ...[
                  const Divider(height: 1),
                  details,
                ],
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildFinishButton(List<Exercise> exercises) => SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed:
              _settling || ref.read(workoutProvider.notifier).changingTimer
                  ? null
                  : () => _completeWorkout(exercises),
          icon: _settling && !_confirmingFinish
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.fact_check_outlined),
          label: Text(_confirmingFinish
              ? '종료 확인 중'
              : _settling
                  ? '운동 기록 저장 중'
                  : '운동 종료 · 평가 보기'),
          style: FilledButton.styleFrom(padding: const EdgeInsets.all(16)),
        ),
      );

  Widget _buildIncompleteMessage() => Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          '세트를 하나 이상 기록하면 운동을 종료할 수 있어요.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      );

  Widget _buildReviewEntry(SessionReview review,
          {required String ownerId, required bool saved}) =>
      AppCard(
        title: '최근 운동 평가',
        margin: const EdgeInsets.only(bottom: 12),
        footer: OutlinedButton(
          onPressed: _settling
              ? null
              : () => Navigator.of(context).push<void>(MaterialPageRoute(
                    builder: (_) => SessionReviewScreen(
                      review: review,
                      saved: saved,
                      ownerId: ownerId,
                    ),
                  )),
          child: const Text('평가 카드 보기'),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(review.date),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 8, children: [
              AppStatusChip('성공 ${review.successfulStrengthSets}세트',
                  tone: AppStatusTone.success),
              AppStatusChip('목표 미달 ${review.failedStrengthSets}세트',
                  tone: review.failedStrengthSets > 0
                      ? AppStatusTone.danger
                      : AppStatusTone.neutral),
              if (review.cardioMinutes > 0)
                Text('유산소 ${review.cardioMinutes.toStringAsFixed(0)}분'),
            ]),
          ],
        ),
      );

  Widget _buildWeeklyReportBanner() {
    return GestureDetector(
      onTap: () {
        final week = _weeklyReportWeek;
        if (week == null) return;
        Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => WeeklyReportScreen(weekStart: week)),
        );
        setState(() => _weeklyReportWeek = null);
      },
      child: const AppCard(
        margin: EdgeInsets.only(bottom: 12),
        child: Row(
          children: [
            Icon(Icons.bar_chart_rounded,
                color: AppTheme.primaryBlue, size: 28),
            SizedBox(width: 12),
            Expanded(
              child: Text('지난주 운동 리포트'),
            ),
            Icon(Icons.chevron_right_rounded, color: AppTheme.primaryBlue),
          ],
        ),
      ),
    );
  }

  Widget _buildRestDayBanner() {
    return AppCard(
      title: '예정된 운동이 없어요',
      child: Column(
        children: [
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              icon: const Icon(Icons.add),
              label: const Text('운동 추가'),
              onPressed: _settling ? null : _showAddExerciseBottomSheet,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFinishedBanner() {
    return const AppCard(
      title: '오운완! 오늘 운동 끝',
      trailing: AppStatusChip('완료', tone: AppStatusTone.success),
      child: Icon(Icons.check_circle, color: AppTheme.successGreen, size: 48),
    );
  }
}

/// Pins one dialog sequence to the original account, date and exercise object.
/// Reusing an exercise ID in a newly selected routine cannot receive its result.
class _SetDialogSession {
  final WorkoutNotifier notifier;
  final String owner;
  final String date;
  final Exercise exercise;
  final int setIndex;

  const _SetDialogSession(
      this.notifier, this.owner, this.date, this.exercise, this.setIndex);
}

class _ActualSetCountDialog extends StatefulWidget {
  final String target;
  final String unit;

  const _ActualSetCountDialog({required this.target, required this.unit});

  @override
  State<_ActualSetCountDialog> createState() => _ActualSetCountDialogState();
}

class _ActualSetCountDialogState extends State<_ActualSetCountDialog> {
  final _form = GlobalKey<FormState>();
  final _count = TextEditingController();

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        scrollable: true,
        title: const Text('실제 수행 기록'),
        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('목표: ${widget.target}'),
              const SizedBox(height: 16),
              TextFormField(
                key: const ValueKey('actual-set-count'),
                controller: _count,
                autofocus: true,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: widget.unit == '회'
                      ? '실제 완료 횟수 (회)'
                      : '실제 완료 시간 (${widget.unit})',
                ),
                validator: (text) {
                  final value = int.tryParse(text?.trim() ?? '');
                  if (value == null || value < 0 || value > 1000000) {
                    return '실제 수행값을 0 이상의 정수로 입력해 주세요.';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context), child: const Text('취소')),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.pop(context, int.parse(_count.text.trim()));
            },
            child: const Text('확인하고 기록'),
          ),
        ],
      );
}
