import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/calendar_import/domain/calendar_routine_parser.dart';

void main() {
  const parser = CalendarRoutineParser();

  ParsedCalendarRoutine parse(String value,
          {String source = 'calendar-event'}) =>
      parser.parse(value, sourceId: source);

  test('Korean units, reordered prescriptions, bodyweight, and minutes coexist',
      () {
    final result = parse('''
운동 계획
스쿼트 3세트 10회 60kg
벤치프레스 40kg 3x10
랫풀다운 3 × 12 @35kg
푸쉬업 3세트 12회 맨몸
걷기 20분
''');
    expect(result.canImport, isTrue);
    expect(result.issues, isEmpty);
    expect(result.warnings, hasLength(1));
    expect(result.exercises.map((e) => e.name),
        ['스쿼트', '벤치프레스', '랫풀다운', '푸쉬업', '걷기']);
    expect(result.exercises.map((e) => e.sets), [3, 3, 3, 3, 1]);
    expect(result.exercises.map((e) => e.reps), [10, 10, 12, 12, 20]);
    expect(result.exercises.map((e) => e.weight), [60, 40, 35, 0, 0]);
    expect(result.exercises.map((e) => e.isBodyweight),
        [false, false, false, true, false]);
    expect(result.exercises.map((e) => e.isCardio),
        [false, false, false, false, true]);
    for (final exercise in result.exercises) {
      expect(exercise.setStatus, everyElement(isFalse));
      expect(exercise.setFailed, everyElement(isFalse));
      expect(exercise.setRpe, everyElement(isNull));
      expect(exercise.setActualReps, everyElement(isNull));
      expect(exercise.setWeights, List.filled(exercise.sets, exercise.weight));
      expect(exercise.setReps, List.filled(exercise.sets, exercise.reps));
    }
  });

  test('omitted weight stays zero for the user to set and is not bodyweight',
      () {
    final result = parse('스쿼트 3세트 10회\n벤치프레스 3x8');
    expect(result.canImport, isTrue);
    expect(result.issues, isEmpty);
    expect(result.exercises.map((e) => e.weight), [0, 0]);
    expect(result.exercises.map((e) => e.isBodyweight), [false, false]);
    expect(result.warnings, hasLength(2));
    expect(result.warnings, everyElement(contains('0kg')));
    expect(result.exercises.first.setWeights, [0, 0, 0]);
  });

  test('explicit zero weight differs from explicit bodyweight', () {
    final result = parse('스쿼트 3x10 0kg\n푸쉬업 3x12 bodyweight');
    expect(result.canImport, isTrue);
    expect(result.warnings, isEmpty);
    expect(result.exercises.first.isBodyweight, isFalse);
    expect(result.exercises.last.isBodyweight, isTrue);
  });

  test('decimal kg, compact units, numbered and Unicode bullets normalize', () {
    final result =
        parse('1. 벤치프레스22.5kg 3X10회\r\n•랫풀다운 2세트12회35.25㎏\r- 푸쉬업 2x8 맨몸');
    expect(result.canImport, isTrue);
    expect(result.exercises.map((e) => e.name), ['벤치프레스', '랫풀다운', '푸쉬업']);
    expect(result.exercises.map((e) => e.weight), [22.5, 35.25, 0]);
  });

  test(
      'Google p/br/li and named/numeric entities become text without navigation',
      () {
    final result = parse('''
<p>상체 루틴</p><ul><li>벤치프레스&nbsp;3&times;10 @22.5kg</li>
<li>푸쉬업 2세트 12회 맨몸</li></ul><br />걷기 20&#48516;
<p>메모: <a href="https://example.test/private">운동 안내</a></p>
<script>스쿼트 3x10 999kg</script><style>fake 3x10 1kg</style>
''');
    expect(result.canImport, isTrue);
    expect(result.exercises.map((e) => e.name), ['벤치프레스', '푸쉬업', '걷기']);
    expect(result.exercises.first.weight, 22.5);
    expect(result.warnings, hasLength(2));
  });

  test('escaped HTML and numeric multiplication entities are harmless text',
      () {
    final result = parse('&lt;p&gt;스쿼트 3&#xD7;10 60kg&lt;/p&gt;');
    expect(result.canImport, isTrue);
    expect(result.exercises.single.setReps, [10, 10, 10]);
  });

  test('pure headings and notes warn; RPE/rest never become exercise values',
      () {
    final result = parse('''
# Day 1 - 상체
RPE 8
휴식 90초
메모: 늦지 않기
https://example.test/3x10
스쿼트 3x10 60kg (RPE 8, 휴식 90초)
''');
    expect(result.canImport, isTrue);
    expect(result.exercises, hasLength(1));
    expect(result.exercises.single.name, '스쿼트');
    expect(result.exercises.single.setRpe, [null, null, null]);
    expect(result.warnings, hasLength(6));
  });

  test('heterogeneous per-set prescriptions preserve exact planned arrays', () {
    final result = parse('스쿼트 1세트 60kg 10회 / 2세트 65kg 8회 / 3세트 70kg 6회');
    expect(result.canImport, isTrue);
    final exercise = result.exercises.single;
    expect(exercise.name, '스쿼트');
    expect(exercise.sets, 3);
    expect(exercise.setWeights, [60, 65, 70]);
    expect(exercise.setReps, [10, 8, 6]);
    expect(exercise.setStatus, [false, false, false]);
    expect(exercise.setRpe, [null, null, null]);
    expect(exercise.setActualReps, [null, null, null]);
  });

  test('per-set missing weight is a warned zero without copying nearby weight',
      () {
    final result = parse('스쿼트 60kg 10회 / 8회 / 70kg 6회');
    expect(result.canImport, isTrue);
    expect(result.exercises.single.setWeights, [60, 0, 70]);
    expect(result.exercises.single.setReps, [10, 8, 6]);
    expect(result.exercises.single.isBodyweight, isFalse);
    expect(result.warnings.single, contains('0kg'));
  });

  test('duplicate exercise names have distinct deterministic source/line IDs',
      () {
    const description = '스쿼트 3x10 60kg\n스쿼트 3x10 60kg';
    final first = parse(description);
    final again = parse(description);
    final otherEvent = parse(description, source: 'other-event');
    final ids = first.exercises.map((e) => e.id).toList();
    expect(ids.every((id) => id.startsWith('calendar_import_')), isTrue);
    expect(ids.toSet(), hasLength(2));
    expect(again.exercises.map((e) => e.id), ids);
    expect(otherEvent.exercises.first.id, isNot(ids.first));
    expect(ids.first, endsWith('_1'));
    expect(ids.last, endsWith('_2'));
  });

  test('missing sets/reps and ambiguous bare numbers are actionable issues',
      () {
    for (final row in [
      '스쿼트',
      '스쿼트 3세트 60kg',
      '스쿼트 10회 60kg',
      '스쿼트 3 10 60',
      '스쿼트 3x10 60',
      '스쿼트 3x10 kg',
      '스쿼트 3세트 3x10 60kg',
      '스쿼트 3x10 60kg 65kg',
    ]) {
      final result = parse(row);
      expect(result.canImport, isFalse, reason: row);
      expect(result.issues, isNotEmpty, reason: row);
      expect(result.exercises, isEmpty, reason: row);
    }
  });

  test('a malformed row blocks importing otherwise valid rows', () {
    final result = parse('벤치프레스 3x10 40kg\n스쿼트 3세트 8-12회 60kg');
    expect(result.exercises, hasLength(1));
    expect(result.issues.single, contains('2줄'));
    expect(result.issues.single, contains('범위'));
    expect(result.canImport, isFalse);
  });

  test('workout rows beginning with a day heading are not silently skipped',
      () {
    final result = parse('스쿼트 3x10 60kg\nDay 2 벤치프레스 3x10 40kg');
    expect(result.exercises, hasLength(1));
    expect(result.issues, isNotEmpty);
    expect(result.canImport, isFalse);
    final headings = parse('# 스쿼트 루틴\n스쿼트 3x10 60kg');
    expect(headings.canImport, isTrue);
    expect(headings.warnings, hasLength(1));
  });

  test('ranges, pounds and seconds produce unit-specific issues', () {
    for (final entry in {
      '스쿼트 3x8~12 60kg': '범위',
      '스쿼트 3x10 50-60kg': '범위',
      '벤치프레스 3x10 135lbs': '파운드',
      '벤치프레스 3x10 135 lb': '파운드',
      '플랭크 3세트 30초 맨몸': '초 단위',
      'plank 3x30seconds bodyweight': '초 단위',
    }.entries) {
      final result = parse(entry.key);
      expect(result.canImport, isFalse, reason: entry.key);
      expect(result.issues.single, contains(entry.value), reason: entry.key);
    }
  });

  test('negative, nonfinite, fractional counts and conflicting bodyweight fail',
      () {
    for (final row in [
      '스쿼트 -3x10 60kg',
      '스쿼트 3x-10 60kg',
      '스쿼트 3x10 -1kg',
      '스쿼트 3x10 NaNkg',
      '스쿼트 3x10 Infinitykg',
      '스쿼트 3x10 1e309kg',
      '스쿼트 0x10 60kg',
      '스쿼트 3x0 60kg',
      '스쿼트 2.5세트 10회 60kg',
      '스쿼트 3세트 10.5회 60kg',
      '걷기 20.5분',
      '걷기 -20분',
      '걷기 0분',
      '푸쉬업 3x10 맨몸 60kg',
    ]) {
      final result = parse(row);
      expect(result.canImport, isFalse, reason: row);
      expect(result.issues, isNotEmpty, reason: row);
      expect(result.exercises, isEmpty, reason: row);
    }
  });

  test('ambiguous per-set grouping and mixed cardio prescriptions fail', () {
    for (final row in [
      '스쿼트 3세트 60kg 10회 / 65kg 8회',
      '스쿼트 60kg 10회 / 벤치프레스 40kg 8회',
      '스쿼트 60kg 10회 / 65kg',
      '푸쉬업 맨몸 10회 / 0kg 8회',
      '걷기 20분 3세트',
      '걷기 20분 10kg',
      '걷기 20분 10분',
    ]) {
      final result = parse(row);
      expect(result.canImport, isFalse, reason: row);
      expect(result.issues, isNotEmpty, reason: row);
    }
  });

  test('limits bound input, exercise counts, set counts and numeric values',
      () {
    for (final row in [
      'a' * (CalendarRoutineParser.maxDescriptionLength + 1),
      List.filled(CalendarRoutineParser.maxLines + 1, '메모').join('\n'),
      '스쿼트 ${CalendarRoutineParser.maxSetsPerExercise + 1}x10 60kg',
      '스쿼트 3x${CalendarRoutineParser.maxReps + 1} 60kg',
      '스쿼트 3x10 ${CalendarRoutineParser.maxWeightKg + 1}kg',
      '걷기 ${CalendarRoutineParser.maxMinutes + 1}분',
      List.filled(CalendarRoutineParser.maxExercises + 1, '스쿼트 1x10 60kg')
          .join('\n'),
      List.filled(11, '스쿼트 20x10 60kg').join('\n'),
    ]) {
      final result = parse(row);
      expect(result.canImport, isFalse);
      expect(result.issues, isNotEmpty);
      expect(result.exercises.length,
          lessThanOrEqualTo(CalendarRoutineParser.maxExercises));
    }
  });

  test(
      'empty descriptions and notes alone cannot import; result lists are immutable',
      () {
    for (final row in ['', '   \n', '오늘의 운동\n메모: 물 가져오기']) {
      final result = parse(row);
      expect(result.canImport, isFalse);
      expect(result.issues, isNotEmpty);
    }
    final result = parse('스쿼트 3x10 60kg');
    expect(() => result.exercises.clear(), throwsUnsupportedError);
    expect(() => result.issues.clear(), throwsUnsupportedError);
    expect(() => result.warnings.clear(), throwsUnsupportedError);
  });
}
