import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/deload_constants.dart';
import '../../../core/data/exercise_name_ko.dart';
import '../../../core/domain/models/deload_recommendation.dart';
import '../../../core/domain/repositories/cardio_history_repository.dart';
import '../../../core/domain/repositories/deload_repository.dart';
import '../../../core/domain/repositories/workout_history_repository.dart';
import '../../../core/providers/repository_providers.dart';
import '../../routine/domain/exercise.dart';
import '../../weekly_report/application/workout_progress_providers.dart';
import '../../weekly_report/domain/cardio_progress.dart';
import '../../workout_review/application/session_review_providers.dart';
import '../domain/strength_fatigue.dart';

/// Repository 데이터를 수집 → FatigueScoreCalculator 에 전달 → 결과 반환
class DeloadService {
  final WorkoutHistoryRepository _historyRepo;
  final CardioHistoryRepository? _cardioRepo;
  final Future<List<CardioMeasurement>> Function(String)? _readCardio;
  final DateTime Function() _now;
  final DeloadRepository _deloadRepo;

  DeloadService(this._historyRepo, this._deloadRepo,
      {CardioHistoryRepository? cardioRepo,
      DateTime Function()? now,
      Future<List<CardioMeasurement>> Function(String)? readCardio})
      : _cardioRepo = cardioRepo,
        _readCardio = readCardio,
        _now = now ?? DateTime.now;

  /// DB에 remaining_sessions > 0인 레코드가 존재하는지 확인
  Future<bool> isCurrentlyInDeload() => _deloadRepo.isCurrentlyInDeload();

  /// 진행 중인 디로드의 reductionRatio를 포함한 DeloadRecommendation 반환.
  /// 활성 디로드가 없으면 null.
  Future<DeloadRecommendation?> getActiveDeloadRecommendation() async {
    final record = await _deloadRepo.getActiveDeloadRecord();
    if (record == null) return null;

    return DeloadRecommendation(
      shouldDeload: true,
      totalScore: (record['fatigue_score'] as num).toDouble(),
      signals: const [],
      restoredScore: true,
      cardio: await recentCardio(),
      reductionRatio: DeloadConstants.deloadWeightReductionRatio,
      cycleSessions: (record['remaining_sessions'] as num).toInt(),
      summary: (record['reason'] as String?) ?? '',
    );
  }

  /// 현재 운동 목록을 기반으로 디로드 필요 여부를 종합 평가
  Future<DeloadRecommendation> evaluateDeloadNeed(
    List<Exercise> exercises,
  ) async {
    if (exercises.isEmpty) return const DeloadRecommendation.none();
    final today = _today();
    final cardio = await recentCardio();
    final strength = exercises.where((e) => !e.isCardio).toList();
    if (strength.isEmpty) {
      return DeloadRecommendation.none(cardio: cardio, cardioOnly: true);
    }
    if (await _deloadRepo.isCurrentlyInDeload() ||
        exercises.any((e) => e.calendarDetails?.isScheduledDeload == true)) {
      return DeloadRecommendation.none(cardio: cardio);
    }

    final names = <String, bool>{};
    for (final ex in strength) {
      final key = ExerciseNameKo.canonicalProgressionName(ex.name);
      names[key] = (names[key] ?? false) || !ex.isBodyweight;
    }
    return _strength(today, names, cardio);
  }

  // An overview never changes which exercises qualify for a session deload.
  Future<DeloadRecommendation> overallStrength() async {
    if (await _deloadRepo.isCurrentlyInDeload()) {
      return const DeloadRecommendation.none();
    }
    return _strength(_today(), null, null);
  }

  Future<DeloadRecommendation> _strength(
      DateTime today, Map<String, bool>? names, CardioLoad? cardio) async {
    final lastEnd = await _deloadRepo.getLastDeloadEndDate();
    if (lastEnd != null) {
      // Count the two return days independently of the rolling fatigue window.
      final recent =
          await _historyRepo.getRecentSessions(2, excludeDeload: true);
      final dates = recent
          .map((row) => row['date'])
          .whereType<String>()
          .where((date) => date.length >= 10)
          .map((date) => date.substring(0, 10))
          .where((date) =>
              date.compareTo(_ymd(lastEnd)) > 0 &&
              date.compareTo(_ymd(today)) <= 0)
          .toSet();
      if (dates.length < 2) return DeloadRecommendation.none(cardio: cardio);
    }
    final start = today
        .subtract(const Duration(days: DeloadConstants.strengthWindowDays - 1));
    final rows =
        await _historyRepo.getHistoryForDateRange(_ymd(start), _ymd(today));
    return StrengthFatigue.evaluate(
      rows: rows,
      canonicalName: ExerciseNameKo.canonicalProgressionName,
      weightedByName: names,
      today: today,
      lastEnd: lastEnd,
      cardio: cardio,
    );
  }

  // Local calendar days represented at UTC midnight, without a DST offset.
  DateTime _today() {
    final now = _now();
    return DateTime.utc(now.year, now.month, now.day);
  }

  String _ymd(DateTime day) => day.toIso8601String().substring(0, 10);

  Future<CardioLoad?> recentCardio() async {
    final today = _today();
    final start = today
        .subtract(const Duration(days: DeloadConstants.cardioWindowDays - 1));
    try {
      if (_readCardio != null) {
        return rollingCardioLoad(today, await _readCardio(_ymd(today)));
      }
      final repo = _cardioRepo;
      if (repo == null) return null;
      final rows = await repo.getHistoryForDateRange(_ymd(start), _ymd(today));
      return rollingCardioLoad(today, [
        for (final row in rows)
          CardioMeasurement(
              key: '${row['id']}',
              date: row['date'] as String,
              activity: row['cardio_name'] as String? ?? '',
              minutes: (row['duration_minutes'] as num?)?.toDouble(),
              rpe: (row['rpe'] as num?)?.toDouble())
      ]);
    } catch (_) {
      // Cardio is independent. A failed sync/read must not hide a saved score.
      return null;
    }
  }

  /// 디로드 무게를 적용한 운동 리스트 반환
  List<Exercise> applyDeload(
    List<Exercise> exercises,
    DeloadRecommendation rec,
  ) {
    if (!rec.shouldDeload) return exercises;

    return exercises.map((ex) {
      if (ex.isCardio || ex.isBodyweight) {
        int reducedReps(int reps) =>
            (reps * rec.reductionRatio).floor().clamp(1, reps > 0 ? reps : 1);
        return ex.copyWith(
          reps: reducedReps(ex.reps),
          setReps: ex.setReps.map(reducedReps).toList(),
        );
      }
      // 세트별 입력을 유지하고 0.5kg 단위로 내림해 작은 중량도 늘지 않게 한다.
      double reducedWeight(double weight) =>
          (weight * rec.reductionRatio * 2).floor() / 2;
      return ex.copyWith(
        weight: reducedWeight(ex.weight),
        setWeights: ex.setWeights.map(reducedWeight).toList(),
      );
    }).toList();
  }

  /// 디로드 이력을 DB에 기록 (이미 진행 중인 디로드가 있으면 중복 삽입 방지)
  Future<void> recordDeload(DeloadRecommendation rec) async {
    final alreadyInDeload = await _deloadRepo.isCurrentlyInDeload();
    if (alreadyInDeload) return;

    final now = _now();
    await _deloadRepo.saveDeloadRecord(
      startDate: now,
      endDate: now,
      reason: rec.summary,
      fatigueScore: rec.totalScore,
      cycleSessions: rec.cycleSessions,
    );
  }

  /// 선택한 디로드 운동 완료 시 호출하여 활성 사이클을 완료 처리
  Future<void> completeDeloadSession() async {
    await _deloadRepo.decrementDeloadSession();
  }

  /// 사용자가 일반 운동으로 복귀할 때 활성 사이클을 즉시 종료한다.
  Future<void> endActiveDeload() => _deloadRepo.endActiveDeload();
}

final deloadServiceProvider = Provider<DeloadService>((ref) {
  return DeloadService(
    ref.watch(workoutHistoryRepositoryProvider),
    ref.watch(deloadRepositoryProvider),
    readCardio: (end) => ref.read(recentCardioProvider(end).future),
  );
});

final overallStrengthProvider = FutureProvider.autoDispose
    .family<DeloadRecommendation, String>((ref, date) {
  ref.watch(sessionReviewRevisionProvider);
  ref.watch(userIdentityProvider);
  return ref.watch(deloadServiceProvider).overallStrength();
});

CardioLoad? rollingCardioLoad(DateTime today, List<CardioMeasurement> records) {
  const count = DeloadConstants.cardioWindowDays;
  final end = DateTime.utc(today.year, today.month, today.day);
  final days = List<CardioDay>.generate(
      count,
      (i) => (
            date: end.subtract(Duration(days: count - 1 - i)),
            minutes: 0.0,
            load: 0.0,
            unratedMinutes: 0.0
          ));
  var intervals = 0, rated = 0;
  for (final record in records) {
    final minutes = record.minutes;
    if (minutes == null ||
        !minutes.isFinite ||
        minutes <= 0 ||
        record.date.length < 10) {
      continue;
    }
    final day = DateTime.tryParse('${record.date.substring(0, 10)}T00:00:00Z');
    if (day == null) continue;
    final index = count - 1 - end.difference(day).inDays;
    if (index < 0 || index >= count) continue;
    final current = days[index];
    final rpe = record.rpe;
    final hasRpe = rpe != null && rpe >= 1 && rpe <= 10;
    intervals++;
    if (hasRpe) rated++;
    days[index] = (
      date: day,
      minutes: current.minutes + minutes,
      load: current.load + (hasRpe ? minutes * rpe : 0),
      unratedMinutes: current.unratedMinutes + (hasRpe ? 0 : minutes)
    );
  }
  if (intervals == 0) return null;
  return CardioLoad(
      minutes: days.fold(0.0, (sum, d) => sum + d.minutes),
      load: days.fold(0.0, (sum, d) => sum + d.load),
      rated: rated,
      intervals: intervals,
      days: List.unmodifiable(days));
}
