import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/deload_constants.dart';
import '../../../core/domain/models/deload_recommendation.dart';
import '../../../core/domain/models/fatigue_signal.dart';
import '../../../core/domain/repositories/deload_repository.dart';
import '../../../core/domain/repositories/progression_repository.dart';
import '../../../core/domain/repositories/workout_history_repository.dart';
import '../../../core/providers/repository_providers.dart';
import '../../routine/domain/exercise.dart';
import '../domain/fatigue_score_calculator.dart';

/// Repository 데이터를 수집 → FatigueScoreCalculator 에 전달 → 결과 반환
class DeloadService {
  final WorkoutHistoryRepository _historyRepo;
  final ProgressionRepository _progressionRepo;
  final DeloadRepository _deloadRepo;

  DeloadService(this._historyRepo, this._progressionRepo, this._deloadRepo);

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

    final isInDeload = await _deloadRepo.isCurrentlyInDeload();
    if (isInDeload) return const DeloadRecommendation.none();

    final lastEnd = await _deloadRepo.getLastDeloadEndDate();
    if (lastEnd != null) {
      final recent = await _historyRepo.getRecentSessions(
        2,
        excludeDeload: true,
      );
      final normalSessions = recent
          .where((row) => _isAfterDeload(row, lastEnd))
          .map((row) => (row['date'] as String).substring(0, 10))
          .toSet();
      if (normalSessions.length < 2) {
        return const DeloadRecommendation.none();
      }
    }

    final signals = <FatigueSignal>[];

    signals.add(await _collectRpeSignal(exercises, lastEnd));
    signals.add(await _collectPlateauSignal(exercises, lastEnd));
    signals.add(await _collectTimeBasedSignal(lastEnd));
    signals.add(await _collectFailureSignal(lastEnd));

    return FatigueScoreCalculator.evaluate(signals);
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

    final now = DateTime.now();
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

  // 기록은 날짜 단위 세션이므로 종료일의 데이터까지 제외한다.
  // 시각이 없는 기존 기록에도 같은 기준을 적용한다.
  bool _isAfterDeload(Map<String, dynamic> row, DateTime? lastEnd) {
    if (lastEnd == null) return true;
    final value = row['date'];
    if (value is! String) return false;
    final date = DateTime.tryParse(value);
    if (date == null) return false;
    final sessionDay = DateTime(date.year, date.month, date.day);
    final endDay = DateTime(lastEnd.year, lastEnd.month, lastEnd.day);
    return sessionDay.isAfter(endDay);
  }

  // ---------------------------------------------------------------------------
  // Private signal collectors
  // ---------------------------------------------------------------------------

  Future<FatigueSignal> _collectRpeSignal(
    List<Exercise> exercises,
    DateTime? lastEnd,
  ) async {
    final allRpes = <int>[];
    for (final ex in exercises) {
      if (ex.isCardio) continue;
      final rows = await _historyRepo.getRecentSessionsByExercise(
        ex.name,
        DeloadConstants.rpeLookbackSessions,
        excludeDeload: true,
      );
      for (final row in rows.where((row) => _isAfterDeload(row, lastEnd))) {
        final rpe = row['rpe'];
        if (rpe is int) allRpes.add(rpe);
      }
    }
    return FatigueScoreCalculator.calculateRpeFatigue(allRpes);
  }

  Future<FatigueSignal> _collectPlateauSignal(
    List<Exercise> exercises,
    DateTime? lastEnd,
  ) async {
    double maxScore = 0;
    FatigueSignal? worst;

    for (final ex in exercises) {
      if (ex.isCardio || ex.isBodyweight) continue;
      final recentProgressions = await _progressionRepo.getRecentProgressions(
        ex.name,
        DeloadConstants.plateauLookbackEntries,
      );
      final progressions = recentProgressions
          .where((row) => _isAfterDeload(row, lastEnd))
          .toList();
      if (progressions.length < 2) continue;

      final weights =
          progressions.map((r) => (r['weight'] as num).toDouble()).toList();
      final signal = FatigueScoreCalculator.calculatePlateau(weights);
      if (worst == null || signal.score > maxScore) {
        maxScore = signal.score;
        worst = signal;
      }
    }

    return worst ??
        const FatigueSignal(
          type: FatigueSignalType.plateau,
          score: 0,
          weight: DeloadConstants.weightPlateau,
          reason: '프로그레션 데이터 부족',
          hasData: false,
        );
  }

  Future<FatigueSignal> _collectTimeBasedSignal(DateTime? lastEnd) async {
    return FatigueScoreCalculator.calculateTimeBased(
      lastDeloadEnd: lastEnd,
      now: DateTime.now(),
    );
  }

  /// 명시적인 세트 실패 여부만 집계한다. 과거 NULL 행은 추정하지 않는다.
  Future<FatigueSignal> _collectFailureSignal(DateTime? lastEnd) async {
    final recentRows = await _historyRepo.getRecentSessions(
      DeloadConstants.failureLookbackSessions,
      excludeDeload: true,
    );
    final rows = recentRows
        .where((row) =>
            _isAfterDeload(row, lastEnd) &&
            (row['is_failed'] == 0 || row['is_failed'] == 1))
        .toList();
    if (rows.isEmpty) {
      return FatigueScoreCalculator.calculateFailureRate(
        completedSets: 0,
        totalSets: 0,
      );
    }

    int totalSets = rows.length;
    int failedSets = rows.where((r) => r['is_failed'] == 1).length;
    int successSets = totalSets - failedSets;

    return FatigueScoreCalculator.calculateFailureRate(
      completedSets: successSets,
      totalSets: totalSets,
    );
  }
}

final deloadServiceProvider = Provider<DeloadService>((ref) {
  return DeloadService(
    ref.watch(workoutHistoryRepositoryProvider),
    ref.watch(progressionRepositoryProvider),
    ref.watch(deloadRepositoryProvider),
  );
});
