import '../../../core/constants/report_constants.dart';
import 'models/report_section.dart';
import 'models/weekly_metrics.dart';
import 'models/weekly_report.dart';

/// [WeeklyMetrics] 로부터 규칙 기반 [WeeklyReport] 를 생성하는 순수 함수 집합.
///
/// 외부 의존 없이 메트릭스만으로 요약, 수행 변화, 강도 평가를
/// 기록에 근거해 생성한다. 다음 회차의 운동 계획은 변경하지 않는다.
class WeeklyReportGenerator {
  WeeklyReportGenerator._();

  /// 메트릭스를 기반으로 주간 레포트를 생성한다.
  static WeeklyReport generate(WeeklyMetrics metrics) {
    final headline = _buildHeadline(metrics);
    final performances = _buildPerformances(metrics);
    final warnings = _buildWarnings(metrics);

    return WeeklyReport(
      weekStart: metrics.weekStart,
      weekEnd: metrics.weekEnd,
      headline: headline,
      performances: performances,
      warnings: warnings,
      actionItems: const [],
      metrics: metrics,
      generatedAt: DateTime.now(),
    );
  }

  // ---------------------------------------------------------------------------
  // Headline
  // ---------------------------------------------------------------------------

  static ReportHeadline _buildHeadline(WeeklyMetrics metrics) {
    if (metrics.totalSessions == 0 && metrics.totalCardioSessions == 0) {
      return const ReportHeadline(
        text: '이번 주는 운동 기록이 없습니다. 기록이 쌓이면 수행과 강도를 비교할 수 있어요.',
        severity: InsightSeverity.neutral,
      );
    }

    if (metrics.totalSessions == 0 && metrics.totalCardioSessions > 0) {
      if (metrics.hasCompleteCardioRpe &&
          metrics.hasCompleteCardioBaseline &&
          metrics.cardioAcwr > ReportConstants.cardioAcwrDangerMax) {
        return const ReportHeadline(
          text: '기록된 유산소 부하가 최근 평균보다 크게 높았습니다.',
          severity: InsightSeverity.critical,
        );
      }
      if (metrics.totalCardioMinutes >=
          ReportConstants.whoWeeklyModerateCardioMinutes) {
        return const ReportHeadline(
          text: '유산소 시간을 기록한 한 주였습니다.',
          severity: InsightSeverity.positive,
        );
      }
      return const ReportHeadline(
        text: '이번 주 유산소 수행 기록을 확인할 수 있습니다.',
        severity: InsightSeverity.neutral,
      );
    }

    if (metrics.acwr > ReportConstants.acwrDangerMax) {
      return const ReportHeadline(
        text: '기록된 근력 볼륨이 최근 평균보다 크게 높았습니다.',
        severity: InsightSeverity.critical,
      );
    }

    if (metrics.acwr > ReportConstants.acwrSweetSpotMax) {
      return const ReportHeadline(
        text: '기록된 근력 볼륨이 최근 평균보다 높았습니다.',
        severity: InsightSeverity.warning,
      );
    }

    final volumeGrowth = metrics.volumeChangePercent;
    if (volumeGrowth != null &&
        volumeGrowth >= ReportConstants.significantVolumeGrowthPercent) {
      return const ReportHeadline(
        text: '기록상 볼륨이 지난주보다 증가했습니다.',
        severity: InsightSeverity.positive,
      );
    }

    if (metrics.acwr > 0 && metrics.acwr < ReportConstants.acwrUndertraining) {
      return const ReportHeadline(
        text: '기록된 훈련 볼륨이 최근 평균보다 낮았습니다.',
        severity: InsightSeverity.neutral,
      );
    }

    return const ReportHeadline(
      text: '이번 주 수행 기록을 정리했습니다.',
      severity: InsightSeverity.positive,
    );
  }

  // ---------------------------------------------------------------------------
  // Performance (Praise)
  // ---------------------------------------------------------------------------

  static List<PerformanceInsight> _buildPerformances(WeeklyMetrics metrics) {
    final results = <PerformanceInsight>[];

    // 1RM 증가 감지
    for (final entry in metrics.estimated1RMs.entries) {
      final est = entry.value;
      final delta = est.deltaKg;
      if (delta != null && delta > 0) {
        results.add(PerformanceInsight(
          title: '${est.exerciseName} 추정 1RM 증가',
          description: '예상 1RM이 ${est.previous1RM!.toStringAsFixed(1)}kg → '
              '${est.current1RM.toStringAsFixed(1)}kg으로 '
              '${delta.toStringAsFixed(1)}kg 증가했습니다.',
        ));
      }
    }

    // 볼륨 성장
    final volumeGrowth = metrics.volumeChangePercent;
    if (volumeGrowth != null &&
        volumeGrowth >= ReportConstants.significantVolumeGrowthPercent) {
      results.add(PerformanceInsight(
        title: '전체 볼륨 증가',
        description: '총 볼륨이 지난 주 대비 '
            '${volumeGrowth.toStringAsFixed(1)}% 증가했습니다. '
            '(${metrics.prevWeekVolume!.toStringAsFixed(0)}kg → '
            '${metrics.totalVolume.toStringAsFixed(0)}kg)',
      ));
    }

    // 훈련 일관성
    if (metrics.totalSessions >= 3) {
      results.add(PerformanceInsight(
        title: '훈련 일관성',
        description: '이번 주 ${metrics.totalSessions}일의 훈련을 기록했습니다.',
        severity: InsightSeverity.positive,
      ));
    }

    // WHO 권장 주간 중강도 유산소 (150분)
    if (metrics.totalCardioMinutes >=
        ReportConstants.whoWeeklyModerateCardioMinutes) {
      results.add(PerformanceInsight(
        title: '유산소 시간 기록',
        description:
            '이번 주 유산소 운동 ${metrics.totalCardioMinutes.toStringAsFixed(0)}분을 기록했습니다. '
            '강도별 시간이 구분되지 않아 권장 활동량 달성 여부는 판정하지 않습니다.',
        severity: InsightSeverity.positive,
      ));
    }

    // 무게 증가 운동
    for (final delta in metrics.exerciseDeltas) {
      final kg = delta.deltaKg;
      if (kg != null && kg > 0) {
        results.add(PerformanceInsight(
          title: '${delta.exerciseName} 무게 증가',
          description:
              '최대 무게가 ${delta.lastWeekMaxWeight!.toStringAsFixed(1)}kg → '
              '${delta.thisWeekMaxWeight.toStringAsFixed(1)}kg으로 '
              '${kg.toStringAsFixed(1)}kg 올랐습니다.',
        ));
      }
    }

    return results;
  }

  // ---------------------------------------------------------------------------
  // Warning
  // ---------------------------------------------------------------------------

  static List<WarningInsight> _buildWarnings(WeeklyMetrics metrics) {
    final results = <WarningInsight>[];

    // 근력 볼륨 비율 위험
    if (metrics.acwr > ReportConstants.acwrSweetSpotMax) {
      final severity = metrics.acwr > ReportConstants.acwrDangerMax
          ? InsightSeverity.critical
          : InsightSeverity.warning;
      results.add(WarningInsight(
        title: '근력 볼륨 비율 증가',
        description: '근력 볼륨 비율 ${metrics.acwr.toStringAsFixed(2)}로 '
            '최근 평균보다 이번 주 기록량이 높습니다. '
            '이 비율만으로 피로나 부상 위험을 확정하지 않습니다.',
        severity: severity,
        metricValue: metrics.acwr,
        threshold: ReportConstants.acwrSweetSpotMax,
      ));
    }

    // 높은 평균 RPE
    if (metrics.avgRpe >= ReportConstants.highRpeThreshold) {
      results.add(WarningInsight(
        title: '높은 평균 RPE',
        description: '주간 평균 RPE가 ${metrics.avgRpe.toStringAsFixed(1)}로 높습니다. '
            '기록한 세트의 주관적 운동 강도가 높게 나타났습니다.',
        severity: InsightSeverity.warning,
        metricValue: metrics.avgRpe,
        threshold: ReportConstants.highRpeThreshold,
      ));
    }

    // 높은 실패율
    if (metrics.failureSampleCount > 0 &&
        metrics.failureRate >= ReportConstants.highFailureRateThreshold) {
      final pct = (metrics.failureRate * 100).toStringAsFixed(0);
      results.add(WarningInsight(
        title: '높은 세트 실패율',
        description: '세트 실패율이 $pct%입니다. '
            '성공·실패가 명시된 ${metrics.failureSampleCount}개 세트 중 실패로 기록된 비율입니다.',
        severity: InsightSeverity.warning,
        metricValue: metrics.failureRate,
        threshold: ReportConstants.highFailureRateThreshold,
      ));
    }

    // 근육군 불균형
    _detectMuscleImbalance(metrics).forEach(results.add);

    // 심폐 부하 비율 과부하 (근력 볼륨 비율과 분리)
    if (metrics.hasCompleteCardioRpe &&
        metrics.hasCompleteCardioBaseline &&
        metrics.cardioAcwr > ReportConstants.cardioAcwrSweetSpotMax) {
      final severity = metrics.cardioAcwr > ReportConstants.cardioAcwrDangerMax
          ? InsightSeverity.critical
          : InsightSeverity.warning;
      results.add(WarningInsight(
        title: '유산소 부하 비율 증가',
        description: '심폐 부하 비율(급성 대 만성)이 '
            '${metrics.cardioAcwr.toStringAsFixed(2)}로 '
            '최근 평균보다 높습니다. '
            '시간과 RPE를 합친 기록 지표이며 회복 상태를 직접 측정한 값은 아닙니다.',
        severity: severity,
        metricValue: metrics.cardioAcwr,
        threshold: ReportConstants.cardioAcwrSweetSpotMax,
      ));
    }

    return results;
  }

  static List<WarningInsight> _detectMuscleImbalance(WeeklyMetrics metrics) {
    final volumes = metrics.volumeByMuscle;
    if (volumes.length < 2) return [];

    final maxVolume = volumes.values.reduce((a, b) => a > b ? a : b);
    if (maxVolume < ReportConstants.muscleVolumeNoiseFloor) return [];

    final threshold = maxVolume * ReportConstants.muscleImbalanceThreshold;
    final results = <WarningInsight>[];

    for (final entry in volumes.entries) {
      if (entry.key == 'other') continue;
      if (entry.value < threshold && entry.value > 0) {
        final ratio = (entry.value / maxVolume * 100).toStringAsFixed(0);
        results.add(WarningInsight(
          title: '${entry.key} 볼륨 비중',
          description: '${entry.key} 운동 볼륨이 최대 근육군 대비 $ratio% 수준입니다. '
              '기록된 중량과 횟수의 비중이며 계획된 종목 차이도 영향을 줍니다.',
          severity: InsightSeverity.warning,
          metricValue: entry.value,
          threshold: threshold,
        ));
      }
    }
    return results;
  }
}
