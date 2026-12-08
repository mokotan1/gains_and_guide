import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/repository_providers.dart';
import '../../activity_export/presentation/workout_export_screen.dart';
import '../../weekly_report/application/workout_progress_providers.dart';
import '../../weekly_report/presentation/widgets/strength_progress_panel.dart';
import '../domain/session_review.dart';
import '../domain/session_volume.dart';
import 'session_review_cards.dart';

class SessionReviewScreen extends ConsumerWidget {
  const SessionReviewScreen({
    super.key,
    required this.review,
    this.saved = true,
    required this.ownerId,
  });

  final SessionReview review;
  final bool saved;
  final String ownerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(userIdentityProvider).userId != ownerId) {
      return Scaffold(
        appBar: AppBar(title: const Text('운동 평가')),
        body: const Center(
            child: Text('계정이 변경되었습니다. 현재 계정의 운동 기록에서 평가를 열어 주세요.')),
      );
    }
    final volume = review.recordedStrengthSets > 0
        ? SessionVolume.fromReview(review)
        : null;
    final history = volume == null || volume.routineKey == null
        ? const <SessionVolume>[]
        : ref.watch(sessionVolumeHistoryProvider(review.date)).asData?.value ??
            const <SessionVolume>[];
    return Scaffold(
      appBar: AppBar(title: const Text('운동 평가'), actions: [
        IconButton(
          tooltip: '이 날짜의 운동 기록 공유',
          icon: const Icon(Icons.share_outlined),
          onPressed: DateTime.tryParse(review.date) == null
              ? null
              : () => Navigator.of(context).push<void>(MaterialPageRoute(
                    builder: (_) => WorkoutExportScreen.day(
                        date: DateTime.parse(review.date)),
                  )),
        ),
      ]),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!saved)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    '운동 기록은 저장됐습니다. 이 평가 화면의 보관에 실패해 앱을 다시 열면 평가를 볼 수 없을 수 있습니다.',
                  ),
                ),
              ),
            if (volume != null)
              StrengthProgressPanel(session: volume, history: history),
            SessionReviewCards(review: review),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('내 운동으로 돌아가기'),
            ),
          ],
        ),
      ),
    );
  }
}
