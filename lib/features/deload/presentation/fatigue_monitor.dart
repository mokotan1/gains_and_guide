import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/domain/models/deload_recommendation.dart';
import '../../weekly_report/application/workout_progress_providers.dart';
import '../application/deload_service.dart';
import 'deload_prediction_card.dart';

class FatigueMonitor extends ConsumerStatefulWidget {
  const FatigueMonitor(
      {super.key, required this.session, required this.finished});
  final DeloadRecommendation? session;
  final bool finished;

  @override
  ConsumerState<FatigueMonitor> createState() => _FatigueMonitorState();
}

class _FatigueMonitorState extends ConsumerState<FatigueMonitor> {
  bool _routine = false;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final end = progressDate(now);
    final all = ref.watch(overallStrengthProvider(end)).asData?.value;
    final session = widget.session;
    final records = ref.watch(recentCardioProvider(end)).asData?.value;
    final cardio =
        records == null ? session?.cardio : rollingCardioLoad(now, records);
    final canChoose =
        all?.hasTrainingData == true && session?.hasTrainingData == true;
    final overall = all?.hasTrainingData == true && !(canChoose && _routine);
    final selected = overall ? all : session;
    if (selected?.hasTrainingData != true &&
        cardio == null &&
        (widget.finished || session == null)) {
      return const SizedBox.shrink();
    }
    final rec = selected?.withCardio(cardio) ??
        DeloadRecommendation.none(cardio: cardio, cardioOnly: true);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: DeloadPredictionCard(
        recommendation: rec,
        overall: overall,
        onScope:
            canChoose ? (routine) => setState(() => _routine = routine) : null,
      ),
    );
  }
}
