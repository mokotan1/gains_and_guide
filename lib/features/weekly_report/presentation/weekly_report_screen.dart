import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../../core/domain/models/user_profile.dart';
import '../../../core/providers/repository_providers.dart';
import '../../../core/error/app_exception.dart';
import '../application/weekly_report_service.dart';
import '../domain/models/weekly_report.dart';
import '../domain/models/weekly_metrics.dart';
import '../domain/weekly_report_generator.dart';
import '../../activity_export/presentation/workout_export_screen.dart';
import 'widgets/headline_card.dart';
import 'widgets/performance_card.dart';
import 'widgets/warning_card.dart';
import 'workout_progress_screen.dart';

class WeeklyReportScreen extends ConsumerStatefulWidget {
  const WeeklyReportScreen({super.key, this.weekStart});

  final DateTime? weekStart;
  @override
  ConsumerState<WeeklyReportScreen> createState() => _WeeklyReportScreenState();
}

class _WeeklyReportScreenState extends ConsumerState<WeeklyReportScreen> {
  WeeklyReport? _report;
  bool _loading = true;
  String? _error;
  late String _userId;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    _userId = ref.read(userIdentityProvider).userId;
    ref.listenManual<String>(
      userIdentityProvider.select((identity) => identity.userId),
      (_, userId) => _changeAccount(userId),
    );
    _loadReport();
  }

  @override
  void didUpdateWidget(covariant WeeklyReportScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.weekStart != widget.weekStart) _loadReport();
  }

  void _changeAccount(String userId) {
    if (!mounted || userId == _userId) return;
    _userId = userId;
    _loadReport();
  }

  bool _isCurrent(int request, String userId) =>
      mounted &&
      request == _request &&
      _userId == userId &&
      ref.read(userIdentityProvider).userId == userId;

  Future<void> _loadReport() async {
    final request = ++_request;
    final userId = _userId;
    if (mounted) {
      setState(() {
        _report = null;
        _loading = true;
        _error = null;
      });
    }
    try {
      final report = await ref
          .read(weeklyReportServiceProvider)
          .getOrGenerateReport(weekStart: widget.weekStart);
      if (!_isCurrent(request, userId)) return;
      // Only locally computed assessment text is eligible for display. Older
      // stored comments, recommendations and action text never enter the UI.
      setState(() {
        _report = WeeklyReportGenerator.generate(report.metrics);
        _loading = false;
      });
    } on AppException catch (error) {
      if (_isCurrent(request, userId)) {
        setState(() {
          _error = error.userMessage;
          _loading = false;
        });
      }
    } catch (_) {
      if (_isCurrent(request, userId)) {
        setState(() {
          _error = '주간 기록을 불러오지 못했어요.';
          _loading = false;
        });
      }
    }
  }

  void _shareReport() {
    final report = _report;
    if (_loading || report == null || _error != null) return;
    final userId = ref.read(userIdentityProvider).userId;
    if (userId != _userId) {
      _changeAccount(userId);
      return;
    }
    Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => WorkoutExportScreen.csv(
        start: report.weekStart,
        end: report.weekEnd,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(onboardingProfileProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('주간 운동 평가'), actions: [
        IconButton(
          tooltip: '운동 리포트 그래프',
          icon: const Icon(Icons.bar_chart_rounded),
          onPressed: _report == null
              ? null
              : () {
                  final now = DateTime.now();
                  final end = _report!.weekEnd;
                  Navigator.of(context).push<void>(MaterialPageRoute(
                    builder: (_) => WorkoutProgressScreen(
                        through: end.isBefore(now) ? end : now),
                  ));
                },
        ),
        IconButton(
            tooltip: '이 주의 기록 CSV 내보내기',
            onPressed: _loading || _report == null || _error != null
                ? null
                : _shareReport,
            icon: const Icon(Icons.file_download_outlined)),
        IconButton(
            tooltip: '기록 새로고침',
            onPressed: _loading ? null : _loadReport,
            icon: const Icon(Icons.refresh_rounded)),
      ]),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(semanticsLabel: '주간 기록 불러오는 중'))
          : _error != null
              ? Center(
                  child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error!),
                        const SizedBox(height: 12),
                        FilledButton(
                            onPressed: _loadReport, child: const Text('다시 시도')),
                      ])))
              : _buildReport(context, profile.asData?.value?.goal,
                  profile.isLoading, profile.hasError),
    );
  }

  Widget _buildReport(BuildContext context, TrainingGoal? goal,
      bool goalLoading, bool goalError) {
    final report = _report!;
    final m = report.metrics;
    final date = DateFormat('M월 d일');
    final noRecords = m.totalSessions == 0 && m.totalCardioSessions == 0;
    return RefreshIndicator(
        onRefresh: _loadReport,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(top: 12, bottom: 32),
          children: [
            Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                    '${date.format(report.weekStart)} ~ ${date.format(report.weekEnd)}')),
            _AssessmentCard(
                title: '운동 목적',
                icon: Icons.flag_outlined,
                children: [
                  Text(goalLoading
                      ? '프로필을 불러오는 중이에요.'
                      : goal?.label ?? '프로필의 운동 목적을 사용합니다.'),
                  if (goalError)
                    TextButton(
                        onPressed: () =>
                            ref.invalidate(onboardingProfileProvider),
                        child: const Text('목적 다시 불러오기')),
                  if (goal != null) ...[
                    const SizedBox(height: 6),
                    Text(_goalContext(goal, m))
                  ],
                ]),
            HeadlineCard(headline: report.headline),
            if (noRecords)
              const _AssessmentCard(
                  title: '아직 평가할 기록이 없어요',
                  icon: Icons.edit_note,
                  children: [
                    Text(
                        '운동을 마친 뒤 수행 기록을 저장하면 이곳에서 확인할 수 있어요. 기록이 없다는 이유로 운동을 하지 않았거나 목표에 실패했다고 판단하지 않습니다.'),
                  ])
            else ...[
              _AssessmentCard(
                  title: '수행 기록',
                  icon: Icons.checklist_rounded,
                  children: [
                    _MetricGrid(items: [
                      ('근력 기록 일수', '${m.totalSessions}일'),
                      ('중량 × 횟수 합계', '${_number(m.totalVolume)} kg·회'),
                      ('유산소 기록 일수', '${m.totalCardioSessions}일'),
                      ('유산소 시간', '${_number(m.totalCardioMinutes)}분'),
                      if (m.totalCardioDistance > 0)
                        ('유산소 거리', '${_number(m.totalCardioDistance)} km'),
                    ]),
                    const SizedBox(height: 8),
                    const Text(
                        '같은 날의 근력·유산소는 각각 집계합니다. 중량이 없는 운동은 중량 합계에 반영되지 않습니다.'),
                  ]),
              _AssessmentCard(
                  title: '기록한 운동 강도',
                  icon: Icons.speed_outlined,
                  children: [
                    _MetricGrid(items: [
                      (
                        '근력 평균 RPE',
                        m.avgRpe > 0 ? m.avgRpe.toStringAsFixed(1) : '기록 없음'
                      ),
                      (
                        '유산소 평균 RPE',
                        m.avgCardioRpe > 0
                            ? m.avgCardioRpe.toStringAsFixed(1)
                            : '기록 없음'
                      ),
                      (
                        '기록된 세트 실패 비율',
                        m.failureSampleCount > 0
                            ? '${(m.failureRate * 100).toStringAsFixed(0)}% (${m.failureSampleCount}세트 기준)'
                            : '판정 기록 없음'
                      ),
                      if (m.acwr > 0)
                        ('최근 평균 대비 근력 볼륨', '${m.acwr.toStringAsFixed(2)}배'),
                      if (m.hasCompleteCardioRpe &&
                          m.hasCompleteCardioBaseline &&
                          m.cardioAcwr > 0)
                        (
                          '최근 평균 대비 유산소 부하',
                          '${m.cardioAcwr.toStringAsFixed(2)}배'
                        ),
                    ]),
                    const SizedBox(height: 8),
                    if (m.totalCardioSessions > 0 && !m.hasCompleteCardioRpe)
                      const Text(
                          'RPE가 없는 유산소 기록은 부하 계산에서 제외했습니다. 전체 부하 비교는 보류합니다.'),
                    const Text(
                        'RPE는 기록한 주관적 강도입니다. 볼륨·부하 비율만으로 실제 피로, 회복이나 부상 위험을 확정하지 않습니다.'),
                  ]),
              _AssessmentCard(
                  title: '지난주와 비교',
                  icon: Icons.compare_arrows_rounded,
                  children: [
                    Text(m.volumeChangePercent == null
                        ? '근력 볼륨을 비교할 지난주 기록이 부족합니다.'
                        : '기록된 근력 볼륨 ${_change(m.volumeChangePercent!)}'),
                    const SizedBox(height: 6),
                    Text(m.cardioLoadChangePercent == null
                        ? '유산소 강도 기록이 부족해 부하 비교를 보류합니다.'
                        : '기록된 유산소 부하 ${_change(m.cardioLoadChangePercent!)}'),
                    for (final estimate in m.estimated1RMs.values) ...[
                      const Divider(height: 20),
                      Text(estimate.exerciseName,
                          style: Theme.of(context).textTheme.titleSmall),
                      Text(
                          '추정 1RM ${estimate.current1RM.toStringAsFixed(1)} kg'),
                      Text(estimate.previous1RM == null
                          ? '지난주 비교 기록 없음'
                          : '지난주 추정 ${estimate.previous1RM!.toStringAsFixed(1)} kg'),
                    ],
                    const SizedBox(height: 8),
                    const Text(
                        '추정 1RM은 중량·횟수 공식으로 계산한 참고값입니다. 종목과 기록량 차이가 비교에 영향을 줍니다.'),
                  ]),
              PerformanceCard(insights: report.performances),
              WarningCard(warnings: report.warnings),
            ],
          ],
        ));
  }
}

String _number(double value) => NumberFormat('#,##0.#', 'ko_KR').format(value);
String _change(double value) =>
    '${value >= 0 ? '+' : ''}${value.toStringAsFixed(1)}%';

String _goalContext(TrainingGoal goal, WeeklyMetrics m) => switch (goal) {
      TrainingGoal.strength => m.estimated1RMs.isEmpty
          ? '중량과 반복 기록이 쌓이면 근력 관련 변화를 비교할 수 있어요. 현재 자료로 근력 향상 여부를 판정하지 않습니다.'
          : '기록한 중량·반복과 추정 1RM을 확인합니다. 추정값의 변화가 실제 최대 근력 향상을 확정하지는 않습니다.',
      TrainingGoal.hypertrophy =>
        '근력 기록 일수와 기록된 볼륨을 확인합니다. 운동 기록만으로 근육량 증가를 판정하지 않습니다.',
      TrainingGoal.fatLoss =>
        '활동 시간과 수행 기록을 확인합니다. 섭취량·체중 변화가 포함되지 않아 체지방 감소 여부는 판정하지 않습니다.',
      TrainingGoal.generalFitness =>
        '근력·유산소 수행 일수와 강도를 함께 확인합니다. 기록만으로 전반적인 건강 상태를 판정하지 않습니다.',
    };

class _AssessmentCard extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<Widget> children;
  const _AssessmentCard(
      {required this.title, required this.icon, required this.children});
  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Padding(
            padding: const EdgeInsets.all(16),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(icon,
                    size: 22, color: Theme.of(context).colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(title,
                        style: Theme.of(context).textTheme.titleMedium)),
              ]),
              const SizedBox(height: 12),
              ...children,
            ])),
      );
}

class _MetricGrid extends StatelessWidget {
  final List<(String, String)> items;
  const _MetricGrid({required this.items});
  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        final single = constraints.maxWidth < 340 ||
            MediaQuery.textScalerOf(context).scale(1) > 1.3;
        final width =
            single ? constraints.maxWidth : (constraints.maxWidth - 16) / 2;
        return Wrap(spacing: 16, runSpacing: 12, children: [
          for (final item in items)
            SizedBox(
                width: width,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.$1,
                          style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 4),
                      Text(item.$2,
                          style: Theme.of(context).textTheme.titleLarge),
                    ])),
        ]);
      });
}
