import '../../../core/domain/health/workout_timing.dart';
import 'calendar_exercise_details.dart';

/// JSON 역직렬화 실패 시 사용 (스택/내부 정보 노출 방지)
class ExerciseParseException implements Exception {
  final String message;
  ExerciseParseException(this.message);
  @override
  String toString() => 'ExerciseParseException: $message';
}

class Exercise {
  final String id;
  final String name;
  final int sets;
  final int reps;
  final double weight;
  final List<bool> setStatus;
  final List<int?> setRpe;
  final List<double> setWeights;
  final List<int> setReps;

  /// 세트별 실제 수행 반복수 또는 유산소 시간(분). null은 별도 기록 없음.
  /// setReps는 계획값이며, 미달 0회도 실제값 0으로 보존한다.
  final List<int?> setActualReps;
  final List<WorkoutInterval?> cardioIntervals;
  final List<bool> setFailed;
  final bool isBodyweight;
  final bool isCardio;
  final CalendarExerciseDetails? calendarDetails;

  Exercise({
    required this.id,
    required this.name,
    required this.sets,
    required this.reps,
    required this.weight,
    this.setStatus = const [],
    this.setRpe = const [],
    List<double>? setWeights,
    List<int>? setReps,
    List<int?>? setActualReps,
    List<WorkoutInterval?>? cardioIntervals,
    List<bool>? setFailed,
    this.isBodyweight = false,
    this.isCardio = false,
    this.calendarDetails,
  })  : setWeights = setWeights ?? List.filled(sets, weight),
        setReps = setReps ?? List.filled(sets, reps),
        setActualReps = _normalizeActualReps(setActualReps, sets),
        cardioIntervals = List.unmodifiable(List<WorkoutInterval?>.generate(
            sets,
            (index) =>
                cardioIntervals == null || index >= cardioIntervals.length
                    ? null
                    : cardioIntervals[index])),
        setFailed = setFailed ?? List.filled(sets, false);

  factory Exercise.initial({
    required String id,
    required String name,
    required int sets,
    required int reps,
    required double weight,
    bool isBodyweight = false,
    bool isCardio = false,
    CalendarExerciseDetails? calendarDetails,
  }) {
    return Exercise(
      id: id,
      name: name,
      sets: sets,
      reps: reps,
      weight: weight,
      setStatus: List.filled(sets, false),
      setRpe: List.filled(sets, null),
      setWeights: List.filled(sets, weight),
      setReps: List.filled(sets, reps),
      setFailed: List.filled(sets, false),
      isBodyweight: isBodyweight,
      isCardio: isCardio,
      calendarDetails: calendarDetails,
    );
  }

  int get failedSetCount => setFailed.where((f) => f).length;
  int get completedSetCount => setStatus.where((s) => s).length;
  int get attemptedSetCount => completedSetCount + failedSetCount;

  String targetRepsLabel(int index) {
    final minimum =
        index >= 0 && index < setReps.length ? setReps[index] : reps;
    final details = calendarDetails;
    if (details != null && index >= 0) {
      if (index < details.amrap.length && details.amrap[index]) {
        return '$minimum+';
      }
      final maximum =
          index < details.repMax.length ? details.repMax[index] : null;
      if (maximum != null && maximum > minimum) return '$minimum–$maximum';
    }
    return '$minimum';
  }

  Exercise copyWith({
    String? id,
    String? name,
    int? sets,
    int? reps,
    double? weight,
    List<bool>? setStatus,
    List<int?>? setRpe,
    List<double>? setWeights,
    List<int>? setReps,
    List<int?>? setActualReps,
    List<WorkoutInterval?>? cardioIntervals,
    List<bool>? setFailed,
    bool? isBodyweight,
    bool? isCardio,
    CalendarExerciseDetails? calendarDetails,
  }) {
    return Exercise(
      id: id ?? this.id,
      name: name ?? this.name,
      sets: sets ?? this.sets,
      reps: reps ?? this.reps,
      weight: weight ?? this.weight,
      setStatus: setStatus ?? this.setStatus,
      setRpe: setRpe ?? this.setRpe,
      setWeights: setWeights ?? this.setWeights,
      setReps: setReps ?? this.setReps,
      setActualReps: setActualReps ?? this.setActualReps,
      cardioIntervals: cardioIntervals ?? this.cardioIntervals,
      setFailed: setFailed ?? this.setFailed,
      isBodyweight: isBodyweight ?? this.isBodyweight,
      isCardio: isCardio ?? this.isCardio,
      calendarDetails: calendarDetails ?? this.calendarDetails,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'sets': sets,
        'reps': reps,
        'weight': weight,
        'setStatus': setStatus,
        'setRpe': setRpe,
        'setWeights': setWeights,
        'setReps': setReps,
        'setActualReps': setActualReps,
        if (cardioIntervals.any((interval) => interval != null))
          'cardioIntervals':
              cardioIntervals.map((interval) => interval?.toJson()).toList(),
        'setFailed': setFailed,
        'isBodyweight': isBodyweight,
        'isCardio': isCardio,
        if (calendarDetails != null)
          'calendarDetails': calendarDetails!.toJson(),
      };

  Map<String, dynamic> toDbRow(int routineId, int sortOrder) => {
        'routine_id': routineId,
        'exercise_id': id,
        'name': name,
        'sets': sets,
        'reps': reps,
        'weight': weight,
        'sort_order': sortOrder,
        'is_bodyweight': isBodyweight ? 1 : 0,
        'is_cardio': isCardio ? 1 : 0,
      };

  factory Exercise.fromDbRow(Map<String, dynamic> row) {
    final sets = row['sets'] as int? ?? 3;
    return Exercise(
      id: row['exercise_id']?.toString() ?? '',
      name: row['name']?.toString() ?? '',
      sets: sets,
      reps: row['reps'] as int? ?? 10,
      weight: (row['weight'] as num?)?.toDouble() ?? 0.0,
      setStatus: List.filled(sets, false),
      setRpe: List.filled(sets, null),
      isBodyweight: row['is_bodyweight'] == 1,
      isCardio: row['is_cardio'] == 1,
    );
  }

  factory Exercise.fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString();
    final name = json['name']?.toString();
    if (id == null || id.isEmpty) {
      throw ExerciseParseException('id is required');
    }
    if (name == null || name.isEmpty) {
      throw ExerciseParseException('name is required');
    }

    final sets = _parseInt(json['sets'], 'sets', min: 1);
    final reps = _parseInt(json['reps'], 'reps', min: 1);
    final weight = _parseDouble(json['weight'], 'weight', min: 0);

    final setStatus = _parseBoolList(json['setStatus'], sets);
    final setRpe = _parseNullableIntList(json['setRpe'], sets);
    final setWeights = _parseDoubleList(json['setWeights'], sets, weight);
    final setReps = _parseIntList(json['setReps'], sets, reps);
    final setActualReps = _parseActualReps(json['setActualReps'], sets);
    final intervals = json['cardioIntervals'];
    final setFailed = _parseBoolList(json['setFailed'], sets);

    return Exercise(
      id: id,
      name: name,
      sets: sets,
      reps: reps,
      weight: weight,
      setStatus: setStatus,
      setRpe: setRpe,
      setWeights: setWeights,
      setReps: setReps,
      setActualReps: setActualReps,
      cardioIntervals: intervals is List
          ? intervals.map(WorkoutInterval.fromJson).toList()
          : null,
      setFailed: setFailed,
      isBodyweight: json['isBodyweight'] == true,
      isCardio: json['isCardio'] == true,
      calendarDetails: json['calendarDetails'] is Map
          ? CalendarExerciseDetails.fromJson({
              for (final entry in (json['calendarDetails'] as Map).entries)
                if (entry.key is String) entry.key as String: entry.value,
            })
          : null,
    );
  }

  static int _parseInt(dynamic v, String field, {int min = 0}) {
    if (v == null) return min;
    if (v is int) return v >= min ? v : min;
    if (v is num) return v.toInt().clamp(min, 999);
    final n = int.tryParse(v.toString());
    if (n == null) throw ExerciseParseException('$field must be a number');
    return n.clamp(min, 999);
  }

  static List<int?> _normalizeActualReps(List<int?>? values, int length) {
    if (values?.any((value) => value != null && value < 0) ?? false) {
      throw ArgumentError('실제 반복수와 시간은 0 이상의 정수여야 합니다');
    }
    return List<int?>.unmodifiable(List<int?>.generate(
        length,
        (index) =>
            values != null && index < values.length ? values[index] : null,
        growable: false));
  }

  static List<int?> _parseActualReps(Object? value, int length) {
    if (value == null) return List<int?>.filled(length, null);
    if (value is! List) {
      throw ExerciseParseException('setActualReps must be a list');
    }
    return List<int?>.generate(length, (index) {
      if (index >= value.length || value[index] == null) return null;
      final item = value[index];
      final parsed = item is int
          ? item
          : item is num && item.isFinite && item == item.roundToDouble()
              ? item.toInt()
              : item is String
                  ? int.tryParse(item)
                  : null;
      if (parsed == null || parsed < 0) {
        throw ExerciseParseException(
            'setActualReps must contain nonnegative integers or null');
      }
      return parsed;
    });
  }

  static double _parseDouble(dynamic v, String field, {double min = 0}) {
    if (v == null) return min;
    if (v is num) return v.toDouble().clamp(min, double.infinity);
    final n = double.tryParse(v.toString());
    if (n == null) throw ExerciseParseException('$field must be a number');
    return n.clamp(min, double.infinity);
  }

  static List<bool> _parseBoolList(dynamic v, int length) {
    final result = List.filled(length, false);
    if (v is! List || length <= 0) return result;
    for (int i = 0; i < length && i < v.length; i++) {
      result[i] = v[i] == true;
    }
    return result;
  }

  static List<int?> _parseNullableIntList(dynamic v, int length) {
    final result = List<int?>.filled(length, null);
    if (v is! List || length <= 0) return result;
    for (int i = 0; i < length && i < v.length; i++) {
      final e = v[i];
      if (e == null) continue;
      if (e is int) {
        result[i] = e;
      } else {
        result[i] = int.tryParse(e.toString());
      }
    }
    return result;
  }

  static List<double> _parseDoubleList(dynamic v, int length, double fallback) {
    final result = List<double>.filled(length, fallback);
    if (v is! List || length <= 0) return result;
    for (int i = 0; i < length && i < v.length; i++) {
      final e = v[i];
      if (e is num) {
        result[i] = e.toDouble();
      } else if (e != null) {
        result[i] = double.tryParse(e.toString()) ?? fallback;
      }
    }
    return result;
  }

  static List<int> _parseIntList(dynamic v, int length, int fallback) {
    final result = List<int>.filled(length, fallback);
    if (v is! List || length <= 0) return result;
    for (int i = 0; i < length && i < v.length; i++) {
      final e = v[i];
      if (e is int) {
        result[i] = e;
      } else if (e is num) {
        result[i] = e.toInt();
      } else if (e != null) {
        result[i] = int.tryParse(e.toString()) ?? fallback;
      }
    }
    return result;
  }
}
