/// Source prescription kept separately from the values actually performed.
/// Malformed optional source metadata must never make an otherwise valid
/// workout unreadable.
class CalendarExerciseDetails {
  final String sourceKey;
  final String rawText;
  final String rawName;
  final int? catalogId;
  final bool catalogIsCardio;
  final List<int?> repMax;
  final List<bool> amrap;
  final List<double?> minWeights;
  final List<double?> maxWeights;
  final bool perHand;
  final bool isScheduledDeload;
  final String section;
  final String targetUnit;
  final double? distanceKm;
  final double? reportedFatigue;
  final List<double?> plannedWeights;

  /// One-based training week, excluding the separate 1RM test week.
  final int? cycleWeek;

  static final _slot = RegExp(
      r'(?:\bC\s*(\d{1,2})|(\d{1,2})\s*사이클|사이클\s*(\d{1,2}))[\s·,:/-]+([1-4])\s*주차',
      caseSensitive: false);
  static final _week = RegExp(r'\bW(\d{1,2})(?!\d)', caseSensitive: false);

  static int? trainingWeek(String text) {
    final slot = _slot.firstMatch(text);
    if (slot != null) {
      final cycle = int.parse(slot[1] ?? slot[2] ?? slot[3]!);
      return cycle == 0 ? null : (cycle - 1) * 4 + int.parse(slot[4]!);
    }
    // Older imports retained only the workout title, e.g. "W6 데드 ...".
    // In the 28-week program W17 is a test and W18 starts C5.
    final week = int.tryParse(_week.firstMatch(text)?[1] ?? '');
    if (week == null || week < 1 || week > 28 || week == 17) return null;
    return week > 17 ? week - 1 : week;
  }

  CalendarExerciseDetails({
    required String sourceKey,
    required String rawText,
    String rawName = '',
    this.catalogId,
    this.catalogIsCardio = false,
    List<int?> repMax = const [],
    List<bool> amrap = const [],
    List<double?> minWeights = const [],
    List<double?> maxWeights = const [],
    this.perHand = false,
    this.isScheduledDeload = false,
    String section = 'plan',
    String targetUnit = 'reps',
    this.distanceKm,
    this.reportedFatigue,
    List<double?> plannedWeights = const [],
    this.cycleWeek,
  })  : sourceKey = _text(sourceKey, 4096),
        rawText = _text(rawText, 65536),
        rawName = _text(rawName, 512),
        repMax = List.unmodifiable(repMax.take(100)),
        amrap = List.unmodifiable(amrap.take(100)),
        minWeights = List.unmodifiable(minWeights.take(100)),
        maxWeights = List.unmodifiable(maxWeights.take(100)),
        plannedWeights = List.unmodifiable(plannedWeights.take(100)),
        section = _text(section, 64),
        targetUnit = const ['reps', 'seconds', 'minutes'].contains(targetUnit)
            ? targetUnit
            : 'reps';

  CalendarExerciseDetails copyWith({
    String? sourceKey,
    String? rawText,
    String? rawName,
    int? catalogId,
    bool? catalogIsCardio,
    List<int?>? repMax,
    List<bool>? amrap,
    List<double?>? minWeights,
    List<double?>? maxWeights,
    bool? perHand,
    bool? isScheduledDeload,
    String? section,
    String? targetUnit,
    double? distanceKm,
    double? reportedFatigue,
    List<double?>? plannedWeights,
    int? cycleWeek,
  }) =>
      CalendarExerciseDetails(
        sourceKey: sourceKey ?? this.sourceKey,
        rawText: rawText ?? this.rawText,
        rawName: rawName ?? this.rawName,
        catalogId: catalogId ?? this.catalogId,
        catalogIsCardio: catalogIsCardio ?? this.catalogIsCardio,
        repMax: repMax ?? this.repMax,
        amrap: amrap ?? this.amrap,
        minWeights: minWeights ?? this.minWeights,
        maxWeights: maxWeights ?? this.maxWeights,
        perHand: perHand ?? this.perHand,
        isScheduledDeload: isScheduledDeload ?? this.isScheduledDeload,
        section: section ?? this.section,
        targetUnit: targetUnit ?? this.targetUnit,
        distanceKm: distanceKm ?? this.distanceKm,
        reportedFatigue: reportedFatigue ?? this.reportedFatigue,
        plannedWeights: plannedWeights ?? this.plannedWeights,
        cycleWeek: cycleWeek ?? this.cycleWeek,
      );

  Map<String, dynamic> toJson() => {
        'sourceKey': sourceKey,
        'rawText': rawText,
        'rawName': rawName,
        'catalogId': _integer(catalogId),
        'catalogIsCardio': catalogIsCardio,
        'repMax': repMax.map(_integer).toList(),
        'amrap': amrap,
        'minWeights': minWeights.map(_number).toList(),
        'maxWeights': maxWeights.map(_number).toList(),
        'perHand': perHand,
        'isScheduledDeload': isScheduledDeload,
        'section': section,
        'targetUnit': targetUnit,
        'distanceKm': _number(distanceKm),
        'reportedFatigue': _number(reportedFatigue),
        'plannedWeights': plannedWeights.map(_number).toList(),
        if (cycleWeek != null) 'cycleWeek': cycleWeek,
      };

  factory CalendarExerciseDetails.fromJson(Map<String, dynamic> json) {
    List<T> values<T>(Object? raw, T Function(Object?) parse) =>
        raw is List ? raw.take(100).map(parse).toList(growable: false) : <T>[];
    return CalendarExerciseDetails(
      sourceKey: json['sourceKey'] is String ? json['sourceKey'] as String : '',
      rawText: json['rawText'] is String ? json['rawText'] as String : '',
      rawName: json['rawName'] is String ? json['rawName'] as String : '',
      catalogId: _integer(json['catalogId']),
      catalogIsCardio: json['catalogIsCardio'] == true,
      repMax: values(json['repMax'], _integer),
      amrap: values(json['amrap'], (value) => value == true),
      minWeights: values(json['minWeights'], _number),
      maxWeights: values(json['maxWeights'], _number),
      perHand: json['perHand'] == true,
      isScheduledDeload: json['isScheduledDeload'] == true,
      section: json['section'] is String ? json['section'] as String : 'plan',
      targetUnit:
          json['targetUnit'] is String ? json['targetUnit'] as String : 'reps',
      distanceKm: _number(json['distanceKm']),
      reportedFatigue: _number(json['reportedFatigue']),
      plannedWeights: values(json['plannedWeights'], _number),
      cycleWeek: _integer(json['cycleWeek']),
    );
  }

  static String _text(String value, int limit) =>
      value.length <= limit ? value : value.substring(0, limit);

  static int? _integer(Object? value) {
    if (value is! num ||
        !value.isFinite ||
        value < 0 ||
        value > 1000000000 ||
        value != value.roundToDouble()) {
      return null;
    }
    return value.toInt();
  }

  static double? _number(Object? value) =>
      value is num && value.isFinite && value >= 0 && value <= 1000000000
          ? value.toDouble()
          : null;
}
