import '../data/export_csv.dart';
import 'activity_export.dart';

String workoutExportDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

String workoutExportWeekday(String date) =>
    const ['월', '화', '수', '목', '금', '토', '일'][DateTime.parse(date).weekday - 1];

String workoutExportNumber(num value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toString();

String workoutExportDuration(num minutes) {
  final seconds = (minutes * 60).round();
  if (seconds == 0 && minutes > 0) return '1초 미만';
  return [
    if (seconds >= 60 || seconds == 0) '${seconds ~/ 60}분',
    if (seconds % 60 != 0) '${seconds % 60}초',
  ].join(' ');
}

// Older records may lack the bodyweight flag. Zero alone does not identify
// the exercise (for example, an unconfigured machine).
bool workoutExportBodyweight(String name, bool? flag, num? weight) =>
    flag == true ||
    (weight == 0 &&
        const {
          '행잉레그레이즈',
          'hanginglegraise',
          '풀업',
          'pullups',
          '백익스텐션',
          'hyperextensions(backextensions)',
        }.contains(name.toLowerCase().replaceAll(' ', '')));

class WorkoutExportRow {
  const WorkoutExportRow({
    required this.date,
    required this.name,
    required this.isCardio,
    this.set,
    this.reps,
    this.weight,
    this.isBodyweight,
    this.failed,
    this.rpe,
    this.minutes,
    this.distance,
    this.source,
  });

  final String date, name;
  final bool isCardio;
  final num? set, reps, weight, rpe, minutes, distance;
  final bool? isBodyweight, failed;
  final String? source;

  bool get _bodyweight => workoutExportBodyweight(name, isBodyweight, weight);

  String performance({required bool includeWeight}) {
    if (isCardio) {
      return [
        if (minutes != null) workoutExportDuration(minutes!),
        if (distance != null)
          '${workoutExportNumber(distance!)}km'
        else
          '거리 미기록',
      ].join(' · ');
    }
    return [
      if (_bodyweight)
        '맨몸'
      else if (includeWeight && weight == 0)
        '추가 중량 없음'
      else if (includeWeight && weight != null)
        '${workoutExportNumber(weight!)}kg${isBodyweight == null ? ' (체중 포함 여부 미상)' : ''}',
      if (reps != null) '${workoutExportNumber(reps!)}회',
      if (reps == null) '반복수 미기록',
    ].join(' × ');
  }

  String setDetail({required bool includeWeight}) =>
      '${set == null ? '세트' : '${workoutExportNumber(set!)}세트'}'
      ' · ${performance(includeWeight: includeWeight)}'
      '${failed == true ? ' · 미달' : ''}'
      ' · RPE ${rpe == null ? '-' : workoutExportNumber(rpe!)}';
}

class WorkoutExport {
  WorkoutExport({
    required this.start,
    required this.end,
    required Iterable<WorkoutExportRow> rows,
    this.deviceRecordCount = 0,
  }) : rows = List.unmodifiable(rows);

  final String start, end;
  final List<WorkoutExportRow> rows;
  final int deviceRecordCount;

  int get days => rows.map((row) => row.date).toSet().length;
  int get strengthSets => rows.where((row) => !row.isCardio).length;
  int get cardioRecords => rows.length - strengthSets;
  num get cardioMinutes =>
      rows.fold<num>(0, (sum, row) => sum + (row.minutes ?? 0));

  Map<String, List<WorkoutExportRow>> get strengthByExercise {
    final exercises = <String, List<WorkoutExportRow>>{};
    for (final row in rows.where((row) => !row.isCardio)) {
      (exercises[row.name] ??= []).add(row);
    }
    return exercises;
  }

  String strengthSummary(List<WorkoutExportRow> sets,
      {required bool includeWeight}) {
    final bodyweight = sets.isNotEmpty && sets.every((row) => row._bodyweight);
    final reps = sets.map((row) => row.reps).whereType<num>();
    final external = sets
        .where((row) => row.isBodyweight == false && (row.weight ?? 0) > 0)
        .map((row) => row.weight!);
    final weights = external.isEmpty
        ? null
        : external.reduce((max, weight) => weight > max ? weight : max);
    return [
      '${sets.length}세트',
      if (bodyweight) '맨몸',
      if ((bodyweight || sets.every((row) => row.weight == 0)) &&
          reps.isNotEmpty)
        '최고 ${workoutExportNumber(reps.reduce((a, b) => a > b ? a : b))}회',
      if (includeWeight && weights != null)
        '최고 ${workoutExportNumber(weights)}kg',
    ].join(' · ');
  }

  String dayText({required bool sets, required bool includeWeight}) {
    if (start != end) {
      throw StateError('운동 기록은 한 날짜씩 공유할 수 있습니다.');
    }
    return [
      '$start (${workoutExportWeekday(start)}) 운동 기록',
      '근력 $strengthSets세트 · 유산소 $cardioRecords건'
          '${cardioMinutes > 0 ? ' · ${workoutExportDuration(cardioMinutes)}' : ''}',
      for (final exercise in strengthByExercise.entries) ...[
        '${exercise.key} · ${strengthSummary(exercise.value, includeWeight: includeWeight)}',
        if (sets)
          for (final row in exercise.value)
            '  ${row.setDetail(includeWeight: includeWeight)}',
      ],
      for (final row in rows.where((row) => row.isCardio))
        '${row.name} · ${row.performance(includeWeight: false)}',
      if (deviceRecordCount > 0) '계정 미지정 기기 기록 $deviceRecordCount세트 포함',
    ].join('\n');
  }

  ActivityExportFile get csv => ActivityExportFile(
        name: 'workouts_${start}_$end.csv',
        mimeType: 'text/csv',
        content: exportCsv(
            [
              '날짜',
              '요일',
              '종류',
              '운동명',
              '세트순번',
              '실제반복수',
              '기록중량_kg',
              '맨몸',
              '시간_분',
              '거리_km',
              'RPE',
              '세트결과',
              '출처',
            ],
            rows.map((row) => [
                  row.date,
                  workoutExportWeekday(row.date),
                  row.isCardio ? '유산소' : '근력',
                  row.name,
                  row.set,
                  row.reps,
                  row.weight,
                  row.isCardio
                      ? null
                      : switch (row.isBodyweight) {
                          true => '예',
                          false => '아니오',
                          null => '미상',
                        },
                  row.minutes,
                  row.distance,
                  row.rpe,
                  row.isCardio
                      ? null
                      : switch (row.failed) {
                          true => '미달',
                          false => '성공',
                          null => '미상',
                        },
                  row.source,
                ])),
      );
}
