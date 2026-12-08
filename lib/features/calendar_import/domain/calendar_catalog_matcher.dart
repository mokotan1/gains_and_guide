import '../../../core/data/exercise_name_ko.dart';

/// A catalog row supplied by the caller, using the installed database's ID.
class CalendarCatalogExercise {
  const CalendarCatalogExercise({
    required this.catalogId,
    required this.isCardio,
    required this.name,
    required this.displayName,
    this.equipment = '',
    this.category = '',
    this.aliases = const [],
  });

  final int catalogId;
  final bool isCardio;
  final String name, displayName, equipment, category;
  final List<String> aliases;

  String get key => '${isCardio ? 'cardio' : 'strength'}:$catalogId';
}

class CatalogMatchCandidate {
  const CatalogMatchCandidate({
    required this.entry,
    required this.isExact,
    required this.score,
    this.reason = '',
  }) : _preferred = false;

  const CatalogMatchCandidate._preferred({
    required this.entry,
    required this.score,
    required this.reason,
  })  : isExact = true,
        _preferred = true;

  final CalendarCatalogExercise entry;
  final bool isExact;

  /// A deterministic ranking value, not a confidence or probability.
  final double score;
  final String reason;
  final bool _preferred;
}

class CatalogTextMatch {
  const CatalogTextMatch({
    required this.start,
    required this.end,
    required this.matchedText,
    required this.candidates,
  });

  /// UTF-16 offsets in the original input, suitable for String.substring.
  final int start, end;
  final String matchedText;
  final List<CatalogMatchCandidate> candidates;

  /// Fuzzy results and unresolved generic aliases always need confirmation.
  CatalogMatchCandidate? get automatic {
    final exact = candidates.where((candidate) => candidate.isExact).toList();
    final preferred = exact.where((candidate) => candidate._preferred).toList();
    if (preferred.length == 1) return preferred.single;
    return exact.length == 1 ? exact.single : null;
  }
}

/// Local dictionary extraction with Aho-Corasick, followed by bounded bigram
/// retrieval and Levenshtein ranking for suggestions. No catalog ID is inferred.
class CalendarCatalogMatcher {
  CalendarCatalogMatcher(
    Iterable<CalendarCatalogExercise> catalog, {
    Map<String, String> preferredAliases = const {},
  }) {
    final entries = <String, CalendarCatalogExercise>{
      for (final entry in catalog) entry.key: entry,
    };
    for (final entry in entries.values) {
      final aliases = <String>{
        entry.name,
        entry.displayName,
        ...entry.aliases,
        ...ExerciseNameKo.searchNames(entry.name),
      };
      final features = _Features.fromText(
        '${entry.name} ${entry.displayName} ${entry.equipment}'
        '${normalize(entry.equipment) == 'none' ? ' bodyweight' : ''}',
      );
      // Curated aliases can supply an omitted descriptor, e.g. the seed's
      // medium-grip bench press also has the explicit alias 플랫 벤치 프레스.
      // Never replace a descriptor already specified by the canonical row.
      final aliasFeatures = _Features.fromText(aliases.join(' '));
      for (final group in aliasFeatures.groups.entries) {
        features.groups.putIfAbsent(group.key, () => group.value);
      }
      _featuresByKey[entry.key] = features;
      for (final alias in aliases) {
        _addAlias(alias, entry);
      }
    }
    // The caller scopes these preferences to the signed-in user. Stale IDs are
    // ignored, and custom user aliases enter the same constrained dictionary.
    for (final preference in preferredAliases.entries) {
      final entry = entries[preference.value];
      final alias = normalize(preference.key);
      if (entry == null || alias.isEmpty) continue;
      _preferredAliases[alias] = entry.key;
      _addAlias(preference.key, entry);
    }
    _buildIndexes();
  }

  static const _maxSuggestions = 8;
  static const _maxRetrievedAliases = 96;
  final _aliases = <String, Map<String, CalendarCatalogExercise>>{};
  final _preferredAliases = <String, String>{};
  final _featuresByKey = <String, _Features>{};
  final _nodes = <_TrieNode>[_TrieNode()];
  final _bigramIndex = <String, Set<String>>{};
  final _aliasGrams = <String, Set<String>>{};
  final _aliasesWithComma = <String>{};
  final _aliasClosingSymbols = <String, Set<String>>{};

  static String normalize(String text) => _NormalizedText.from(text).value;

  void _addAlias(String raw, CalendarCatalogExercise entry) {
    final alias = normalize(raw);
    if (alias.isEmpty) return;
    if (raw.contains(',')) _aliasesWithComma.add(alias);
    final closing = RegExp(r'[)\]}]+$').firstMatch(raw.trim())?.group(0);
    if (closing != null) {
      (_aliasClosingSymbols[alias] ??= {}).addAll(closing.split(''));
    }
    (_aliases[alias] ??= {})[entry.key] = entry;
  }

  void _buildIndexes() {
    for (final alias in _aliases.keys) {
      var state = 0;
      for (final unit in alias.codeUnits) {
        var next = _nodes[state].next[unit];
        if (next == null) {
          next = _nodes.length;
          _nodes[state].next[unit] = next;
          _nodes.add(_TrieNode());
        }
        state = next;
      }
      _nodes[state].outputs.add(alias);
      final grams = _bigrams(alias);
      _aliasGrams[alias] = grams;
      for (final gram in grams) {
        (_bigramIndex[gram] ??= {}).add(alias);
      }
    }
    final queue = <int>[..._nodes.first.next.values];
    for (var index = 0; index < queue.length; index++) {
      final state = queue[index];
      for (final edge in _nodes[state].next.entries) {
        queue.add(edge.value);
        var fallback = _nodes[state].failure;
        while (fallback != 0 && !_nodes[fallback].next.containsKey(edge.key)) {
          fallback = _nodes[fallback].failure;
        }
        _nodes[edge.value].failure = _nodes[fallback].next[edge.key] ?? 0;
        _nodes[edge.value]
            .outputs
            .addAll(_nodes[_nodes[edge.value].failure].outputs);
      }
    }
  }

  List<CatalogTextMatch> findMatches(String text) {
    if (text.isEmpty || _aliases.isEmpty) return const [];
    final normalized = _NormalizedText.from(text);
    final rawMatches = <_RawMatch>[];
    var state = 0;
    for (var index = 0; index < normalized.value.length; index++) {
      final unit = normalized.value.codeUnitAt(index);
      while (state != 0 && !_nodes[state].next.containsKey(unit)) {
        state = _nodes[state].failure;
      }
      state = _nodes[state].next[unit] ?? 0;
      for (final alias in _nodes[state].outputs) {
        final first = index - alias.length + 1;
        final start = normalized.starts[first];
        var end = normalized.ends[index];
        final closings = _aliasClosingSymbols[alias];
        if (closings != null) {
          var probe = end;
          while (probe < text.length) {
            final unit = text.substring(probe, probe + 1);
            if (closings.contains(unit)) {
              end = ++probe;
            } else if (unit == ' ' || unit == '\t') {
              probe++;
            } else {
              break;
            }
          }
        }
        if (_validSpan(text, start, end, alias)) {
          rawMatches.add(_RawMatch(start, end, alias));
        }
      }
    }
    // Prefer the full compound before considering any nested generic term.
    rawMatches.sort((a, b) {
      final length = b.alias.length.compareTo(a.alias.length);
      return length != 0 ? length : a.start.compareTo(b.start);
    });
    final selected = <_RawMatch>[];
    for (final match in rawMatches) {
      if (!selected.any(
        (other) => match.start < other.end && other.start < match.end,
      )) {
        selected.add(match);
      }
    }
    selected.sort((a, b) => a.start.compareTo(b.start));
    return List.unmodifiable([
      for (var index = 0; index < selected.length; index++)
        CatalogTextMatch(
          start: selected[index].start,
          end: selected[index].end,
          matchedText:
              text.substring(selected[index].start, selected[index].end),
          candidates: _exactCandidates(
            selected[index].alias,
            _localContext(text, selected, index),
          ),
        ),
    ]);
  }

  List<CatalogMatchCandidate> suggest(String query, {String context = ''}) {
    final normalized = normalize(query);
    if (normalized.isEmpty || normalized.length > 256) return const [];
    final explicit = _Features.fromText('$query $context');
    if (_aliases.containsKey(normalized)) {
      return _exactCandidates(normalized, '$query $context')
          .take(_maxSuggestions)
          .toList(growable: false);
    }
    final grams = _bigrams(normalized);
    final overlap = <String, int>{};
    for (final gram in grams) {
      for (final alias in _bigramIndex[gram] ?? const <String>{}) {
        overlap.update(alias, (count) => count + 1, ifAbsent: () => 1);
      }
    }
    final retrieved = overlap.keys.toList()
      ..sort((a, b) {
        final aDice = 2 * overlap[a]! / (grams.length + _aliasGrams[a]!.length);
        final bDice = 2 * overlap[b]! / (grams.length + _aliasGrams[b]!.length);
        final comparison = bDice.compareTo(aDice);
        return comparison != 0 ? comparison : a.compareTo(b);
      });
    final bestByEntry = <String, CatalogMatchCandidate>{};
    for (final alias in retrieved.take(_maxRetrievedAliases)) {
      final maxLength =
          normalized.length > alias.length ? normalized.length : alias.length;
      final distance = _levenshtein(normalized, alias);
      // Avoid unrelated matches sharing only one common character pair.
      if (distance > (maxLength / 3).ceil()) continue;
      final dice =
          2 * overlap[alias]! / (grams.length + _aliasGrams[alias]!.length);
      final score = 100 * (1 - distance / maxLength) + 10 * dice;
      for (final entry in _aliases[alias]!.values) {
        if (!_featuresByKey[entry.key]!.supports(explicit)) continue;
        final candidate = CatalogMatchCandidate(
          entry: entry,
          isExact: false,
          score: score,
          reason: '이름 유사 후보 · 편집 거리 $distance · 확인 필요',
        );
        if (score > (bestByEntry[entry.key]?.score ?? -1)) {
          bestByEntry[entry.key] = candidate;
        }
      }
    }
    final result = bestByEntry.values.toList()..sort(_compareCandidates);
    return List.unmodifiable(result.take(_maxSuggestions));
  }

  List<CatalogMatchCandidate> _exactCandidates(String alias, String context) {
    final explicit = _Features.fromText(context);
    final preferred = _preferredAliases[alias];
    final result = <CatalogMatchCandidate>[];
    for (final entry in _aliases[alias]!.values) {
      if (!_featuresByKey[entry.key]!.supports(explicit)) continue;
      if (entry.key == preferred) {
        result.add(CatalogMatchCandidate._preferred(
          entry: entry,
          score: 1001,
          reason: '저장한 이름 연결 · 카탈로그 일치',
        ));
      } else {
        result.add(CatalogMatchCandidate(
          entry: entry,
          isExact: true,
          score: 1000,
          reason: '카탈로그 이름 또는 별칭 일치',
        ));
      }
    }
    result.sort(_compareCandidates);
    return List.unmodifiable(result);
  }

  static int _compareCandidates(
      CatalogMatchCandidate a, CatalogMatchCandidate b) {
    final comparison = b.score.compareTo(a.score);
    return comparison != 0 ? comparison : a.entry.key.compareTo(b.entry.key);
  }

  bool _validSpan(String text, int start, int end, String alias) {
    final span = text.substring(start, end);
    if (RegExp(r'[\r\n;|+×:]').hasMatch(span) ||
        (span.contains(',') && !_aliasesWithComma.contains(alias))) {
      return false;
    }
    bool asciiLetter(String value) => RegExp(r'[a-zA-Z]').hasMatch(value);
    // Compact prescriptions may immediately follow names (e.g. OHP3x8), but
    // English aliases must not be extracted from inside unrelated words.
    if (asciiLetter(alias[0]) &&
        start > 0 &&
        asciiLetter(text.substring(start - 1, start))) {
      return false;
    }
    if (asciiLetter(alias[alias.length - 1]) &&
        end < text.length &&
        asciiLetter(text.substring(end, end + 1))) {
      return false;
    }
    if (RegExp(r'^\d').hasMatch(alias) &&
        start > 0 &&
        RegExp(r'\d').hasMatch(text.substring(start - 1, start))) {
      return false;
    }
    return true;
  }

  static String _localContext(String text, List<_RawMatch> matches, int index) {
    final match = matches[index];
    var left = index == 0 ? 0 : matches[index - 1].end;
    var right =
        index + 1 == matches.length ? text.length : matches[index + 1].start;
    final separators = RegExp(r'[\r\n,;|+]');
    for (final separator in separators.allMatches(text, left)) {
      if (separator.start < match.start) {
        left = separator.end;
      } else if (separator.start >= match.end) {
        right = separator.start < right ? separator.start : right;
        break;
      }
    }
    // Sets/reps divide adjoining exercises even when the user omits commas.
    final prefix = text.substring(left, match.start);
    final lastDigit = prefix.lastIndexOf(RegExp(r'\d'));
    if (lastDigit >= 0) left += lastDigit + 1;
    final suffix = text.substring(match.end, right);
    final firstDigit = suffix.indexOf(RegExp(r'\d'));
    if (firstDigit >= 0) right = match.end + firstDigit;
    return text.substring(left, right);
  }

  static Set<String> _bigrams(String value) {
    if (value.length < 2) return {value};
    return {
      for (var index = 0; index + 1 < value.length; index++)
        value.substring(index, index + 2),
    };
  }

  static int _levenshtein(String left, String right) {
    var previous = List<int>.generate(right.length + 1, (index) => index);
    for (var row = 1; row <= left.length; row++) {
      final current = List<int>.filled(right.length + 1, 0)..[0] = row;
      for (var column = 1; column <= right.length; column++) {
        final deletion = previous[column] + 1;
        final insertion = current[column - 1] + 1;
        final substitution = previous[column - 1] +
            (left.codeUnitAt(row - 1) == right.codeUnitAt(column - 1) ? 0 : 1);
        var best = deletion < insertion ? deletion : insertion;
        if (substitution < best) best = substitution;
        current[column] = best;
      }
      previous = current;
    }
    return previous.last;
  }
}

class _TrieNode {
  final next = <int, int>{};
  final outputs = <String>[];
  int failure = 0;
}

class _RawMatch {
  const _RawMatch(this.start, this.end, this.alias);
  final int start, end;
  final String alias;
}

class _NormalizedText {
  const _NormalizedText(this.value, this.starts, this.ends);

  factory _NormalizedText.from(String original) {
    final value = StringBuffer();
    final starts = <int>[];
    final ends = <int>[];
    var offset = 0;
    for (var rune in original.runes) {
      final width = rune > 0xffff ? 2 : 1;
      if (rune >= 0xff01 && rune <= 0xff5e) rune -= 0xfee0;
      final lowered = String.fromCharCode(rune).toLowerCase();
      for (final unit in lowered.codeUnits) {
        if ((unit >= 0x61 && unit <= 0x7a) ||
            (unit >= 0x30 && unit <= 0x39) ||
            (unit >= 0xac00 && unit <= 0xd7a3) ||
            (unit >= 0x1100 && unit <= 0x11ff) ||
            (unit >= 0x3130 && unit <= 0x318f)) {
          value.writeCharCode(unit);
          starts.add(offset);
          ends.add(offset + width);
        }
      }
      offset += width;
    }
    return _NormalizedText(value.toString(), starts, ends);
  }

  final String value;
  final List<int> starts, ends;
}

class _Features {
  const _Features(this.groups);

  factory _Features.fromText(String text) {
    final normalized = CalendarCatalogMatcher.normalize(text);
    final lower = text.toLowerCase();
    final groups = <String, Set<String>>{};
    for (final group in _terms.entries) {
      for (final feature in group.value.entries) {
        if (feature.value.any((term) {
          if (RegExp(r'^[a-z ]+$').hasMatch(term)) {
            final pattern = term == 'widegrip'
                ? r'wide[\s_-]*grip'
                : term == 'closegrip'
                    ? r'close[\s_-]*grip'
                    : term.replaceAll(' ', r'[\s_-]*');
            return RegExp('(^|[^a-z])$pattern([^a-z]|\$)').hasMatch(lower);
          }
          return normalized.contains(term);
        })) {
          (groups[group.key] ??= {}).add(feature.key);
        }
      }
    }
    return _Features(groups);
  }

  final Map<String, Set<String>> groups;

  bool supports(_Features explicit) {
    for (final group in explicit.groups.entries) {
      final known = groups[group.key] ?? const <String>{};
      // `other` also describes supporting apparatus such as a back-extension
      // bench or pull-up bar. Absent a positive external-load descriptor, it
      // cannot contradict an explicit bodyweight prescription.
      if (group.key == 'equipment' &&
          known.isEmpty &&
          group.value.length == 1 &&
          group.value.contains('bodyweight')) {
        continue;
      }
      if (!known.containsAll(group.value)) {
        return false;
      }
    }
    return true;
  }

  static const _terms = <String, Map<String, List<String>>>{
    'equipment': {
      'dumbbell': ['dumbbell', '덤벨', '아령'],
      'barbell': ['barbell', '바벨'],
      'kettlebell': ['kettlebell', '케틀벨'],
      'cable': ['cable', '케이블'],
      'machine': ['machine', '머신'],
      'smith': ['smith', '스미스'],
      'band': ['bands', 'band', '밴드'],
      'bodyweight': ['bodyweight', 'body only', '맨몸'],
    },
    'angle': {
      'incline': ['incline', '인클라인', '인클'],
      'decline': ['decline', '디클라인', '디클'],
      'flat': ['flat', '플랫'],
    },
    'posture': {
      'seated': ['seated', '시티드', '앉아서'],
      'standing': ['standing', '스탠딩', '서서'],
      'lying': ['lying', '라잉', '누워서'],
    },
    'grip': {
      'wide': ['widegrip', '와이드', '넓은그립'],
      'close': ['closegrip', '클로즈그립', '좁은그립'],
    },
  };
}
