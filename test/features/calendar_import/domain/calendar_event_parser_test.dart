import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/calendar_import/domain/calendar_catalog_matcher.dart';
import 'package:gains_and_guide/features/calendar_import/domain/calendar_event_parser.dart';

const _catalog = [
  CalendarCatalogExercise(
      catalogId: 1,
      isCardio: false,
      name: '스쿼트',
      displayName: '스쿼트',
      aliases: ['squat']),
  CalendarCatalogExercise(
      catalogId: 2,
      isCardio: false,
      name: '불가리안 스플릿 스쿼트',
      displayName: '불가리안 스플릿 스쿼트'),
  CalendarCatalogExercise(
      catalogId: 3,
      isCardio: false,
      name: '라잉 레그 컬',
      displayName: '라잉 레그 컬',
      aliases: ['레그 컬']),
  CalendarCatalogExercise(
      catalogId: 4,
      isCardio: false,
      name: '시티드 레그 컬',
      displayName: '시티드 레그 컬',
      aliases: ['레그 컬']),
  CalendarCatalogExercise(
      catalogId: 5,
      isCardio: false,
      name: '행잉 레그 레이즈',
      displayName: '행잉 레그 레이즈'),
  CalendarCatalogExercise(
      catalogId: 6,
      isCardio: false,
      name: '오버헤드 프레스',
      displayName: '오버헤드 프레스',
      aliases: ['OHP']),
  CalendarCatalogExercise(
      catalogId: 7,
      isCardio: false,
      name: '인클라인 덤벨 프레스',
      displayName: '인클라인 덤벨 프레스'),
  CalendarCatalogExercise(
      catalogId: 8, isCardio: false, name: '페이스 풀', displayName: '페이스 풀'),
  CalendarCatalogExercise(
      catalogId: 9, isCardio: false, name: '해머 컬', displayName: '해머 컬'),
  CalendarCatalogExercise(
      catalogId: 10, isCardio: false, name: '랫풀다운', displayName: '랫풀다운'),
  CalendarCatalogExercise(
      catalogId: 11, isCardio: false, name: '풀업', displayName: '풀업'),
  CalendarCatalogExercise(
      catalogId: 12, isCardio: false, name: '플랭크', displayName: '플랭크'),
  CalendarCatalogExercise(
      catalogId: 13, isCardio: true, name: '걷기', displayName: '걷기'),
  CalendarCatalogExercise(
      catalogId: 14,
      isCardio: false,
      name: 'Band Good Morning (Pull Through)',
      displayName: 'Band Good Morning (Pull Through)'),
];

const _planTitle = '🏋️ W5 스쿼트 77.5×5 / 90×5 / 102.5×5+';
const _planBody = '''C2 1주차 · 스쿼트 TM 120kg

[보조 운동]
- 불가리안 스플릿 스쿼트 한 손 12~16kg 3×8~10
- 레그 컬 3×10~12
- 행잉 레그 레이즈 3×10~15
- 걷기 10분

마지막 세트 + = 최대 반복 / 목표+5회 이상이면 다음 사이클 한 칸 더 / 못 채우면 같은 무게 반복
보조: 휴식 1분30초, 2~3회 여유, 전 세트 12회 여유면 무게 업''';

const _actualTitle = '✅ ⚠️ 디로드 W4 OHP 22.5×5 / 30×5 / 35×5';
const _actualBody = '''완 / 16세트 전부 성공 / 피로도 10/100
OHP 22.5×5 / 30×5 / 40×5 (3세트는 계획 35보다 무겁게)
인클라인 덤벨 프레스 22.5kg 3×10
페이스 풀 32.5kg 3×10
해머 컬 12.5kg 3×12
행잉 레그 레이즈 4×12 (맨몸)
유산소 15분

---
C1 4주차 · OHP TM 57.5kg
[보조 운동]
- 인클라인 덤벨 프레스 한 손 22~26kg 3×8~12
- 페이스 풀 3×15
- 해머 컬 한 손 12~16kg 3×10~12
- 행잉 레그 레이즈 3×12

참고: 11/27에 인클라인 22kg 3×12, 해머 컬 16kg 3×12로 범위 상단에 도달했으니 인클라인24kg로 올려 보자.''';

void main() {
  late CalendarEventParser parser;
  setUp(() => parser = CalendarEventParser(CalendarCatalogMatcher(_catalog)));
  ParsedCalendarEvent parse(String text,
          {String title = '', String sourceId = 'event-1'}) =>
      parser.parse(title: title, description: text, sourceId: sourceId);

  test('주차는 준비 운동 뒤 메인 세트에 붙고 디로드 보조 운동에는 붙지 않는다', () {
    final plan =
        parse('C2 2주차 · 스쿼트 TM 120kg\n해머 컬 3×10\n스쿼트 80×3 / 90×3 / 100×3+');
    expect(plan.planDrafts.first.exercise!.calendarDetails!.cycleWeek, isNull);
    expect(plan.planDrafts.last.exercise!.calendarDetails!.cycleWeek, 6);
    final recovery = parse('C2 4주차 · 스쿼트 TM 120kg\n해머 컬 3×5',
        title: '디로드 W8 스쿼트 40×5 / 50×5 / 60×5');
    expect(recovery.planDrafts.first.exercise!.calendarDetails!.cycleWeek, 8);
    expect(
        recovery.planDrafts.last.exercise!.calendarDetails!.cycleWeek, isNull);
  });

  test('unmatched names preserve numbers before the prescription', () {
    final result = parse('Zone 2 30분\nZone 3 30분\nLevel 4 Row 12.5kg 3×8');
    expect(result.planDrafts.map((draft) => draft.rawName),
        ['Zone 2', 'Zone 3', 'Level 4 Row']);
    for (final draft in result.planDrafts.take(2)) {
      final exercise = draft.resolve(useOriginalName: true)!;
      expect(exercise.name, draft.rawName);
      expect(exercise.calendarDetails!.targetUnit, 'minutes');
      expect(exercise.setReps, [30]);
    }
    final row = result.planDrafts.last.resolve(useOriginalName: true)!;
    expect(row.setWeights, [12.5, 12.5, 12.5]);
    expect(row.setReps, [8, 8, 8]);
  });

  test('human plan retains each set, AMRAP, ranges and catalog ambiguity', () {
    final result = parse(_planBody, title: _planTitle);
    expect(result.fatalError, isNull);
    expect(result.planDrafts, hasLength(5));
    expect(result.performedDrafts, isEmpty);
    final main = result.planDrafts[0].exercise!;
    expect(main.setWeights, [77.5, 90, 102.5]);
    expect(main.setReps, [5, 5, 5]);
    expect(main.calendarDetails!.amrap, [false, false, true]);
    expect(main.setStatus, everyElement(isFalse));
    final bulgarian = result.planDrafts[1];
    expect(bulgarian.exercise!.setReps, [8, 8, 8]);
    expect(bulgarian.exercise!.calendarDetails!.repMax, [10, 10, 10]);
    expect(bulgarian.exercise!.calendarDetails!.perHand, isTrue);
    expect(bulgarian.exercise!.setWeights, [0, 0, 0]);
    expect(bulgarian.exercise!.calendarDetails!.minWeights, [12, 12, 12]);
    expect(bulgarian.exercise!.calendarDetails!.maxWeights, [16, 16, 16]);
    expect(bulgarian.needsReview, isFalse);
    expect(result.planDrafts[2].requiresCatalogChoice, isTrue);
    expect(result.planDrafts[2].exercise!.setReps, [10, 10, 10]);
    expect(
        result.planDrafts[3].exercise!.calendarDetails!.repMax, [15, 15, 15]);
    expect(result.planDrafts[4].exercise!.isCardio, isTrue);
    expect(result.planDrafts[4].exercise!.reps, 10);
    expect(result.notes.join('\n'), contains('TM 120kg'));
  });

  test(
      'performed block and original plan are separate; references never add rows',
      () {
    final result = parse(_actualBody, title: _actualTitle);
    expect(result.planDrafts, hasLength(5));
    expect(result.performedDrafts, hasLength(6));
    expect(result.reportedComplete, isTrue);
    expect(result.reportedFatigue, 10);
    final planned = result.planDrafts.first.exercise!;
    final actual = result.performedDrafts.first.exercise!;
    expect(planned.setWeights, [22.5, 30, 35]);
    expect(actual.setWeights, [22.5, 30, 40]);
    expect(planned.calendarDetails!.isScheduledDeload, isTrue);
    expect(planned.setStatus, everyElement(isFalse));
    expect(actual.setStatus, everyElement(isTrue));
    expect(actual.setActualReps, [5, 5, 5]);
    expect(actual.setRpe, everyElement(isNull));
    expect(actual.calendarDetails!.reportedFatigue, 10);
    expect(result.performedDrafts[4].exercise!.sets, 4);
    expect(result.planDrafts.last.exercise!.sets, 3);
    expect(result.performedDrafts.last.requiresCatalogChoice, isTrue);
    expect(result.performedDrafts.last.exercise!.isCardio, isTrue);
  });

  test('completion marker at end starts only following performed rows', () {
    final result = parse(
        'C1 1주차 · 스쿼트 TM 120kg\n스쿼트 60kg 3×5\n행잉 레그 레이즈 3×12\n완\n스쿼트 65kg 3×5\n행잉 레그 레이즈 4×12');
    expect(result.planDrafts, hasLength(2));
    expect(result.performedDrafts, hasLength(2));
    expect(result.planDrafts.first.exercise!.weight, 60);
    expect(result.performedDrafts.first.exercise!.weight, 65);
  });

  test('alternative is one unresolved choice and resolve keeps all set targets',
      () {
    final draft = parse('랫풀다운 또는 풀업 3×8~12').planDrafts.single;
    expect(draft.alternative, isTrue);
    expect(draft.requiresCatalogChoice, isTrue);
    expect(
        draft.candidates.map((c) => c.entry.catalogId), containsAll([10, 11]));
    expect(draft.resolve(), isNull);
    final resolved = draft.resolve(catalog: _catalog[10])!;
    expect(resolved.calendarDetails!.catalogId, 11);
    expect(resolved.setReps, [8, 8, 8]);
    expect(resolved.calendarDetails!.repMax, [12, 12, 12]);
  });

  test('catalog confirmation preserves variable sets and raw source metadata',
      () {
    final draft = parse('레그 컬 20×12 / 25×10 / 30×8').planDrafts.single;
    final resolved = draft.resolve(catalog: _catalog[2])!;
    expect(resolved.setWeights, [20, 25, 30]);
    expect(resolved.setReps, [12, 10, 8]);
    expect(resolved.calendarDetails!.rawText, draft.rawText);
    expect(resolved.calendarDetails!.sourceKey, 'event-1');
    expect(resolved.calendarDetails!.catalogId, 3);
  });

  test('one bad row leaves readable exercises and unresolved source intact',
      () {
    final result = parse('스쿼트 3×5 60kg\n해머 컬 25×999 12kg\n행잉 레그 레이즈 3×12');
    expect(result.planDrafts, hasLength(3));
    expect(result.planDrafts.first.needsReview, isFalse);
    expect(result.planDrafts[1].needsReview, isTrue);
    expect(result.planDrafts[1].rawText, contains('999'));
    expect(result.planDrafts.last.exercise!.sets, 3);
  });

  test('missing targets are never invented and can be supplied per card', () {
    final draft = parse('해머 컬 12.5kg').planDrafts.single;
    expect(draft.exercise, isNull);
    expect(draft.needsReview, isTrue);
    expect(draft.resolve(), isNull);
    final fixed = draft.resolve(sets: 2, reps: 11)!;
    expect(fixed.sets, 2);
    expect(fixed.setReps, [11, 11]);
    expect(fixed.setWeights, [12.5, 12.5]);
  });

  test(
      'explicit units support reordering, grams, and seconds as strength holds',
      () {
    final result = parse('해머 컬 1500g 3세트 10~12회\n플랭크 3×30~60초\n걷기 25분 2.5km');
    expect(result.planDrafts, hasLength(3));
    expect(result.planDrafts[0].exercise!.weight, 1.5);
    expect(result.planDrafts[1].exercise!.isCardio, isFalse);
    expect(
        result.planDrafts[1].exercise!.calendarDetails!.targetUnit, 'seconds');
    expect(
        result.planDrafts[1].exercise!.calendarDetails!.repMax, [60, 60, 60]);
    expect(result.planDrafts[2].exercise!.calendarDetails!.distanceKm, 2.5);
  });

  test('notes, dates, TM, rest and fatigue do not create sets', () {
    final result = parse(
        'C2 1주차 · 스쿼트 TM 120kg\n참고: 스쿼트 60kg 3×5\n휴식 1분30초\n피로도 10/100\n보조: 2~3회 여유, 전 세트 12회 여유면 무게 업\n스쿼트 3×5');
    expect(result.planDrafts, hasLength(1));
    expect(result.planDrafts.single.exercise!.weight, 0);
    expect(result.reportedFatigue, 10);
  });

  test('HTML is local text, scripts are removed, and stable ids include source',
      () {
    const html =
        '<p>스쿼트&nbsp;3&times;5 60kg</p><script>해머 컬 3x10</script><li>걷기 10&#48516;</li>';
    final first = parse(html);
    final again = parse(html);
    final other = parse(html, sourceId: 'other');
    expect(first.planDrafts, hasLength(2));
    expect(first.planDrafts.first.id, again.planDrafts.first.id);
    expect(first.planDrafts.first.id, isNot(other.planDrafts.first.id));
  });

  test('bounds reject a huge document and retain a row with too many sets', () {
    expect(parse('a' * 20001).fatalError, isNotNull);
    expect(parse(List.filled(201, '메모').join('\n')).fatalError, isNotNull);
    final rows = parse('스쿼트 21×5\n해머 컬 2×12');
    expect(rows.planDrafts.first.needsReview, isTrue);
    expect(rows.planDrafts.last.exercise!.sets, 2);
    expect(rows.planDrafts.first.resolve(sets: 3)!.sets, 3);
  });

  test('explicit per-set units and annotations preserve meaningful targets',
      () {
    final result = parse(
        '스쿼트 60kg 10회 / 65kg 8회 / 70kg 6회\n해머 컬 1500g×10 / 2000g×8\n플랭크 3×30초 (AMRAP)\n행잉 레그 레이즈 3×12 (맨몸)');
    expect(result.planDrafts[0].exercise!.setWeights, [60, 65, 70]);
    expect(result.planDrafts[1].exercise!.setWeights, [1.5, 2]);
    expect(result.planDrafts[1].exercise!.setReps, [10, 8]);
    expect(result.planDrafts[2].exercise!.calendarDetails!.amrap,
        everyElement(isTrue));
    expect(result.planDrafts[3].exercise!.isBodyweight, isTrue);
  });

  test(
      'note sections and inline TM annotations do not swallow real prescriptions',
      () {
    final result =
        parse('스쿼트 3×5 (TM 120kg)\n[참고]\n해머 컬 12kg 3×10\n[계획]\n행잉 레그 레이즈 3×12');
    expect(result.planDrafts, hasLength(2));
    expect(result.planDrafts.first.exercise!.weight, 0);
    expect(result.notes.join('\n'), contains('해머 컬 12kg'));
  });

  test('event exercise and total-set budgets retain bounded review cards', () {
    final result = parse(List.filled(11, '스쿼트 20×5').join('\n'));
    expect(result.planDrafts, hasLength(11));
    expect(result.planDrafts.take(10).every((d) => d.exercise != null), isTrue);
    expect(result.planDrafts.last.needsReview, isTrue);
    expect(result.planDrafts.last.parsedSets, 20);
    expect(result.planDrafts.last.resolve(sets: 1)!.sets, 1);
    final many = parse(List.filled(41, '해머 컬 1×10').join('\n'));
    expect(many.planDrafts, hasLength(40));
    expect(many.warnings.join(' '), contains('40'));
  });

  test('catalog parentheses and cycle-prefixed prescriptions remain readable',
      () {
    final result = parse(
        'Band Good Morning (Pull Through) 3×10\nC2 1주차 · 스쿼트 60kg 3×5\n해머 컬 TM 25kg · 3×12');
    expect(result.planDrafts, hasLength(3));
    expect(result.planDrafts[0].exercise!.calendarDetails!.catalogId, 14);
    expect(result.planDrafts[0].needsReview, isFalse);
    expect(result.planDrafts[1].exercise!.weight, 60);
    expect(result.planDrafts[2].exercise!.weight, 0);
  });

  test('bodyweight to added-weight range is preserved as zero to upper bound',
      () {
    final draft = parse('스쿼트 맨몸~10kg 3×12').planDrafts.single;
    final exercise = draft.exercise!;
    expect(exercise.isBodyweight, isTrue);
    expect(exercise.setWeights, [0, 0, 0]);
    expect(exercise.calendarDetails!.minWeights, [0, 0, 0]);
    expect(exercise.calendarDetails!.maxWeights, [10, 10, 10]);
  });
}
