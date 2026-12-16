import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/constants/cardio_source.dart';
import '../../../core/constants/health_sync_constants.dart';
import '../../../core/providers/repository_providers.dart';
import '../../activity_export/presentation/workout_export_screen.dart';
import '../../workout_review/application/session_review_providers.dart';
import '../../workout_review/presentation/session_review_screen.dart';
import '../data/workout_log_repository.dart';
import '../../running/domain/run_record.dart';
import '../../running/presentation/run_details.dart';

final _daysProvider =
    FutureProvider.autoDispose<List<WorkoutDaySummary>>((ref) {
  ref.watch(sessionReviewRevisionProvider);
  final userId = ref.watch(userIdentityProvider).userId;
  return ref.watch(workoutLogRepositoryProvider).getDays(userId);
});

final _dayProvider =
    FutureProvider.autoDispose.family<WorkoutDayDetails, String>(
  (ref, date) {
    ref.watch(sessionReviewRevisionProvider);
    final userId = ref.watch(userIdentityProvider).userId;
    return ref.watch(workoutLogRepositoryProvider).getDay(userId, date);
  },
);

final _number = NumberFormat('#,##0.##', 'ko');

String _dateLabel(String date) {
  final day = DateTime.tryParse(date);
  if (day == null) return date;
  const weekdays = ['월', '화', '수', '목', '금', '토', '일'];
  return '${day.year}년 ${day.month}월 ${day.day}일 (${weekdays[day.weekday - 1]})';
}

class WorkoutHistoryListScreen extends ConsumerWidget {
  const WorkoutHistoryListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('운동 기록'), actions: [
        IconButton(
          tooltip: 'CSV 내보내기',
          icon: const Icon(Icons.file_download_outlined),
          onPressed: () => Navigator.of(context).push<void>(MaterialPageRoute(
            builder: (_) => const WorkoutExportScreen.csv(),
          )),
        ),
      ]),
      body: ref.watch(_daysProvider).when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) =>
                _LoadError(onRetry: () => ref.invalidate(_daysProvider)),
            data: (days) => RefreshIndicator(
              onRefresh: () async {
                // 새 조회의 오류는 위의 오류 화면에서 처리한다.
                await ref
                    .refresh(_daysProvider.future)
                    .then<void>((_) {}, onError: (Object _) {});
              },
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  if (days.isEmpty)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                          child: Text('운동을 정산하거나 유산소를 동기화하면\n이곳에서 기록을 볼 수 있어요.',
                              textAlign: TextAlign.center)),
                    )
                  else
                    SliverList.separated(
                      itemCount: days.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final day = days[index];
                        final summary = [
                          if (day.strengthSets > 0) '근력 ${day.strengthSets}세트',
                          if (day.cardioSessions > 0)
                            '유산소 ${_number.format(day.cardioMinutes)}분',
                        ];
                        return ListTile(
                          title: Text(_dateLabel(day.date)),
                          subtitle: Text(summary.join(' · ')),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.of(context)
                              .push(MaterialPageRoute<void>(
                            builder: (_) => WorkoutHistoryDetailScreen(
                                sessionDate: day.date),
                          )),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
    );
  }
}

class WorkoutHistoryDetailScreen extends ConsumerWidget {
  const WorkoutHistoryDetailScreen({super.key, required this.sessionDate});

  final String sessionDate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = _dayProvider(sessionDate);
    final ownerId = ref.watch(userIdentityProvider).userId;
    final review = ref.watch(sessionReviewForDateProvider(sessionDate));
    final datedReview = review.isLoading ? null : review.valueOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(_dateLabel(sessionDate)), actions: [
        IconButton(
          tooltip: '이 날짜의 상세 기록 공유',
          icon: const Icon(Icons.share_outlined),
          onPressed: DateTime.tryParse(sessionDate) == null
              ? null
              : () => Navigator.of(context).push<void>(MaterialPageRoute(
                    builder: (_) => WorkoutExportScreen.day(
                        date: DateTime.parse(sessionDate)),
                  )),
        ),
      ]),
      body: ref.watch(provider).when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, __) =>
                _LoadError(onRetry: () => ref.invalidate(provider)),
            data: (day) {
              if (day.strength.isEmpty && day.cardio.isEmpty) {
                return const Center(child: Text('이 날짜에 기록이 없습니다.'));
              }
              return ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  if (datedReview != null)
                    Card(
                        child: ListTile(
                      leading: const Icon(Icons.assessment_outlined),
                      title: const Text('이 날짜의 운동 평가'),
                      subtitle: Text(datedReview.performanceSummary),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () =>
                          Navigator.of(context).push<void>(MaterialPageRoute(
                        builder: (_) => SessionReviewScreen(
                            review: datedReview, ownerId: ownerId),
                      )),
                    )),
                  if (review.hasError)
                    TextButton(
                      onPressed: () => ref.invalidate(
                          sessionReviewForDateProvider(sessionDate)),
                      child: const Text('운동 평가 다시 불러오기'),
                    ),
                  if (day.strength.isNotEmpty) ...[
                    _SectionHeading('근력 · ${day.strength.length}세트'),
                    for (final row in day.strength)
                      ListTile(
                        title: Text(row['name'] as String? ?? '근력 운동'),
                        subtitle: Text([
                          if (row['sets'] != null) '${row['sets']}세트',
                          if (row['weight'] != null)
                            '${_number.format(row['weight'])}kg',
                          if (row['reps'] != null) '${row['reps']}회',
                          if (row['rpe'] != null) 'RPE ${row['rpe']}',
                          if (row['is_deload'] == 1) '디로드',
                        ].join(' · ')),
                      ),
                  ],
                  if (day.cardio.isNotEmpty) ...[
                    _SectionHeading('유산소 · ${day.cardio.length}건'),
                    for (final row in day.cardio) _CardioTile(row),
                  ],
                ],
              );
            },
          ),
    );
  }
}

class _CardioTile extends StatelessWidget {
  const _CardioTile(this.row);

  final Map<String, dynamic> row;

  @override
  Widget build(BuildContext context) {
    final run = RunRecord.decode(row['run_json']);
    final name = row['cardio_name'] as String;
    final hasHealthPrefix = name.startsWith(kHealthSyncCardioPrefix);
    final fromHealth = row['source'] == kCardioSourceHealth || hasHealthPrefix;
    final details = [
      '${_number.format(row['duration_minutes'])}분',
      if (row['distance_km'] != null) '${_number.format(row['distance_km'])}km',
      if (row['calories'] != null)
        '${run == null ? '' : '추정 '}${_number.format(row['calories'])}kcal',
      if (row['avg_heart_rate'] != null) '평균 심박 ${row['avg_heart_rate']}bpm',
      if (row['max_heart_rate'] != null) '최대 심박 ${row['max_heart_rate']}bpm',
      if (row['rpe'] != null) 'RPE ${_number.format(row['rpe'])}',
      if (run != null && run.kind != RunKind.outdoor)
        '${run.segments.length}구간',
      fromHealth
          ? '건강 앱'
          : run?.kind == RunKind.outdoor && run?.startedAt != null
              ? 'GPS'
              : '직접 기록',
    ];
    return ListTile(
      onTap: run == null
          ? null
          : () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => RunDetails(
                  run: run,
                  id: row['id'] as int,
                  date: (row['date'] as String).substring(0, 10)))),
      trailing: run == null ? null : const Icon(Icons.chevron_right),
      title: Text(hasHealthPrefix
          ? name.substring(kHealthSyncCardioPrefix.length)
          : name),
      subtitle: Text(details.join(' · ')),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('운동 기록을 불러오지 못했어요.'),
          TextButton(onPressed: onRetry, child: const Text('다시 시도')),
        ],
      ),
    );
  }
}
