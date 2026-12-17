import 'dart:math';

import '../../../core/constants/deload_constants.dart';
import '../../../core/domain/models/deload_recommendation.dart';
import '../../../core/domain/models/fatigue_signal.dart';
import 'fatigue_score_calculator.dart';

typedef _SetRow = Map<String, dynamic>;

/// One row per recorded set, grouped by exercise and age in calendar days.
class StrengthFatigue {
  static DeloadRecommendation evaluate({
    required List<Map<String, dynamic>> rows,
    required String Function(String) canonicalName,
    required Map<String, bool>? weightedByName,
    required DateTime today,
    required DateTime? lastEnd,
    required CardioLoad? cardio,
  }) {
    final end = lastEnd == null
        ? null
        : DateTime.utc(lastEnd.year, lastEnd.month, lastEnd.day);
    final byExercise = <String, Map<int, List<_SetRow>>>{};
    final sets = List.filled(DeloadConstants.strengthWindowDays, 0);
    for (final row in rows) {
      final date = row['date'];
      final name = row['name'];
      if (row['is_deload'] == 1 ||
          date is! String ||
          date.length < 10 ||
          name is! String) {
        continue;
      }
      final day = DateTime.tryParse('${date.substring(0, 10)}T00:00:00Z');
      if (day == null || (end != null && !day.isAfter(end))) continue;
      final age = today.difference(day).inDays;
      if (age < 0 || age >= DeloadConstants.strengthWindowDays) continue;
      final key = canonicalName(name);
      if (key.isEmpty ||
          (weightedByName != null && !weightedByName.containsKey(key))) {
        continue;
      }
      final reps = row['reps'];
      if (!(reps is num && reps.isFinite && reps > 0) &&
          row['is_failed'] != 1) {
        continue;
      }
      sets[sets.length - 1 - age]++;
      ((byExercise[key] ??= {})[age] ??= []).add(row);
    }
    if (byExercise.isEmpty) {
      return DeloadRecommendation.none(cardio: cardio);
    }

    // The cycle has no baseline before the first deload. Keep the relative
    // weights of the other three indicators, even when an RPE is missing.
    final scale = end == null ? 1 / (1 - DeloadConstants.weightTimeBased) : 1.0;
    FatigueSignal adjusted(FatigueSignal signal, int age, {String? name}) {
      if (!signal.hasData) return signal;
      final factor = FatigueScoreCalculator.recency(age);
      return FatigueSignal(
        type: signal.type,
        weight: signal.weight * scale,
        score: signal.score * factor,
        reason: [
          if (name != null) name,
          signal.reason,
          if (factor < 1) '$age일 휴식 반영',
        ].join(' · '),
      );
    }

    final rpes = <num>[];
    var rpeAge = DeloadConstants.strengthWindowDays;
    final outcomes = <int, List<int>>{};
    var plateau = FatigueScoreCalculator.calculatePlateau([]);
    var restDays = DeloadConstants.strengthWindowDays;
    for (final entry in byExercise.entries) {
      final days = entry.value.keys.toList()..sort();
      restDays = min(restDays, days.first);
      final weights = <double>[];
      int? weightAge;
      for (final (index, age) in days.indexed) {
        double best = 0;
        for (final row in entry.value[age]!) {
          final rpe = row['rpe'];
          if (index < DeloadConstants.rpeLookbackSessions &&
              rpe is num &&
              rpe >= 1 &&
              rpe <= 10) {
            rpes.add(rpe);
            rpeAge = min(rpeAge, age);
          }
          final failed = row['is_failed'];
          if (failed == 0 || failed == 1) {
            (outcomes[age] ??= []).add(failed == 1 ? 1 : 0);
          }
          final weight = row['weight'];
          final reps = row['reps'];
          if ((weightedByName?[entry.key] ?? true) &&
              row['is_bodyweight'] != 1 &&
              failed != 1 &&
              reps is num &&
              reps > 0 &&
              weight is num &&
              weight.isFinite &&
              weight > best) {
            best = weight.toDouble();
          }
        }
        // Compare one successful working weight per day, never a planned
        // increase, a failed attempt, or two sets from the same workout.
        if (best > 0 &&
            weights.length < DeloadConstants.plateauLookbackEntries) {
          weightAge ??= age;
          weights.add(best);
        }
      }
      if (weights.length >= 2) {
        final signal = adjusted(
            FatigueScoreCalculator.calculatePlateau(weights), weightAge!,
            name: entry.key);
        if (!plateau.hasData || signal.score > plateau.score) plateau = signal;
      }
    }
    final days = outcomes.keys.toList()..sort();
    final attempts = days
        .take(DeloadConstants.failureLookbackSessions)
        .expand((age) => outcomes[age]!)
        .toList();
    return FatigueScoreCalculator.evaluate(
        [
          adjusted(FatigueScoreCalculator.calculateRpeFatigue(rpes), rpeAge),
          plateau,
          adjusted(
              FatigueScoreCalculator.calculateTimeBased(
                  lastDeloadEnd: end, now: today),
              restDays),
          adjusted(
              FatigueScoreCalculator.calculateFailureRate(
                completedSets: attempts.where((v) => v == 0).length,
                totalSets: attempts.length,
              ),
              days.firstOrNull ?? restDays),
        ],
        cardio: cardio,
        restDays: restDays,
        strength: (
          exercises: byExercise.length,
          dailySets: List<int>.unmodifiable(sets)
        ));
  }
}
