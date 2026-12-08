/// 주간 운동 데이터에서 산출된 원시 지표 (불변 값 객체)
class WeeklyMetrics {
  final DateTime weekStart;
  final DateTime weekEnd;
  final int totalSessions;
  final double totalVolume;
  final double avgRpe;

  /// Acute:Chronic Workload Ratio (이번 주 볼륨 / 최근 4주 평균 볼륨)
  final double acwr;

  /// 근육군별 볼륨 분포 (예: {"chest": 5000.0, "back": 3200.0})
  final Map<String, double> volumeByMuscle;

  /// 운동별 예상 1RM
  final Map<String, Estimated1RM> estimated1RMs;

  /// 성공/실패가 명시된 세트 중 실패 비율. 표본 0이면 판정 불가.
  final double failureRate;
  final int failureSampleCount;

  /// 지난 주 총 볼륨 (주 대비 비교용, 데이터 없으면 null)
  final double? prevWeekVolume;

  /// 운동별 주간 무게 변동
  final List<ExerciseWeeklyDelta> exerciseDeltas;

  /// 유산소: 고유 날짜 수 (세션 수)
  final int totalCardioSessions;

  final double totalCardioMinutes;
  final double totalCardioDistance;
  final double totalCardioCalories;

  /// 유산소 급성 부하 ACWR (시간×RPE 부하 / 최근 N주 평균)
  final double cardioAcwr;

  /// 롤링 윈도우 기준 직전 주 유산소 부하 (비교용, 없으면 null)
  final double? prevWeekCardioLoad;

  /// 이번 주 유산소 급성 부하 합계 Σ(분 × max(RPE, 1))
  final double acuteCardioLoad;

  /// 유산소 세트 평균 RPE (데이터 없으면 0)
  final double avgCardioRpe;
  final bool hasCompleteCardioRpe;
  final bool hasCompletePreviousCardioRpe;
  final bool hasCompleteCardioBaseline;

  /// AI 컨텍스트용 유산소 세션 한 줄 요약 (날짜·종목·심박 등)
  final List<String> cardioSessionLinesForAi;

  const WeeklyMetrics({
    required this.weekStart,
    required this.weekEnd,
    required this.totalSessions,
    required this.totalVolume,
    required this.avgRpe,
    required this.acwr,
    required this.volumeByMuscle,
    required this.estimated1RMs,
    required this.failureRate,
    this.failureSampleCount = 0,
    this.prevWeekVolume,
    this.exerciseDeltas = const [],
    this.totalCardioSessions = 0,
    this.totalCardioMinutes = 0,
    this.totalCardioDistance = 0,
    this.totalCardioCalories = 0,
    this.cardioAcwr = 0,
    this.prevWeekCardioLoad,
    this.acuteCardioLoad = 0,
    this.avgCardioRpe = 0,
    this.hasCompleteCardioRpe = false,
    this.hasCompletePreviousCardioRpe = false,
    this.hasCompleteCardioBaseline = false,
    this.cardioSessionLinesForAi = const [],
  });

  /// 볼륨 주간 증감률 (%). prevWeekVolume 이 없으면 null.
  double? get volumeChangePercent {
    if (prevWeekVolume == null || prevWeekVolume == 0) return null;
    return ((totalVolume - prevWeekVolume!) / prevWeekVolume!) * 100;
  }

  /// 유산소 부하 주간 증감률 (%)
  double? get cardioLoadChangePercent {
    if (!hasCompleteCardioRpe ||
        !hasCompletePreviousCardioRpe ||
        prevWeekCardioLoad == null ||
        prevWeekCardioLoad == 0) {
      return null;
    }
    return ((acuteCardioLoad - prevWeekCardioLoad!) / prevWeekCardioLoad!) *
        100;
  }

  static final _epoch = DateTime.fromMillisecondsSinceEpoch(0);

  WeeklyMetrics.empty()
      : weekStart = _epoch,
        weekEnd = _epoch,
        totalSessions = 0,
        totalVolume = 0,
        avgRpe = 0,
        acwr = 0,
        volumeByMuscle = const {},
        estimated1RMs = const {},
        failureRate = 0,
        failureSampleCount = 0,
        prevWeekVolume = null,
        exerciseDeltas = const [],
        totalCardioSessions = 0,
        totalCardioMinutes = 0,
        totalCardioDistance = 0,
        totalCardioCalories = 0,
        cardioAcwr = 0,
        prevWeekCardioLoad = null,
        acuteCardioLoad = 0,
        avgCardioRpe = 0,
        hasCompleteCardioRpe = false,
        hasCompletePreviousCardioRpe = false,
        hasCompleteCardioBaseline = false,
        cardioSessionLinesForAi = const [];
}

/// 운동별 예상 1RM (Epley 공식 기반)
class Estimated1RM {
  final String exerciseName;

  /// 이번 주 예상 1RM (kg)
  final double current1RM;

  /// 지난 주 예상 1RM (데이터 없으면 null)
  final double? previous1RM;

  const Estimated1RM({
    required this.exerciseName,
    required this.current1RM,
    this.previous1RM,
  });

  /// 1RM 변동률 (%). previous1RM 이 없으면 null.
  double? get deltaPercent {
    if (previous1RM == null || previous1RM == 0) return null;
    return ((current1RM - previous1RM!) / previous1RM!) * 100;
  }

  /// 절대 변동량 (kg)
  double? get deltaKg {
    if (previous1RM == null) return null;
    return current1RM - previous1RM!;
  }

  Map<String, dynamic> toJson() => {
        'exerciseName': exerciseName,
        'current1RM': current1RM,
        'previous1RM': previous1RM,
      };

  factory Estimated1RM.fromJson(Map<String, dynamic> json) {
    return Estimated1RM(
      exerciseName: json['exerciseName'] as String,
      current1RM: (json['current1RM'] as num).toDouble(),
      previous1RM: (json['previous1RM'] as num?)?.toDouble(),
    );
  }
}

/// 운동별 주간 무게 변동
class ExerciseWeeklyDelta {
  final String exerciseName;
  final double thisWeekMaxWeight;
  final double? lastWeekMaxWeight;

  const ExerciseWeeklyDelta({
    required this.exerciseName,
    required this.thisWeekMaxWeight,
    this.lastWeekMaxWeight,
  });

  /// 절대 변동량 (kg)
  double? get deltaKg {
    if (lastWeekMaxWeight == null) return null;
    return thisWeekMaxWeight - lastWeekMaxWeight!;
  }

  Map<String, dynamic> toJson() => {
        'exerciseName': exerciseName,
        'thisWeekMaxWeight': thisWeekMaxWeight,
        'lastWeekMaxWeight': lastWeekMaxWeight,
      };

  factory ExerciseWeeklyDelta.fromJson(Map<String, dynamic> json) {
    return ExerciseWeeklyDelta(
      exerciseName: json['exerciseName'] as String,
      thisWeekMaxWeight: (json['thisWeekMaxWeight'] as num).toDouble(),
      lastWeekMaxWeight: (json['lastWeekMaxWeight'] as num?)?.toDouble(),
    );
  }
}
