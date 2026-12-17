import 'fatigue_signal.dart';

typedef CardioDay = ({
  DateTime date,
  double minutes,
  double load,
  double unratedMinutes
});
typedef StrengthWindow = ({int exercises, List<int> dailySets});

/// 강도를 남긴 구간만 부하를 계산하고 전체 운동 시간은 보존한다.
class CardioLoad {
  final double minutes;
  final double load;
  final int rated;
  final int intervals;
  final List<CardioDay> days;

  const CardioLoad({
    required this.minutes,
    required this.load,
    required this.rated,
    required this.intervals,
    this.days = const [],
  });
}

/// 디로드 판정 결과 (불변 값 객체)
class DeloadRecommendation {
  /// 디로드가 필요한지 여부
  final bool shouldDeload;

  /// 종합 피로도 점수 (0.0 ~ 100.0)
  final double totalScore;

  /// 개별 시그널 상세
  final List<FatigueSignal> signals;

  final CardioLoad? cardio;
  final StrengthWindow? strength;
  final bool cardioOnly;
  final bool restoredScore;
  final int restDays;

  bool get hasTrainingData =>
      restoredScore ||
      signals.any((signal) =>
          signal.type != FatigueSignalType.timeBased && signal.hasData);

  String get scoreLabel => totalScore == totalScore.truncate()
      ? totalScore.toStringAsFixed(0)
      : ((totalScore * 10).floor() / 10).toStringAsFixed(1);

  DeloadRecommendation withCardio(CardioLoad? value) => DeloadRecommendation(
        shouldDeload: shouldDeload,
        totalScore: totalScore,
        signals: signals,
        reductionRatio: reductionRatio,
        cycleSessions: cycleSessions,
        summary: summary,
        cardio: value,
        strength: strength,
        cardioOnly: cardioOnly,
        restoredScore: restoredScore,
        restDays: restDays,
      );

  /// 무게 감량 비율 (예: 0.6 → 현재 무게의 60%로 감량)
  final double reductionRatio;

  /// 선택할 회차 수. 구버전 저장 기록에는 여러 회차가 남아 있을 수 있다.
  final int cycleSessions;

  /// 사용자에게 보여줄 요약 메시지
  final String summary;

  const DeloadRecommendation({
    required this.shouldDeload,
    required this.totalScore,
    required this.signals,
    required this.reductionRatio,
    required this.cycleSessions,
    required this.summary,
    this.cardio,
    this.strength,
    this.cardioOnly = false,
    this.restoredScore = false,
    this.restDays = 0,
  });

  const DeloadRecommendation.none({this.cardio, this.cardioOnly = false})
      : shouldDeload = false,
        strength = null,
        restoredScore = false,
        restDays = 0,
        totalScore = 0,
        signals = const [],
        reductionRatio = 1.0,
        cycleSessions = 0,
        summary = '';
}
