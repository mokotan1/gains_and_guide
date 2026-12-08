import '../../routine/domain/exercise.dart';

/// A preview of explicitly prescribed exercise values in a calendar description.
/// Invalid rows are retained as issues so a preview cannot import a partial plan.
class ParsedCalendarRoutine {
  final List<Exercise> exercises;
  final List<String> issues;
  final List<String> warnings;

  ParsedCalendarRoutine({
    required List<Exercise> exercises,
    required List<String> issues,
    required List<String> warnings,
  })  : exercises = List.unmodifiable(exercises),
        issues = List.unmodifiable(issues),
        warnings = List.unmodifiable(warnings);

  bool get canImport => exercises.isNotEmpty && issues.isEmpty;
}

/// Parses text locally. HTML is treated as text; links are never followed.
class CalendarRoutineParser {
  const CalendarRoutineParser();

  static const maxDescriptionLength = 20000;
  static const maxLines = 200;
  static const maxExercises = 40;
  static const maxSetsPerExercise = 20;
  static const maxTotalSets = 200;
  static const maxReps = 500;
  static const maxMinutes = 1440;
  static const maxWeightKg = 1000;

  static const _number = r'[-+]?(?:\d+(?:\.\d+)?|\.\d+|NaN|Infinity|inf)';
  static final _weight =
      RegExp('($_number)\\s*(?:kg|㎏|킬로그램)(?![a-z])', caseSensitive: false);
  static final _sets =
      RegExp('($_number)\\s*(?:세트|sets?)(?![a-z])', caseSensitive: false);
  static final _reps =
      RegExp('($_number)\\s*(?:회|reps?)(?![a-z])', caseSensitive: false);
  static final _setsByReps = RegExp(
      '($_number)\\s*[x×✕*]\\s*($_number)(?:\\s*회)?',
      caseSensitive: false);
  static final _minutes = RegExp('($_number)\\s*(?:분|minutes?|mins?)(?![a-z])',
      caseSensitive: false);
  static final _bodyweight =
      RegExp(r'맨몸|체중|body\s*weight|\bbw\b', caseSensitive: false);
  static final _seconds = RegExp(
      r'(?:\d|NaN|Infinity)\s*(?:초|seconds?|secs?|s\b)',
      caseSensitive: false);
  static final _pounds =
      RegExp(r'(?:lbs?|pounds?)\b|파운드', caseSensitive: false);
  static final _range =
      RegExp(r'\d\s*(?:[-~–—]|to)\s*\d', caseSensitive: false);
  static final _annotation = RegExp(
      r'(?:\bRPE|\bRIR)\s*[:=]?\s*\d+(?:\.\d+)?|'
      r'(?:휴식|\brest)\s*[:=]?\s*\d+(?:\.\d+)?\s*(?:초|분|seconds?|secs?|s\b|minutes?|mins?)',
      caseSensitive: false);
  static final _note = RegExp(
      r'^(?:메모|노트|참고|비고|주의|준비물|휴식|쉬는\s*시간|'
      r'notes?\b|rest\b|RPE\b|RIR\b|https?://|www\.)',
      caseSensitive: false);
  static final _heading = RegExp(
      r'^(?:day\s*\d+|[월화수목금토일]요일|\d{4}[-./]\d{1,2}[-./]\d{1,2})\s*[:\-]?.*$',
      caseSensitive: false);
  static final _knownExercise = RegExp(
      r'스쿼트|벤치|데드리프트|풀다운|풀업|푸시업|푸쉬업|턱걸이|'
      r'프레스|레그|런지|플랭크|크런치|컬|딥스|걷기|달리기|러닝|사이클|'
      r'\b(?:squat|bench|deadlift|pullup|pull\s*up|pushup|push\s*up|'
      r'press|lunge|plank|curl|row|walk|running|cycling)\b',
      caseSensitive: false);

  ParsedCalendarRoutine parse(String description, {required String sourceId}) {
    final exercises = <Exercise>[];
    final issues = <String>[];
    final warnings = <String>[];
    if (description.length > maxDescriptionLength) {
      return ParsedCalendarRoutine(
          exercises: exercises,
          issues: ['설명은 $maxDescriptionLength자 이내로 입력해 주세요.'],
          warnings: warnings);
    }
    final lines = _plainText(description).split('\n');
    if (lines.length > maxLines) {
      return ParsedCalendarRoutine(
          exercises: exercises,
          issues: ['설명은 $maxLines줄 이내로 입력해 주세요.'],
          warnings: warnings);
    }
    var totalSets = 0;
    final sourceHash = _sourceHash(sourceId);
    for (var index = 0; index < lines.length; index++) {
      final markdownHeading = RegExp(r'^\s*#{1,6}\s+').hasMatch(lines[index]);
      var line = lines[index]
          .replaceFirst(RegExp(r'^\s*(?:[•●▪◦‣]+\s*|[-*]+\s+|\d+[.)]\s+)'), '')
          .replaceFirst(RegExp(r'^\s*#{1,6}\s+'), '')
          .trim();
      if (line.isEmpty) continue;
      final prefix = '${index + 1}줄';
      final hasPrescription = [
        _weight,
        _sets,
        _reps,
        _setsByReps,
        _minutes,
        _bodyweight
      ].any((pattern) => pattern.hasMatch(line));
      if (_note.hasMatch(line) ||
          ((markdownHeading || _heading.hasMatch(line)) && !hasPrescription)) {
        warnings.add('$prefix: 제목 또는 메모를 제외했습니다.');
        continue;
      }
      final withoutAnnotations = line.replaceAll(_annotation, '');
      if (withoutAnnotations != line) {
        warnings.add('$prefix: RPE·휴식 메모는 운동 기록에 넣지 않았습니다.');
        line = withoutAnnotations
            .replaceAll(RegExp(r'[(\[][\s,;/]*[)\]]'), '')
            .replaceAll(RegExp(r'[\s,;]+$'), '');
      }
      try {
        if (RegExp(r'-\s+\d').hasMatch(line)) {
          throw const _InvalidRow('세트수·반복수·시간은 양수, 중량은 0 이상이어야 합니다.');
        }
        if (_range.hasMatch(line)) {
          throw const _InvalidRow('범위 대신 확정된 세트수·반복수·중량을 입력해 주세요.');
        }
        if (_pounds.hasMatch(line)) {
          throw const _InvalidRow('파운드(lb)는 지원하지 않습니다. 중량을 kg으로 입력해 주세요.');
        }
        if (_seconds.hasMatch(line)) {
          throw const _InvalidRow(
              '초 단위 운동은 지원하지 않습니다. 반복수(회) 또는 유산소 시간(분)을 명시해 주세요.');
        }
        if (!RegExp(r'\d|NaN|Infinity', caseSensitive: false).hasMatch(line)) {
          if (_knownExercise.hasMatch(line)) {
            throw const _InvalidRow('세트수·반복수, 또는 유산소 시간(분)이 필요합니다.');
          }
          warnings.add('$prefix: 제목 또는 메모를 제외했습니다.');
          continue;
        }
        final exercise =
            _parseLine(line, 'calendar_import_${sourceHash}_${index + 1}');
        if (exercises.length >= maxExercises) {
          throw const _InvalidRow('운동은 최대 $maxExercises개까지 가져올 수 있습니다.');
        }
        if (totalSets + exercise.sets > maxTotalSets) {
          throw const _InvalidRow('전체 세트수는 $maxTotalSets세트 이하여야 합니다.');
        }
        exercises.add(exercise);
        totalSets += exercise.sets;
        if (!exercise.isCardio &&
            line.split(RegExp(r'[/;,]')).any((segment) =>
                !_weight.hasMatch(segment) && !_bodyweight.hasMatch(segment))) {
          warnings.add('$prefix: 중량 미입력 세트는 0kg으로 가져옵니다. 직접 중량을 설정해 주세요.');
        }
      } on _InvalidRow catch (error) {
        issues.add('$prefix: ${error.message}');
      }
    }
    if (exercises.isEmpty && issues.isEmpty) {
      issues.add('가져올 운동이 없습니다. 운동명과 세트수·반복수·중량 또는 시간을 입력해 주세요.');
    }
    return ParsedCalendarRoutine(
        exercises: exercises, issues: issues, warnings: warnings);
  }

  Exercise _parseLine(String line, String id) {
    final segments = line.split(RegExp(r'[/;,]'));
    if (segments.length > 1) return _parsePerSet(segments, id);
    final minuteMatches = _minutes.allMatches(line).toList();
    if (minuteMatches.isNotEmpty) {
      if (minuteMatches.length != 1 ||
          _sets.hasMatch(line) ||
          _reps.hasMatch(line) ||
          _setsByReps.hasMatch(line) ||
          _weight.hasMatch(line) ||
          _bodyweight.hasMatch(line)) {
        throw const _InvalidRow('유산소는 운동명과 시간(분)만 한 줄에 입력해 주세요.');
      }
      final minutes =
          _positiveInt(minuteMatches.single.group(1)!, maxMinutes, '시간(분)');
      final name = _name(line.replaceAll(_minutes, ''));
      return Exercise.initial(
          id: id,
          name: name,
          sets: 1,
          reps: minutes,
          weight: 0,
          isCardio: true);
    }
    final multiplication = _setsByReps.allMatches(line).toList();
    final outsideMultiplication = line.replaceAll(_setsByReps, '');
    final setMatches = _sets.allMatches(outsideMultiplication).toList();
    final repMatches = _reps.allMatches(outsideMultiplication).toList();
    late int sets;
    late int reps;
    var name = line;
    if (multiplication.length == 1 &&
        setMatches.isEmpty &&
        repMatches.isEmpty) {
      sets = _positiveInt(
          multiplication.single.group(1)!, maxSetsPerExercise, '세트수');
      reps = _positiveInt(multiplication.single.group(2)!, maxReps, '반복수');
      name = name.replaceAll(_setsByReps, '');
    } else if (multiplication.isEmpty &&
        setMatches.length == 1 &&
        repMatches.length == 1) {
      sets =
          _positiveInt(setMatches.single.group(1)!, maxSetsPerExercise, '세트수');
      reps = _positiveInt(repMatches.single.group(1)!, maxReps, '반복수');
      name = name.replaceAll(_sets, '').replaceAll(_reps, '');
    } else {
      throw const _InvalidRow('세트수와 반복수를 각각 한 번 입력해 주세요. 예: 3세트 10회 또는 3x10.');
    }
    final load = _load(name);
    return Exercise.initial(
        id: id,
        name: _name(load.name),
        sets: sets,
        reps: reps,
        weight: load.weight,
        isBodyweight: load.isBodyweight);
  }

  // Explicit slash/comma-separated prescriptions represent one set each.
  // Example: 스쿼트 60kg 10회 / 65kg 8회 / 70kg 6회
  Exercise _parsePerSet(List<String> segments, String id) {
    if (segments.length > maxSetsPerExercise) {
      throw const _InvalidRow('한 운동은 $maxSetsPerExercise세트 이하여야 합니다.');
    }
    final weights = <double>[];
    final reps = <int>[];
    String? name;
    bool? bodyweight;
    for (var index = 0; index < segments.length; index++) {
      var segment = segments[index];
      final setMatches = _sets.allMatches(segment).toList();
      if (setMatches.isNotEmpty) {
        if (setMatches.length != 1 ||
            _positiveInt(
                    setMatches.single.group(1)!, maxSetsPerExercise, '세트 순서') !=
                index + 1) {
          throw const _InvalidRow('세트별 입력은 1세트, 2세트 순서로 입력해 주세요.');
        }
        segment = segment.replaceAll(_sets, '');
      }
      final repMatches = _reps.allMatches(segment).toList();
      if (repMatches.length != 1 ||
          _setsByReps.hasMatch(segment) ||
          _minutes.hasMatch(segment)) {
        throw const _InvalidRow('세트별 입력에는 각 세트의 반복수(회)가 필요합니다.');
      }
      reps.add(_positiveInt(repMatches.single.group(1)!, maxReps, '반복수'));
      final load = _load(segment.replaceAll(_reps, ''));
      final remaining = _cleanName(load.name);
      if (index == 0) {
        name = _name(remaining);
        bodyweight = load.isBodyweight;
      } else if ((remaining.isNotEmpty && _name(remaining) != name) ||
          load.isBodyweight != bodyweight) {
        throw const _InvalidRow('서로 다른 운동이나 맨몸·중량 운동은 줄을 나누어 입력해 주세요.');
      }
      weights.add(load.weight);
    }
    return Exercise.initial(
            id: id,
            name: name!,
            sets: segments.length,
            reps: reps.first,
            weight: weights.first,
            isBodyweight: bodyweight!)
        .copyWith(setWeights: weights, setReps: reps);
  }

  _Load _load(String value) {
    final weightMatches = _weight.allMatches(value).toList();
    final isBodyweight = _bodyweight.hasMatch(value);
    if (weightMatches.length > 1) {
      throw const _InvalidRow('한 세트의 중량은 kg으로 한 번 입력해 주세요.');
    }
    final weight = weightMatches.isEmpty
        ? 0.0
        : double.tryParse(weightMatches.single.group(1)!);
    if (weight == null ||
        !weight.isFinite ||
        weight < 0 ||
        weight > maxWeightKg) {
      throw const _InvalidRow('중량은 0~$maxWeightKg kg 사이의 유한한 수여야 합니다.');
    }
    if (isBodyweight && weight != 0) {
      throw const _InvalidRow('맨몸과 추가 중량은 함께 해석할 수 없습니다. 중량을 kg으로 명시해 주세요.');
    }
    return _Load(value.replaceAll(_weight, '').replaceAll(_bodyweight, ''),
        weight, isBodyweight);
  }

  int _positiveInt(String value, int max, String label) {
    final parsed = int.tryParse(value);
    if (parsed == null || parsed < 1 || parsed > max) {
      throw _InvalidRow('$label은 1~$max 사이의 정수여야 합니다.');
    }
    return parsed;
  }

  String _cleanName(String value) => value
      .replaceAll(RegExp(r'[:：=@()\[\]{}#]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  String _name(String value) {
    final name = _cleanName(value);
    if (name.isEmpty ||
        name.length > 100 ||
        !RegExp(r'[a-zA-Z가-힣]').hasMatch(name) ||
        RegExp(r'\d|https?://|www\.|[<>]|\b(?:NaN|Infinity|inf|kg|reps?|sets?|mins?|RPE|RIR|rest)\b|세트|회|킬로그램|휴식',
                caseSensitive: false)
            .hasMatch(name)) {
      throw const _InvalidRow(
          '운동명 또는 단위를 확인해 주세요. 숫자는 세트·회·kg·분 단위와 함께 입력해야 합니다.');
    }
    return name;
  }

  String _plainText(String description) {
    var text = description.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    const entities = {
      'nbsp': ' ',
      'amp': '&',
      'lt': '<',
      'gt': '>',
      'quot': '"',
      'apos': "'",
      'times': '×',
      'bull': '•',
      'ndash': '–',
      'mdash': '—'
    };
    text = text.replaceAllMapped(
        RegExp(r'&(#x[0-9a-f]+|#\d+|[a-z]+);', caseSensitive: false), (match) {
      final entity = match.group(1)!.toLowerCase();
      if (!entity.startsWith('#')) return entities[entity] ?? match.group(0)!;
      final codePoint = entity.startsWith('#x')
          ? int.tryParse(entity.substring(2), radix: 16)
          : int.tryParse(entity.substring(1));
      return codePoint != null &&
              codePoint > 0 &&
              codePoint <= 0x10ffff &&
              !(codePoint >= 0xd800 && codePoint <= 0xdfff)
          ? String.fromCharCode(codePoint)
          : ' ';
    });
    return text
        .replaceAll(
            RegExp(r'<(script|style)\b[^>]*>[\s\S]*?</\1\s*>',
                caseSensitive: false),
            '\n')
        .replaceAll(
            RegExp(r'<\s*br\b[^>]*>|</?\s*(?:p|div|li|ul|ol|h[1-6])\b[^>]*>',
                caseSensitive: false),
            '\n')
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('\u2212', '-')
        .replaceAll('\u00a0', ' ');
  }

  String _sourceHash(String sourceId) {
    var hash = 0x811c9dc5;
    for (final unit in sourceId.codeUnits) {
      hash ^= unit;
      // FNV-1a multiplication written as shifts to stay exact on Dart web.
      hash = (hash +
              (hash << 1) +
              (hash << 4) +
              (hash << 7) +
              (hash << 8) +
              (hash << 24)) &
          0xffffffff;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}

class _InvalidRow implements Exception {
  final String message;
  const _InvalidRow(this.message);
}

class _Load {
  final String name;
  final double weight;
  final bool isBodyweight;
  const _Load(this.name, this.weight, this.isBodyweight);
}
