// Shared interface for the intake-budget feature (2026-12-08).
// Run 1 (logic) owns this file and may ADD fields/helpers, but must not
// rename or remove anything declared here: Run 2 (UI) codes against it.

import 'dart:math' as math;

import 'daily_energy.dart';

/// How the daily intake limit (섭취 한도) is derived.
enum IntakeTargetMode {
  /// 고정 목표: the user's daily_calorie_target as-is.
  fixed('고정 목표'),

  /// 고정 목표 + 운동: fixed target plus today's recorded exercise kcal
  /// (MyFitnessPal / Cronometer "exercise above baseline" style).
  fixedPlusExercise('고정 목표 + 운동'),

  /// 소모 − 적자: projected full-day total burn minus a chosen deficit.
  expenditureMinusDeficit('총 소모 − 적자');

  const IntakeTargetMode(this.label);
  final String label;
}

class EnergyBudgetSettings {
  const EnergyBudgetSettings({
    this.mode = IntakeTargetMode.expenditureMinusDeficit,
    this.fixedTargetKcal,
    this.deficitKcal = 300,
    this.baselineActivityFactor = 1.3,
  });

  final IntakeTargetMode mode;

  /// Existing nutrition_settings.daily_calorie_target (nullable).
  final int? fixedTargetKcal;

  /// Deficit used in [IntakeTargetMode.expenditureMinusDeficit]. 0..1000.
  final int deficitKcal;

  /// Non-exercise daily-life activity multiplier on BMR (1.0..1.6).
  /// Baseline life activity = BMR × (factor − 1); it is replaced (not added)
  /// when measured walking / device active energy is larger (Cronometer style).
  final double baselineActivityFactor;
}

/// One day's energy picture. All kcal values are doubles in kcal; the UI rounds.
class EnergyBudget {
  const EnergyBudget({
    required this.date,
    required this.isToday,
    required this.settings,
    this.bodyDate,
    this.bmrSourceLabel,
    this.bmrFullDayKcal,
    this.bmrSoFarKcal,
    this.lifeActivityKcal,
    this.lifeActivityIsBaseline = true,
    this.exerciseKcal,
    this.activityKcal,
    this.totalBurnFullDayKcal,
    this.totalBurnSoFarKcal,
    this.deviceTotalKcal,
    this.intakeKcal = 0,
    this.intakeTargetKcal,
    this.remainingKcal,
    this.isPartial = false,
    this.deviceTotalSoFarKcal,
    this.deviceRestOfDayKcal,
    this.appStrengthKcal,
    this.appCardioKcal,
    this.appExtraKcal,
    this.appStrengthMinutes,
    this.appStrengthMinutesEstimated = false,
    this.appStrengthMet,
    this.duplicateExcludedKcal,
    this.duplicateExcludedLabels = const [],
  });

  final String date; // yyyy-MM-dd
  final bool isToday;
  final EnergyBudgetSettings settings;

  /// Date of the body-composition record used for BMR, and how BMR was obtained
  /// (e.g. '검사표 입력값', '체지방률 기반 추정', '키·체중 기반 추정').
  final String? bodyDate;
  final String? bmrSourceLabel;

  /// 기초대사량 for the whole day, and the part elapsed so far (today only;
  /// equals full-day for past days).
  final double? bmrFullDayKcal;
  final double? bmrSoFarKcal;

  /// 생활 활동 (non-exercise): max(baseline from factor, measured walking /
  /// device active). [lifeActivityIsBaseline] is true when the factor estimate
  /// was used instead of measured data.
  final double? lifeActivityKcal;
  final bool lifeActivityIsBaseline;

  /// 운동 (net of resting energy, recorded workouts / cardio).
  final double? exerciseKcal;

  /// 활동 합계 = lifeActivityKcal + exerciseKcal.
  final double? activityKcal;

  /// 총 소모 (full-day projection and so-far value).
  final double? totalBurnFullDayKcal;
  final double? totalBurnSoFarKcal;

  /// Device-reported total burn so far, if available.
  final double? deviceTotalKcal;

  /// 먹은 칼로리 (sum of food entries for the date).
  final int intakeKcal;

  /// 섭취 한도 for the day according to [settings.mode]; null if not computable.
  final int? intakeTargetKcal;

  /// 남은 칼로리 = intakeTargetKcal − intakeKcal (negative = 초과).
  final int? remainingKcal;

  /// True when some activity data is missing (e.g. no device energy).
  final bool isPartial;

  // ---- Device-total merge (v1.2.10, supervisor-defined interface) ----
  // When a device total exists (Samsung Health / Health Connect):
  //   총 소모(지금까지) = deviceTotalSoFarKcal + appExtraKcal
  //   총 소모(하루 예상) = deviceTotalSoFarKcal + deviceRestOfDayKcal + appExtraKcal
  // appExtraKcal = appStrengthKcal + appCardioKcal − duplicateExcludedKcal (>= 0)

  /// Device-reported total burn so far (same as [deviceTotalKcal]).
  final double? deviceTotalSoFarKcal;

  /// Today only: resting energy still to come (BMR × remaining day fraction).
  final double? deviceRestOfDayKcal;

  /// App-recorded strength training net kcal (not sourced from the device).
  final double? appStrengthKcal;

  /// App-recorded manual cardio net kcal (source = manual, not health).
  final double? appCardioKcal;

  /// Kcal actually added on top of the device total after de-duplication.
  final double? appExtraKcal;

  /// Strength duration used, whether it was estimated from set count
  /// (no timer), and the MET used (from session RPE).
  final double? appStrengthMinutes;
  final bool appStrengthMinutesEstimated;
  final double? appStrengthMet;

  /// Kcal removed as already counted by the device (overlapping device
  /// active energy during app workout windows), and human-readable labels of
  /// excluded items (e.g. '걷기 10분 (헬스 기록)').
  final double? duplicateExcludedKcal;
  final List<String> duplicateExcludedLabels;
}

EnergyBudget computeEnergyBudget({
  required String date,
  required DiaryEnergyWindow window,
  required EnergyBudgetSettings settings,
  BodyCompositionMeasurement? body,
  DiaryHealthDay health = const DiaryHealthDay(),
  double? exerciseKcal,
  AppWorkoutEnergy? app,
  double duplicateExcludedKcal = 0,
  double? walkingKcal,
  double? exerciseInDeviceActiveKcal,
  int intakeKcal = 0,
}) {
  final bmr = body?.dailyBmr;
  final deviceTotal = health.deviceTotalKcal;
  final appExercise = app == null ? exerciseKcal : app.kcal;
  final recordedExercise =
      deviceTotal == null ? exerciseKcal ?? appExercise : appExercise;
  final exercise = recordedExercise ?? 0;
  final appExtra = deviceTotal == null
      ? null
      : math.max(0.0, (appExercise ?? 0) - duplicateExcludedKcal);
  final baseline =
      bmr == null ? null : bmr * (settings.baselineActivityFactor - 1);
  final deviceActive = health.deviceActiveKcal;
  final measuredLife = deviceActive == null
      ? walkingKcal
      : math.max(0.0, deviceActive - (exerciseInDeviceActiveKcal ?? exercise));
  final usesBaseline =
      baseline != null && (measuredLife == null || baseline >= measuredLife);
  final life = usesBaseline ? baseline : measuredLife;
  final activity =
      life == null && recordedExercise == null ? null : (life ?? 0) + exercise;

  final elapsedFraction = window.elapsedDayFraction;
  final deviceRestOfDay = deviceTotal == null
      ? null
      : window.isToday
          ? (bmr ?? 0) * (1 - elapsedFraction)
          : 0.0;
  final deviceSoFar = deviceTotal == null ? null : deviceTotal + appExtra!;
  final fullDay = deviceSoFar != null
      ? deviceSoFar + deviceRestOfDay!
      : bmr == null
          ? null
          : bmr + (activity ?? 0);
  final bmrSoFar =
      bmr == null || window.isFuture ? null : bmr * elapsedFraction;
  final lifeSoFar = (life ?? 0) * (usesBaseline ? elapsedFraction : 1);
  final double? soFar;
  if (window.isFuture) {
    soFar = null;
  } else if (window.isToday && deviceSoFar == null) {
    soFar = bmrSoFar == null ? null : bmrSoFar + lifeSoFar + exercise;
  } else {
    soFar = deviceSoFar ?? fullDay;
  }

  final fixed = settings.fixedTargetKcal;
  final target = switch (settings.mode) {
    IntakeTargetMode.fixed => fixed,
    IntakeTargetMode.fixedPlusExercise =>
      fixed == null ? null : (fixed + (appExtra ?? exercise)).round(),
    IntakeTargetMode.expenditureMinusDeficit => fullDay == null
        ? fixed
        : math.max(bmr?.round() ?? 0, (fullDay - settings.deficitKcal).round()),
  };

  return EnergyBudget(
    date: date,
    isToday: window.isToday,
    settings: settings,
    bodyDate: bmr == null ? null : body?.date,
    bmrSourceLabel: bmr == null
        ? null
        : switch (body?.kind) {
            BodyCompositionKind.measuredBmr => '검사표 입력값',
            BodyCompositionKind.bodyFatPercent => '체지방률 기반 추정',
            BodyCompositionKind.fatFreeMass => '제지방량 기반 추정',
            BodyCompositionKind.heightWeight => '키·체중 기반 추정',
            null => null,
          },
    bmrFullDayKcal: bmr,
    bmrSoFarKcal: bmrSoFar,
    lifeActivityKcal: life,
    lifeActivityIsBaseline: usesBaseline,
    exerciseKcal: recordedExercise,
    activityKcal: activity,
    totalBurnFullDayKcal: fullDay,
    totalBurnSoFarKcal: soFar,
    deviceTotalKcal: deviceTotal,
    intakeKcal: intakeKcal,
    intakeTargetKcal: target,
    remainingKcal: target == null ? null : target - intakeKcal,
    isPartial: deviceTotal == null || bmr == null,
    deviceTotalSoFarKcal: deviceTotal,
    deviceRestOfDayKcal: deviceRestOfDay,
    appStrengthKcal: app?.strengthKcal,
    appCardioKcal: app?.cardioKcal,
    appExtraKcal: appExtra,
    appStrengthMinutes: app?.strengthMinutes,
    appStrengthMinutesEstimated: app?.strengthMinutesEstimated ?? false,
    appStrengthMet: app?.strengthMet,
    duplicateExcludedKcal: duplicateExcludedKcal,
    duplicateExcludedLabels: app?.duplicateExcludedLabels ?? const [],
  );
}
