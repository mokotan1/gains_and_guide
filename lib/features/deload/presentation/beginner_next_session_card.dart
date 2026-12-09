import 'package:flutter/material.dart';
import '../../../core/constants/deload_constants.dart';
import '../../../core/domain/models/deload_recommendation.dart';
import '../../routine/domain/beginner_program_catalog.dart';
import '../../routine/domain/exercise.dart';

// Build the catalog once, rather than recreate every prescription on home rebuilds.
final _programsById = {for (final p in beginnerPrograms()) p.id: p};
final _exerciseProgramId = RegExp(r'^(beginner_[a-z]+)_d\d+_');

WeeklyProgram? beginnerProgramFor(Iterable<Exercise> exercises) {
  for (final exercise in exercises) {
    final match = _exerciseProgramId.firstMatch(exercise.id);
    if (match != null) return _programsById[match.group(1)];
  }
  return null;
}

String beginnerNextSessionTip(
    WeeklyProgram program, DeloadRecommendation? recommendation,
    {bool isDeloadActive = false}) {
  if (isDeloadActive) return program.high;
  // Time alone (including the default score without deload history) cannot
  // establish that a beginner is ready to progress.
  if (recommendation == null || !recommendation.hasTrainingData) {
    return '기록을 쌓으며 현재 기준을 유지하세요. 운동 후 수행과 RPE를 기록하면 다음 회차 판단에 도움이 됩니다.';
  }
  final score = recommendation.totalScore;
  if (score >= DeloadConstants.fatigueScoreThreshold) return program.high;
  if (score >= 40) return program.mild;
  return program.stable;
}

class BeginnerNextSessionCard extends StatelessWidget {
  final WeeklyProgram program;
  final DeloadRecommendation? recommendation;
  final bool isDeloadActive;

  const BeginnerNextSessionCard({
    super.key,
    required this.program,
    required this.recommendation,
    this.isDeloadActive = false,
  });

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${program.level} · 다음 회차 팁',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text(beginnerNextSessionTip(program, recommendation,
                  isDeloadActive: isDeloadActive)),
              const SizedBox(height: 4),
              const Text(
                  '안내만 제공하며 자동 변경하지 않습니다. 구체적인 무게·횟수·시간은 다음 운동에서 직접 선택하세요.',
                  style: TextStyle(fontSize: 12)),
            ],
          ),
        ),
      );
}
