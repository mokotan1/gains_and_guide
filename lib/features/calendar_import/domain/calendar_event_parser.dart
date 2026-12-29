import '../../routine/domain/exercise.dart';
import '../../routine/domain/calendar_exercise_details.dart';
import 'calendar_catalog_matcher.dart';

/// One source row, including unresolved rows, for correction in the preview.
class CalendarExerciseDraft {
  final String id;
  final String rawName;
  final String rawText;
  final Exercise? exercise;
  final List<CatalogMatchCandidate> candidates;
  final List<String> problems;
  final bool requiresCatalogChoice;
  final bool alternative;
  final _CalendarPrescription? _prescription;
  final CalendarCatalogExercise? _automaticCatalog;
  final CalendarExerciseDetails? _details;

  const CalendarExerciseDraft({
    required this.id,
    required this.rawName,
    required this.rawText,
    this.exercise,
    this.candidates = const [],
    this.problems = const [],
    this.requiresCatalogChoice = false,
    this.alternative = false,
  })  : _prescription = null,
        _automaticCatalog = null,
        _details = null;

  CalendarExerciseDraft._({
    required this.id,
    required this.rawName,
    required this.rawText,
    required this.exercise,
    required List<CatalogMatchCandidate> candidates,
    required List<String> problems,
    required this.requiresCatalogChoice,
    required this.alternative,
    required _CalendarPrescription prescription,
    required CalendarCatalogExercise? automaticCatalog,
    required CalendarExerciseDetails details,
  })  : candidates = List.unmodifiable(candidates),
        problems = List.unmodifiable(problems),
        _prescription = prescription,
        _automaticCatalog = automaticCatalog,
        _details = details;

  bool get needsReview =>
      exercise == null || requiresCatalogChoice || problems.isNotEmpty;

  int? get parsedSets => _prescription?.count ?? exercise?.sets;
  int? get parsedReps => _prescription?.targets.firstOrNull ?? exercise?.reps;
  double? get parsedWeight =>
      _prescription?.weights.firstOrNull ?? exercise?.weight;

  /// Catalog confirmation changes the identity, preserving every source set.
  /// Numeric arguments are explicit user corrections; absent arguments never
  /// invent a prescription for an incomplete source row.
  Exercise? resolve({
    CalendarCatalogExercise? catalog,
    int? sets,
    int? reps,
    double? weight,
    bool? bodyweight,
    bool useOriginalName = false,
  }) {
    if (requiresCatalogChoice && catalog == null && !useOriginalName) {
      return null;
    }
    final chosen = useOriginalName ? null : catalog ?? _automaticCatalog;
    final prescription = _prescription;
    if (prescription != null) {
      return prescription.build(
        id: id,
        name: chosen?.displayName ?? rawName,
        catalog: chosen,
        details: _details!,
        sets: sets,
        reps: reps,
        weight: weight,
        bodyweight: bodyweight,
        enforceEventBudget: false,
      );
    }
    // Supports callers constructing a draft around an existing exercise.
    final original = exercise;
    if (original == null) return null;
    if ((sets != null && (sets < 1 || sets > 20)) ||
        (reps != null && (reps < 1 || reps > 500)) ||
        (weight != null && (!weight.isFinite || weight < 0 || weight > 1000))) {
      return null;
    }
    final count = sets ?? original.sets;
    return original.copyWith(
      name: chosen?.displayName ?? (useOriginalName ? rawName : original.name),
      sets: count,
      reps: reps,
      weight: weight,
      setReps: List.generate(
          count, (i) => reps ?? _value(original.setReps, i, original.reps)),
      setWeights: List.generate(count,
          (i) => weight ?? _value(original.setWeights, i, original.weight)),
      setStatus:
          List.generate(count, (i) => _value(original.setStatus, i, false)),
      setRpe:
          List.generate(count, (i) => _value<int?>(original.setRpe, i, null)),
      setActualReps: List.generate(
          count, (i) => _value<int?>(original.setActualReps, i, null)),
      setFailed:
          List.generate(count, (i) => _value(original.setFailed, i, false)),
      isBodyweight: bodyweight,
      isCardio: chosen?.isCardio,
      calendarDetails: original.calendarDetails?.copyWith(
        catalogId: chosen?.catalogId,
        catalogIsCardio: chosen?.isCardio,
      ),
    );
  }
}

class ParsedCalendarEvent {
  final List<CalendarExerciseDraft> planDrafts;
  final List<CalendarExerciseDraft> performedDrafts;
  final List<String> notes;
  final List<String> warnings;
  final bool reportedComplete;
  final double? reportedFatigue;
  final String? fatalError;

  ParsedCalendarEvent({
    List<CalendarExerciseDraft> planDrafts = const [],
    List<CalendarExerciseDraft> performedDrafts = const [],
    List<String> notes = const [],
    List<String> warnings = const [],
    this.reportedComplete = false,
    this.reportedFatigue,
    this.fatalError,
  })  : planDrafts = List.unmodifiable(planDrafts),
        performedDrafts = List.unmodifiable(performedDrafts),
        notes = List.unmodifiable(notes),
        warnings = List.unmodifiable(warnings);
}

/// Bounded, local dictionary extraction followed by a small numeric grammar.
/// Source text is retained even when a row needs human correction.
class CalendarEventParser {
  final CalendarCatalogMatcher matcher;
  const CalendarEventParser(this.matcher);

  static const maxDescriptionLength = 20000;
  static const maxLines = 200;
  static const maxExercises = 40;
  static const maxSetsPerExercise = 20;
  static const maxTotalSets = 200;
  static const maxReps = 500;
  static const maxWeightKg = 1000;
  static const maxMinutes = 1440;

  static final _note = RegExp(
    r'^(?:메모|노트|참고|비고|주의|준비물|휴식|쉬는\s*시간|피로도|'
    r'마지막\s*세트|목표\s*\+|보조\s*[:：]|notes?\b|rest\b|RPE\b|RIR\b|https?://|www\.)',
    caseSensitive: false,
  );
  static final _completion = RegExp(
    r'^(?:[✅✔☑\s]*(?:완(?:료)?|운동\s*완료|수행\s*완료|done|completed?)(?=$|[\s/!.,:：])|[✅✔☑]+\s*$)',
    caseSensitive: false,
  );
  static final _performedHeading = RegExp(
    r'^[\[【#\s]*(?:실적|실제(?:\s*수행)?|수행\s*기록|운동\s*기록|actual|performed|results?)[\]】\s:：]*$',
    caseSensitive: false,
  );
  static final _planHeading = RegExp(
    r'^[\[【#\s]*(?:계획|운동\s*계획|예정|plan(?:ned)?)[\]】\s:：]*$',
    caseSensitive: false,
  );
  static final _noteHeading = RegExp(
    r'^[\[【#\s]*(?:참고|메모|노트|비고|notes?)[\]】\s:：]*$',
    caseSensitive: false,
  );
  static final _trainingMax = RegExp(r'\bTM\b|트레이닝\s*맥스', caseSensitive: false);
  static final _cycle =
      RegExp(r'^(?:C\d+\s+\d+주차|\d+주차\b|사이클\s*\d+)', caseSensitive: false);
  static final _fatigue = RegExp(
      r'(?:피로도|fatigue)\s*[:：=]?\s*(\d+(?:\.\d+)?)\s*/\s*100',
      caseSensitive: false);
  static final _alternative = RegExp(r'또는|혹은|\bor\b', caseSensitive: false);

  ParsedCalendarEvent parse({
    required String title,
    required String description,
    required String sourceId,
  }) {
    if (title.length + description.length > maxDescriptionLength) {
      return ParsedCalendarEvent(
          fatalError: '일정 내용은 $maxDescriptionLength자 이내여야 합니다.');
    }
    final plainTitle = _plainText(title).replaceAll('\n', ' ').trim();
    final lines = _plainText(description).split('\n');
    if (lines.length > maxLines) {
      return ParsedCalendarEvent(fatalError: '일정 설명은 $maxLines줄 이내여야 합니다.');
    }
    final plan = <CalendarExerciseDraft>[];
    final performed = <CalendarExerciseDraft>[];
    final notes = <String>[];
    final warnings = <String>[];
    final combined = '$plainTitle\n${lines.join('\n')}';
    final cycleWeek = CalendarExerciseDetails.trainingWeek(combined);
    final fatigueMatch = _fatigue.firstMatch(combined);
    final fatigueValue = double.tryParse(fatigueMatch?.group(1) ?? '');
    final fatigue =
        fatigueValue != null && fatigueValue <= 100 ? fatigueValue : null;
    var complete = RegExp(r'✅|✔|☑').hasMatch(plainTitle);
    final deload =
        RegExp(r'디로드|deload', caseSensitive: false).hasMatch(combined);
    final hash = _sourceHash(sourceId);
    var totalSets = 0;
    var section = 'plan';
    var limitNoted = false;

    void readRow(String raw, String rowSection) {
      final original = _stripBullet(raw);
      final line = _withoutAnnotations(original,
          protectedMatches: matcher.findMatches(original));
      if (line.isEmpty) return;
      final matches = matcher.findMatches(line);
      final hasNumeric = _hasPrescription(line);
      final alternative = _alternative.hasMatch(line);
      if (!hasNumeric && matches.isEmpty) {
        notes.add(raw);
        return;
      }
      // Two explicitly named prescriptions on one line can be read separately.
      // Alternatives instead describe one choice and retain a single draft.
      final pieces = <_CalendarRow>[];
      if (matches.length > 1 && !alternative) {
        for (var i = 0; i < matches.length; i++) {
          final start = i == 0 ? 0 : matches[i].start;
          final end =
              i + 1 < matches.length ? matches[i + 1].start : line.length;
          final text = line
              .substring(start, end)
              .replaceAll(RegExp(r'[,;/\s]+$'), '')
              .trim();
          pieces.add(
              _CalendarRow(text, [matches[i]], raw, matches[i].matchedText));
        }
      } else {
        pieces.add(_CalendarRow(line, matches, raw, null));
      }
      for (final piece in pieces) {
        if (plan.length + performed.length >= maxExercises) {
          if (!limitNoted) {
            warnings.add('운동은 최대 $maxExercises개까지 미리 봅니다. 나머지 원문을 확인해 주세요.');
            limitNoted = true;
          }
          notes.add(piece.raw);
          continue;
        }
        final rawName =
            piece.name ?? _rawName(piece.text, piece.matches, alternative);
        if (rawName.isEmpty) {
          notes.add(piece.raw);
          continue;
        }
        final candidatesByKey = <String, CatalogMatchCandidate>{};
        for (final match in piece.matches) {
          for (final candidate in match.candidates) {
            candidatesByKey[candidate.entry.key] = candidate;
          }
        }
        if (piece.matches.isEmpty) {
          for (final candidate
              in matcher.suggest(rawName, context: piece.text)) {
            candidatesByKey[candidate.entry.key] = candidate;
          }
        }
        final candidates = candidatesByKey.values.toList(growable: false);
        final automatic = !alternative && piece.matches.length == 1
            ? piece.matches.single.automatic?.entry
            : null;
        final requiresChoice = automatic == null;
        final prescription = _CalendarPrescription.parse(
          piece.text,
          catalogIsCardio: automatic?.isCardio ?? false,
          remainingSets: maxTotalSets - totalSets,
        );
        final problems = <String>[
          ...prescription.problems,
          if (requiresChoice)
            alternative
                ? '대체 운동 중 하나를 선택해 주세요.'
                : candidates.isEmpty
                    ? '운동을 선택하거나 원래 이름으로 확인해 주세요.'
                    : '카탈로그 운동을 확인해 주세요.',
        ];
        final list = rowSection == 'performed' ? performed : plan;
        final id = 'calendar_import_${hash}_${rowSection}_${list.length + 1}';
        final details = CalendarExerciseDetails(
          sourceKey: sourceId,
          rawText: piece.raw,
          // Warmups can precede the main lift. A scheduled recovery day
          // also marks accessories as deloads, so only trust its title lift.
          cycleWeek: rowSection == 'plan' &&
                  (deload
                      ? raw == plainTitle && pieces.length == 1
                      : prescription.amrap.contains(true))
              ? cycleWeek
              : null,
          rawName: rawName,
          catalogId: automatic?.catalogId,
          catalogIsCardio: automatic?.isCardio ?? prescription.isCardio,
          section: rowSection,
          isScheduledDeload: deload,
          reportedFatigue: fatigue,
        );
        final exercise = prescription.build(
          id: id,
          name: automatic?.displayName ?? rawName,
          catalog: automatic,
          details: details,
        );
        if (exercise != null) totalSets += exercise.sets;
        if (prescription.minWeights.any((value) => value != null)) {
          warnings.add('$rawName: 중량 범위와 한 손 기준을 보존했습니다. 운동할 때 중량을 정할 수 있습니다.');
        }
        list.add(CalendarExerciseDraft._(
          id: id,
          rawName: rawName,
          rawText: piece.raw,
          exercise: exercise,
          candidates: candidates,
          problems: problems,
          requiresCatalogChoice: requiresChoice,
          alternative: alternative,
          prescription: prescription,
          automaticCatalog: automatic,
          details: details,
        ));
      }
    }

    if (plainTitle.isNotEmpty) {
      if (_hasPrescription(plainTitle) &&
          (!_trainingMax.hasMatch(plainTitle) ||
              _hasTarget(_withoutAnnotations(plainTitle)))) {
        readRow(plainTitle, 'plan');
      } else {
        notes.add(plainTitle);
      }
    }
    for (final raw in lines) {
      final line = _stripBullet(raw);
      if (line.isEmpty) continue;
      if (_completion.hasMatch(line)) {
        complete = true;
        section = 'performed';
        notes.add(raw);
        continue;
      }
      if (_performedHeading.hasMatch(line)) {
        section = 'performed';
        notes.add(raw);
        continue;
      }
      if (_planHeading.hasMatch(line) ||
          (_cycle.hasMatch(line) && !_hasTarget(_withoutAnnotations(line)))) {
        section = 'plan';
        notes.add(raw);
        continue;
      }
      if (_noteHeading.hasMatch(line)) {
        section = 'note';
        notes.add(raw);
        continue;
      }
      if (RegExp(r'^[-_—=]{3,}$').hasMatch(line)) {
        section = 'plan';
        notes.add(raw);
        continue;
      }
      if (section == 'note' ||
          _note.hasMatch(line) ||
          (_trainingMax.hasMatch(line) &&
              !_hasTarget(_withoutAnnotations(line))) ||
          RegExp(r'^\[.*\]$').hasMatch(line) ||
          RegExp(r'(?:이면|으니|하면|못\s*채우면|다음\s*사이클|무게\s*업|올려\s*보자)')
              .hasMatch(line)) {
        notes.add(raw);
        continue;
      }
      readRow(raw, section);
    }
    return ParsedCalendarEvent(
      planDrafts: plan,
      performedDrafts: performed,
      notes: notes,
      warnings: warnings,
      reportedComplete: complete,
      reportedFatigue: fatigue,
    );
  }

  static bool _hasPrescription(String text) => RegExp(
        r'\d\s*(?:[x×✕*]|kg\b|㎏|g\b|킬로그램|세트|회|분|초|sets?\b|reps?\b|mins?\b|minutes?\b|seconds?\b|secs?\b|km\b)|AMRAP',
        caseSensitive: false,
      ).hasMatch(text);

  static String _stripBullet(String text) => text
      .replaceFirst(RegExp(r'^\s*(?:[•●▪◦‣]+\s*|[-*]+\s+|\d+[.)]\s+)'), '')
      .replaceFirst(RegExp(r'^\s*#{1,6}\s+'), '')
      .trim();

  static bool _hasTarget(String text) => RegExp(
        r'\d\s*(?:[x×✕*]|세트|회|분|초|sets?\b|reps?\b|mins?\b|minutes?\b|seconds?\b|secs?\b)',
        caseSensitive: false,
      ).hasMatch(text);

  static String _withoutAnnotations(String text,
          {List<CatalogTextMatch> protectedMatches = const []}) =>
      text
          .replaceAllMapped(
              RegExp(r'\([^)]*\)|\[[^\]]*\]'),
              (match) => protectedMatches.any((known) =>
                      known.start <= match.start && known.end >= match.end)
                  ? match.group(0)!
                  : RegExp(r'맨몸|체중|body\s*weight|\bbw\b|AMRAP|한\s*손|각\s*손|per\s*hand|each\s*hand',
                              caseSensitive: false)
                          .hasMatch(match.group(0)!)
                      ? ' ${match.group(0)!.substring(1, match.group(0)!.length - 1)} '
                      : ' ')
          .replaceAll(
              RegExp(
                  '(?:\\bTM\\b|트레이닝\\s*맥스)\\s*[:：=]?\\s*${_CalendarPrescription._number}\\s*(?:kg|㎏|킬로그램|g|그램)?',
                  caseSensitive: false),
              '')
          .replaceFirst(
              RegExp(r'(?:휴식|\brest\b|\bRPE\b|\bRIR\b|피로도)\s*[:：=]?.*$',
                  caseSensitive: false),
              '')
          .trim();

  static String _rawName(
      String text, List<CatalogTextMatch> matches, bool alternative) {
    if (matches.isNotEmpty) {
      return alternative
          ? matches.map((match) => match.matchedText).join(' 또는 ')
          : matches.first.matchedText;
    }
    var name = text
        .replaceFirst(RegExp(r'^.*?\bW\d+\s*', caseSensitive: false), '')
        .replaceFirst(RegExp(r'^\s*[✅✔☑⚠🏋️\s]+'), '')
        .replaceFirst(
            RegExp(r'\s*(?:한\s*손|각\s*손|per\s*hand|each\s*hand).*$',
                caseSensitive: false),
            '')
        .split(_CalendarPrescription._prescriptionStart)
        .first
        .replaceAll(RegExp(r'[:：=@()\[\]{}#]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (!RegExp(r'[a-zA-Z가-힣]').hasMatch(name)) name = '';
    return name.length > 100 ? name.substring(0, 100) : name;
  }

  static String _plainText(String value) {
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
    final decoded = value.replaceAllMapped(
        RegExp(r'&(#x[0-9a-f]+|#\d+|[a-z]+);', caseSensitive: false), (match) {
      final entity = match.group(1)!.toLowerCase();
      if (!entity.startsWith('#')) return entities[entity] ?? match.group(0)!;
      final point = entity.startsWith('#x')
          ? int.tryParse(entity.substring(2), radix: 16)
          : int.tryParse(entity.substring(1));
      return point != null &&
              point > 0 &&
              point <= 0x10ffff &&
              !(point >= 0xd800 && point <= 0xdfff)
          ? String.fromCharCode(point)
          : ' ';
    });
    return decoded
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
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

  static String _sourceHash(String sourceId) {
    var hash = 0x811c9dc5;
    for (final unit in sourceId.codeUnits) {
      hash ^= unit;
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

class _CalendarRow {
  final String text;
  final List<CatalogTextMatch> matches;
  final String raw;
  final String? name;
  const _CalendarRow(this.text, this.matches, this.raw, this.name);
}

T _value<T>(List<T> values, int index, T fallback) => values.isEmpty
    ? fallback
    : values[index < values.length ? index : values.length - 1];

class _CalendarPrescription {
  int? count;
  final List<int> targets = [];
  final List<int?> upper = [];
  final List<bool> amrap = [];
  final List<double> weights = [];
  final List<double?> minWeights = [];
  final List<double?> maxWeights = [];
  final List<String> problems = [];
  bool invalidWeight = false;
  bool invalidTarget = false;
  bool bodyweight = false;
  bool perHand = false;
  bool isCardio = false;
  String targetUnit = 'reps';
  double? distanceKm;
  final int remainingSets;

  _CalendarPrescription(this.remainingSets);
  static const _number = r'[-+]?(?:\d+(?:\.\d+)?|\.\d+|NaN|Infinity|inf)';
  static const _range = '(?:\\s*(?:~|–|—|-|\\bto\\b)\\s*($_number))?';
  static final _weight = RegExp(
      '($_number)$_range\\s*(kg|㎏|킬로그램|g|그램)(?![a-z])',
      caseSensitive: false);
  static final _pair = RegExp(
      '($_number)\\s*(?:kg|㎏|킬로그램|g|그램)?\\s*[x×✕*]\\s*($_number)$_range\\s*(\\+|AMRAP)?\\s*(회|reps?|초|seconds?|secs?|s\\b)?',
      caseSensitive: false);
  static final _setCount =
      RegExp('($_number)\\s*(?:세트|sets?)(?![a-z])', caseSensitive: false);
  static final _target = RegExp(
      '($_number)$_range\\s*(\\+|AMRAP)?\\s*(회|reps?|초|seconds?|secs?|s\\b)(?![a-z])',
      caseSensitive: false);
  static final _minute = RegExp('($_number)\\s*(?:분|minutes?|mins?)(?![a-z])',
      caseSensitive: false);
  static final _distance =
      RegExp('($_number)\\s*(?:km|킬로미터)(?![a-z])', caseSensitive: false);
  static final _prescriptionStart = RegExp(
    [
      _weight.pattern,
      _pair.pattern,
      _setCount.pattern,
      _target.pattern,
      _minute.pattern,
      _distance.pattern,
      r'\bAMRAP\b',
    ].join('|'),
    caseSensitive: false,
  );
  static final _unitSet = RegExp(
      '($_number)\\s*(?:kg|㎏|킬로그램|g|그램)\\s*[,;:@]?\\s*($_number)$_range\\s*(\\+|AMRAP)?\\s*(?:회|reps?)',
      caseSensitive: false);
  static final _bw =
      RegExp(r'맨몸|체중|body\s*weight|\bbw\b', caseSensitive: false);
  static final _bodyweightRange = RegExp(
      '(?:맨몸|체중|body\\s*weight|\\bbw\\b)\\s*(?:~|–|—|-)\\s*($_number)\\s*(kg|㎏|킬로그램|g|그램)(?![a-z])',
      caseSensitive: false);

  factory _CalendarPrescription.parse(String line,
      {required bool catalogIsCardio, required int remainingSets}) {
    final result = _CalendarPrescription(remainingSets);
    result.bodyweight = _bw.hasMatch(line);
    result.perHand =
        RegExp(r'한\s*손|각\s*손|per\s*hand|each\s*hand', caseSensitive: false)
            .hasMatch(line);
    final distance = _distance.firstMatch(line);
    if (distance != null) {
      final value = double.tryParse(distance.group(1)!);
      if (value != null && value.isFinite && value > 0 && value <= 1000) {
        result.distanceKm = value;
      } else {
        result.problems.add('거리(km)를 확인해 주세요.');
      }
    }
    final minutes = _minute.allMatches(line).toList();
    if (minutes.isNotEmpty) {
      result.isCardio = true;
      result.targetUnit = 'minutes';
      result.count = 1;
      final target = result._integer(
          minutes.first.group(1), CalendarEventParser.maxMinutes);
      if (minutes.length != 1 || target == null) {
        result.invalidTarget = true;
        result.problems
            .add('유산소 시간은 1~${CalendarEventParser.maxMinutes}분 사이의 정수여야 합니다.');
      } else {
        result.targets.add(target);
      }
      result._validateBudget();
      return result;
    }
    result.isCardio = catalogIsCardio;
    if (catalogIsCardio) {
      result.problems.add('유산소 시간(분)이 필요합니다.');
      result.targetUnit = 'minutes';
      result.count = 1;
      return result;
    }
    final clean = line;
    final pieces = clean.split(RegExp(r'\s*/\s*'));
    final pairs = _pair.allMatches(clean).toList();
    final explicitWeight = _weight.firstMatch(clean);
    final isPerSet = pieces.length > 1 &&
        pieces.every(
            (piece) => _pair.hasMatch(piece) || _unitSet.hasMatch(piece));
    final singleWeightPair = pairs.length == 1 &&
        (pairs.first.group(1)!.contains('.') ||
            RegExp(r'(?:kg|㎏|킬로그램|g|그램)\s*[x×✕*]', caseSensitive: false)
                .hasMatch(pairs.first.group(0)!));
    if (isPerSet || singleWeightPair) {
      result.count = isPerSet ? pieces.length : 1;
      final sets = isPerSet ? pieces : [clean];
      for (final segment in sets) {
        final pair = _pair.firstMatch(segment);
        final unit = pair == null ? _unitSet.firstMatch(segment) : null;
        final weightUnit = _weight.firstMatch(segment)?.group(3) ?? 'kg';
        final amrap =
            RegExp(r'\bAMRAP\b', caseSensitive: false).hasMatch(segment)
                ? 'AMRAP'
                : null;
        if (pair != null) {
          result._addWeight(pair.group(1), null, weightUnit);
          result._addTarget(pair.group(2), pair.group(3),
              pair.group(4) ?? amrap, pair.group(5));
        } else if (unit != null) {
          result._addWeight(unit.group(1), null, weightUnit);
          result._addTarget(
              unit.group(2), unit.group(3), unit.group(4) ?? amrap, '회');
        }
      }
    } else {
      if (explicitWeight != null) {
        final bodyweightRange = _bodyweightRange.firstMatch(clean);
        if (bodyweightRange != null) {
          result._addWeight(
              '0', bodyweightRange.group(1), bodyweightRange.group(2)!);
        } else {
          result._addWeight(explicitWeight.group(1), explicitWeight.group(2),
              explicitWeight.group(3)!);
        }
      }
      if (RegExp(r'\b(?:lbs?|pounds?)\b|파운드', caseSensitive: false)
          .hasMatch(clean)) {
        result.invalidWeight = true;
        result.problems.add('중량은 kg 또는 g로 확인해 주세요.');
      }
      if (pairs.length == 1) {
        result.count = result._integer(
            pairs.first.group(1), CalendarEventParser.maxSetsPerExercise);
        result._addTarget(
            pairs.first.group(2),
            pairs.first.group(3),
            pairs.first.group(4) ??
                (RegExp(r'\bAMRAP\b', caseSensitive: false).hasMatch(clean)
                    ? 'AMRAP'
                    : null),
            pairs.first.group(5));
      } else if (pairs.length > 1) {
        result.problems.add('세트 구분을 확인해 주세요.');
        result.invalidTarget = true;
      } else {
        final counts = _setCount.allMatches(clean).toList();
        final targets = _target.allMatches(clean).toList();
        if (counts.length == 1) {
          result.count = result._integer(
              counts.first.group(1), CalendarEventParser.maxSetsPerExercise);
        }
        if (targets.length == 1) {
          final target = targets.single;
          result._addTarget(target.group(1), target.group(2), target.group(3),
              target.group(4));
          // A standalone timed hold describes one interval, unlike a rep count.
          if (counts.isEmpty && result.targetUnit == 'seconds') {
            result.count = 1;
          }
        } else if (targets.length > 1) {
          result.invalidTarget = true;
          result.problems.add('반복수 또는 시간을 확인해 주세요.');
        }
      }
    }
    if (result.count == null ||
        result.count! < 1 ||
        result.count! > CalendarEventParser.maxSetsPerExercise) {
      result.count = null;
      result.problems.add(
          '세트수는 1~${CalendarEventParser.maxSetsPerExercise} 사이의 정수가 필요합니다.');
    }
    if (result.targets.isEmpty && !result.invalidTarget) {
      result.problems.add('반복수 또는 운동 시간이 필요합니다.');
    }
    result._validateBudget();
    return result;
  }

  int? _integer(String? text, int maximum) {
    final value = int.tryParse(text ?? '');
    return value != null && value >= 1 && value <= maximum ? value : null;
  }

  void _addTarget(
      String? minimum, String? maximum, String? plus, String? unit) {
    if (RegExp(r'초|seconds?|secs?|^s$', caseSensitive: false)
        .hasMatch(unit ?? '')) {
      targetUnit = 'seconds';
    }
    final low = _integer(minimum, CalendarEventParser.maxReps);
    final high =
        maximum == null ? null : _integer(maximum, CalendarEventParser.maxReps);
    if (low == null || (maximum != null && (high == null || high < low))) {
      invalidTarget = true;
      problems.add(
          '반복수·초는 1~${CalendarEventParser.maxReps} 사이여야 하며 범위는 작은 값부터 입력해야 합니다.');
      return;
    }
    targets.add(low);
    upper.add(high);
    amrap.add(plus != null && plus.trim().isNotEmpty);
  }

  void _addWeight(String? minimum, String? maximum, String unit) {
    final divisor =
        RegExp(r'^(?:g|그램)$', caseSensitive: false).hasMatch(unit) ? 1000 : 1;
    final rawLow = double.tryParse(minimum ?? '');
    final rawHigh = maximum == null ? null : double.tryParse(maximum);
    final low = rawLow == null ? null : rawLow / divisor;
    final high = rawHigh == null ? null : rawHigh / divisor;
    if (low == null ||
        !low.isFinite ||
        low < 0 ||
        low > CalendarEventParser.maxWeightKg ||
        (maximum != null &&
            (high == null ||
                !high.isFinite ||
                high < low ||
                high > CalendarEventParser.maxWeightKg))) {
      invalidWeight = true;
      problems.add('중량은 0~${CalendarEventParser.maxWeightKg}kg 범위여야 합니다.');
      return;
    }
    weights.add(high == null || high == low ? low : 0);
    minWeights.add(high == null ? null : low);
    maxWeights.add(high);
  }

  void _validateBudget() {
    if (count != null && count! > remainingSets) {
      problems.add('전체 세트수는 ${CalendarEventParser.maxTotalSets} 이하여야 합니다.');
    }
  }

  Exercise? build({
    required String id,
    required String name,
    required CalendarCatalogExercise? catalog,
    required CalendarExerciseDetails details,
    int? sets,
    int? reps,
    double? weight,
    bool? bodyweight,
    bool enforceEventBudget = true,
  }) {
    final size = sets ?? count;
    final maxTarget = targetUnit == 'minutes'
        ? CalendarEventParser.maxMinutes
        : CalendarEventParser.maxReps;
    if (size == null ||
        size < 1 ||
        size > CalendarEventParser.maxSetsPerExercise ||
        (enforceEventBudget && size > remainingSets) ||
        (reps == null && (invalidTarget || targets.isEmpty)) ||
        (reps != null && (reps < 1 || reps > maxTarget)) ||
        (invalidWeight && weight == null) ||
        (weight != null &&
            (!weight.isFinite ||
                weight < 0 ||
                weight > CalendarEventParser.maxWeightKg))) {
      return null;
    }
    final targetValues =
        List<int>.generate(size, (i) => reps ?? _value(targets, i, 0));
    final upperValues = List<int?>.generate(
        size, (i) => reps != null ? null : _value<int?>(upper, i, null));
    final amrapValues = List.generate(
        size, (i) => reps != null ? false : _value(amrap, i, false));
    final weightValues =
        List<double>.generate(size, (i) => weight ?? _value(weights, i, 0.0));
    final performed = details.section == 'performed';
    final concrete = List.generate(
        size, (i) => performed && upperValues[i] == null && !amrapValues[i]);
    final savedDetails = CalendarExerciseDetails(
      sourceKey: details.sourceKey,
      rawText: details.rawText,
      cycleWeek: details.cycleWeek,
      rawName: details.rawName,
      catalogId: catalog?.catalogId,
      catalogIsCardio: catalog?.isCardio ?? isCardio,
      section: details.section,
      isScheduledDeload: details.isScheduledDeload,
      reportedFatigue: details.reportedFatigue,
      repMax: upperValues,
      amrap: amrapValues,
      minWeights: List<double?>.generate(size,
          (i) => weight != null ? null : _value<double?>(minWeights, i, null)),
      maxWeights: List<double?>.generate(size,
          (i) => weight != null ? null : _value<double?>(maxWeights, i, null)),
      perHand: perHand,
      targetUnit: targetUnit,
      distanceKm: distanceKm,
      plannedWeights: !performed && details.cycleWeek != null
          ? weightValues
          : details.plannedWeights,
    );
    return Exercise(
      id: id,
      name: name,
      sets: size,
      reps: targetValues.first,
      weight: weightValues.first,
      setStatus: concrete,
      setRpe: List.filled(size, null),
      setWeights: weightValues,
      setReps: targetValues,
      setActualReps: List<int?>.generate(
          size, (i) => concrete[i] ? targetValues[i] : null),
      setFailed: List.filled(size, false),
      isBodyweight: bodyweight ?? this.bodyweight,
      isCardio: catalog?.isCardio ?? isCardio,
      calendarDetails: savedDetails,
    );
  }
}
