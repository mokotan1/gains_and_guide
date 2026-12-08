import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/data/common_exercise_catalog.dart';
import 'package:gains_and_guide/core/data/exercise_name_ko.dart';
import 'package:gains_and_guide/features/calendar_import/domain/calendar_catalog_matcher.dart';

void main() {
  final seed =
      (jsonDecode(File('assets/data/exercises.json').readAsStringSync())
          as Map<String, dynamic>)['exercises'] as List<dynamic>;
  final rows = <String, Map<String, dynamic>>{
    for (final raw in seed)
      (raw as Map<String, dynamic>)['name'] as String: raw,
  };

  CalendarCatalogExercise installed(String name, int id,
      {List<String> aliases = const []}) {
    final row = rows[name];
    final addition = CommonExerciseCatalog.additions
        .where((entry) => entry.name == name)
        .firstOrNull;
    if (row == null && addition == null) {
      throw StateError('Fixture must be a shipped catalog exercise: $name');
    }
    return CalendarCatalogExercise(
      catalogId: id,
      isCardio: (row?['category'] ?? addition?.category) == 'cardio',
      name: name,
      displayName: ExerciseNameKo.get(name),
      equipment: row == null
          ? addition!.equipment
          : (row['equipment'] as List<dynamic>).join(', '),
      category: (row?['category'] ?? addition!.category) as String,
      aliases: aliases,
    );
  }

  final catalog = <CalendarCatalogExercise>[
    installed('Barbell Squat', 731),
    installed('Barbell Bench Press - Medium Grip', 412),
    installed('Dumbbell Bench Press', 990, aliases: ['벤치프레스', '벤치']),
    installed('Incline Dumbbell Press', 883),
    installed('Barbell Incline Bench Press - Medium Grip', 211),
    installed('Decline Dumbbell Bench Press', 312),
    installed('Standing Military Press', 122),
    installed('Split Squat with Dumbbells', 945),
    installed('Lying Leg Curls', 298),
    installed('Seated Leg Curl', 299),
    installed('Hammer Curls', 645),
    installed('Face Pull', 646),
    installed('Wide-Grip Lat Pulldown', 647),
    installed('Pullups', 648),
    installed('Bent Over Barbell Row', 649),
    installed('Walking', 17),
    installed('Walking, Treadmill', 18),
    installed('3/4 Sit-Up', 105),
  ];
  final matcher = CalendarCatalogMatcher(catalog);

  test('actual seed names expose Korean common aliases and installed IDs', () {
    final found = matcher.findMatches(
      '스쿼트 3x10 60kg\nOHP 3x8\n불스스 2x12\n해머컬 3x12\n페이스풀 3x15\n걷기 20분',
    );
    expect(found.map((match) => match.automatic?.entry.key), [
      'strength:731',
      'strength:122',
      'strength:945',
      'strength:645',
      'strength:646',
      'cardio:17',
    ]);
    expect(found.every((match) => match.candidates.every((c) => c.isExact)),
        isTrue);
  });

  test('UTF-16 offsets point into original emoji, spaces and compact units',
      () {
    const text = '🏋️  인클라인   덤벨 프레스22.5kg 3 × 10, 🚶 걷기20분';
    final found = matcher.findMatches(text);
    expect(found.map((match) => match.matchedText), ['인클라인   덤벨 프레스', '걷기']);
    for (final match in found) {
      expect(text.substring(match.start, match.end), match.matchedText);
      expect(match.start, text.indexOf(match.matchedText));
    }
    expect(found.first.automatic?.entry.catalogId, 883);
    expect(found.last.automatic?.entry.catalogId, 17);
  });

  test('longest compound suppresses nested bench and press aliases', () {
    final compoundMatcher = CalendarCatalogMatcher([
      ...catalog,
      const CalendarCatalogExercise(
        catalogId: 10001,
        isCardio: false,
        name: 'Generic press fixture',
        displayName: '프레스',
      ),
    ]);
    final found = compoundMatcher.findMatches('인클라인 덤벨 프레스 3x10');
    expect(found, hasLength(1));
    expect(found.single.matchedText, '인클라인 덤벨 프레스');
    expect(found.single.automatic?.entry.catalogId, 883);
  });

  test('English aliases ignore case and do not match inside other words', () {
    final found = matcher.findMatches('back squat3x5 + PULL-UP 3x8 + OHP3x8');
    expect(found.map((match) => match.automatic?.entry.catalogId),
        [731, 648, 122]);
    expect(matcher.findMatches('snowalking OHPress squatters'), isEmpty);
  });

  test('multiple disjoint names survive with alternatives left to the parser',
      () {
    final found = matcher.findMatches('랫풀다운 또는 풀업, 해머컬 3x12');
    expect(found.map((match) => match.automatic?.entry.catalogId),
        [647, 648, 645]);
  });

  test('generic leg curl preserves both variants and requires confirmation',
      () {
    final found = matcher.findMatches('레그컬 3x12').single;
    expect(
        found.candidates.map((candidate) => candidate.entry.catalogId).toSet(),
        {298, 299});
    expect(found.automatic, isNull);
    expect(matcher.findMatches('시티드 레그컬3x12').single.automatic?.entry.catalogId,
        299);
  });

  test('explicit equipment filters generic aliases before user preference', () {
    final preferred = CalendarCatalogMatcher(catalog,
        preferredAliases: {'벤치프레스': 'strength:412'});
    expect(preferred.findMatches('벤치프레스3x10').single.automatic?.entry.catalogId,
        412);
    final dumbbell = preferred.findMatches('덤벨 벤치프레스 3x10').single;
    expect(dumbbell.automatic?.entry.catalogId, 990);
    expect(
        dumbbell.candidates
            .every((candidate) => candidate.entry.catalogId != 412),
        isTrue);
  });

  test(
      'equipment conflict remains unresolved if the requested variant is absent',
      () {
    final onlyBarbell = CalendarCatalogMatcher(
      [catalog.firstWhere((entry) => entry.catalogId == 412)],
      preferredAliases: {'벤치': 'strength:412'},
    );
    final found = onlyBarbell.findMatches('덤벨 벤치 3x10').single;
    expect(found.candidates, isEmpty);
    expect(found.automatic, isNull);
    expect(onlyBarbell.suggest('덤벨 벤치'), isEmpty);
  });

  test('explicit incline cannot fall back to flat or decline preference', () {
    final preferred = CalendarCatalogMatcher(catalog,
        preferredAliases: {'벤치': 'strength:312'});
    final found = preferred.findMatches('인클라인 덤벨 벤치 3x10').single;
    expect(found.automatic, isNull);
    expect(found.candidates, isEmpty);
    final suggestions = preferred.suggest('인클라인 덤벨 프래스');
    expect(suggestions, isNotEmpty);
    expect(suggestions.first.entry.catalogId, 883);
    expect(suggestions.every((candidate) => candidate.entry.catalogId != 312),
        isTrue);
  });

  test('support apparatus marked other permits an explicit bodyweight exercise',
      () {
    final backExtension = installed('Hyperextensions (Back Extensions)', 701);
    expect(backExtension.equipment, 'other');
    final supported = CalendarCatalogMatcher([backExtension, ...catalog]);
    final found = supported.findMatches('백 익스텐션 맨몸~10kg 3×12').single;
    expect(found.automatic?.entry.catalogId, 701);
    expect(
        supported.findMatches('덤벨 벤치 3×10').single.automatic?.entry.catalogId,
        990);
    expect(supported.suggest('백 익스텐션', context: '덤벨'), isEmpty,
        reason: 'Unknown apparatus must not prove a specific external load.');
  });

  test('flat alias derives its omitted seed descriptor without inventing a row',
      () {
    final found = matcher.findMatches('플랫 벤치 프레스3x8').single;
    expect(found.automatic?.entry.catalogId, 412);
  });

  test('nearby prescriptions separate equipment context on the same line', () {
    final found = matcher.findMatches('덤벨 벤치 3x10 바벨 로우3x8');
    expect(found.map((match) => match.automatic?.entry.catalogId), [990, 649]);
  });

  test('typo suggestions use bigrams and edit distance and never auto-select',
      () {
    final suggestions = matcher.suggest('랫플다운');
    expect(suggestions, isNotEmpty);
    expect(suggestions.first.entry.catalogId, 647);
    expect(suggestions.every((candidate) => !candidate.isExact), isTrue);
    expect(suggestions.first.reason, contains('편집 거리 1'));
    final review = CatalogTextMatch(
      start: 0,
      end: 4,
      matchedText: '랫플다운',
      candidates: suggestions,
    );
    expect(review.automatic, isNull);
    expect(matcher.findMatches('랫플다운3x12'), isEmpty);
  });

  test('custom aliases are scoped only to supplied user map and validate IDs',
      () {
    final preferred = CalendarCatalogMatcher(catalog, preferredAliases: {
      '내 어깨': 'strength:122',
      '없는 연결': 'strength:999999',
      '내 산책': 'cardio:17',
    });
    expect(
        preferred.findMatches('내어깨3x8').single.automatic?.entry.catalogId, 122);
    expect(preferred.findMatches('내산책20분').single.automatic?.entry.key,
        'cardio:17');
    expect(preferred.findMatches('없는연결3x8'), isEmpty);
    expect(matcher.findMatches('내어깨3x8'), isEmpty);
    expect(preferred.findMatches('덤벨 내어깨3x8').single.automatic, isNull);
  });

  test(
      'names containing digits retain digits and do not consume multiplication',
      () {
    final found = matcher.findMatches('🏋 3/4 Sit-Up 3×10').single;
    expect(found.matchedText, '3/4 Sit-Up');
    expect(found.automatic?.entry.catalogId, 105);
    expect(matcher.findMatches('3×4 Sit-Up 3x10'), isEmpty);
  });

  test('punctuated canonical English cardio name remains an exact match', () {
    final found = matcher.findMatches('Walking, Treadmill 20min').single;
    expect(found.matchedText, 'Walking, Treadmill');
    expect(found.automatic?.entry.key, 'cardio:18');
  });

  test('every shipped canonical name and translated name round-trips its row',
      () {
    final all = <CalendarCatalogExercise>[
      for (final indexed in rows.keys.indexed)
        installed(indexed.$2, 50000 + indexed.$1 * 7),
      for (final indexed in CommonExerciseCatalog.additions.indexed)
        installed(indexed.$2.name, 90000 + indexed.$1 * 11),
    ];
    final allMatcher = CalendarCatalogMatcher(all);
    for (final entry in all) {
      for (final name in {entry.name, entry.displayName}) {
        final found = allMatcher.findMatches(name);
        expect(
          found.any((match) =>
              match.matchedText == name &&
              match.candidates
                  .any((candidate) => candidate.entry.key == entry.key)),
          isTrue,
          reason: '${entry.key} must remain matchable as $name; got '
              '${found.map((match) => '${match.matchedText}: ${match.candidates.map((c) => c.entry.key).join(',')}').join('; ')}',
        );
      }
    }
  });

  test(
      'suggestions are deduplicated and bounded even for a large candidate set',
      () {
    final many = CalendarCatalogMatcher([
      for (var id = 1; id <= 30; id++)
        CalendarCatalogExercise(
          catalogId: id,
          isCardio: false,
          name: 'Review Curl $id',
          displayName: '리뷰 컬 $id',
          aliases: ['커스텀컬'],
        ),
    ]);
    final suggestions = many.suggest('커스텀콜');
    expect(suggestions, hasLength(8));
    expect(suggestions.map((candidate) => candidate.entry.key).toSet(),
        hasLength(8));
    expect(many.suggest('커스텀컬'), hasLength(8));
  });

  test('empty catalogs, punctuation and oversized fuzzy queries are safe', () {
    final empty = CalendarCatalogMatcher(const []);
    expect(empty.findMatches('스쿼트3x10'), isEmpty);
    expect(empty.suggest('랫플다운'), isEmpty);
    expect(matcher.findMatches(''), isEmpty);
    expect(matcher.suggest('🏋️ × +'), isEmpty);
    expect(matcher.suggest(List.filled(300, '가').join()), isEmpty);
    expect(
        CalendarCatalogMatcher.normalize('ＯＨＰ 3 × 8 / 인클라인-덤벨'), 'ohp38인클라인덤벨');
  });
}
