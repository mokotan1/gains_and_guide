part of 'program_recommendations.dart';

// Local adaptations. Template IDs identify the movement, not a user workout.
// Keep each slot stable when a day's exercises are reordered.
enum _Lift {
  legPress('C7973E0E', '레그 프레스'),
  chest('7EB3F7C3', '체스트 프레스 머신'),
  shoulder('9237BAD1', '숄더 프레스 머신'),
  row('1DF4A847', '시티드 로우 머신'),
  lat('473CF5B8', '랫 풀다운'),
  curl('11A123F3', '시티드 레그 컬'),
  hack('1E42FD5F', '핵 스쿼트 머신'),
  extension('75A4F6C4', '레그 익스텐션'),
  calf('E05C2C38', '스탠딩 카프 레이즈 머신'),
  hip('68CE0B9B', '힙 쓰러스트 머신'),
  rear('D8281C62', '리버스 펙덱 플라이'),
  side('D5D0354D', '레터럴 레이즈 머신'),
  arm('AF328E3D', '이두 컬 머신'),
  incline('FBF92739', '인클라인 체스트 프레스 머신'),
  push('392887AA', '푸시업', body: true),
  pike('0EFE8162', '파이크 푸시업', body: true),
  squat('9694DA61', '맨몸 스쿼트', body: true),
  lunge('C284D923', '리버스 런지', body: true),
  bridge('CBC0D834', '싱글 레그 글루트 브리지', body: true),
  superman('218DA87C', '슈퍼맨', body: true),
  crunch('A41C7261', '바이시클 크런치', body: true),
  deadBug('D8911FC4', '데드 버그', body: true),
  pull('1B2B1E7C', '풀업', body: true),
  chin('29083183', '친업', body: true),
  bench('79D0BB3A', '플랫 벤치 프레스'),
  press('7B8D84E8', '오버헤드 프레스 (OHP)'),
  barRow('55E6546F', '바벨 로우'),
  front('5046D0A9', '프론트 스쿼트'),
  deadlift('C6272009', '컨벤셔널 데드리프트'),
  rdl('2B4B7310', '바벨 루마니안 데드리프트'),
  dbBench('3601968B', '덤벨 벤치 프레스'),
  dbRow('F1E57334', '원암 덤벨 로우'),
  dbPress('878CD1D0', '덤벨 숄더 프레스'),
  dbLunge('FFDA283B', '덤벨 리버스 런지'),
  dbSide('422B08F1', '덤벨 레터럴 레이즈'),
  dbHinge('72CFFAD5', '덤벨 루마니안 데드리프트'),
  dbCalf('6DA40660', '덤벨 카프 레이즈'),
  dbCurl('37FCC2BB', '덤벨 컬'),
  goblet('3D0C7C75', '고블릿 스쿼트');

  const _Lift(this.template, this.name, {this.body = false});
  final String template, name;
  final bool body;

  Exercise slot(String program, int weekday, int sets, int reps) =>
      Exercise.initial(
          id: '${program}_d${weekday}_$template',
          name: name,
          sets: sets,
          reps: reps,
          weight: 0,
          isBodyweight: body);
}

const _hevyRequirements = <String, ProgramRequirements>{
  'hevy_machine_full': ProgramRequirements(
    [TrainingGoal.generalFitness, TrainingGoal.hypertrophy],
    '레그 프레스·레그 컬, 프레스·로우·랫 풀다운 머신',
    focus: ProgramFocus.machine,
    minimumLevel: TrainingLevel.beginner,
    equipment: _machines,
  ),
  'hevy_machine_upper_lower': ProgramRequirements(
    [TrainingGoal.hypertrophy, TrainingGoal.strength],
    '프레스·로우·랫 풀다운·리버스 펙덱, 레그 프레스·컬·익스텐션·카프 머신',
    focus: ProgramFocus.machine,
    minimumLevel: TrainingLevel.intermediate,
    equipment: _machines,
  ),
  'hevy_machine_ppl': ProgramRequirements(
    [TrainingGoal.hypertrophy],
    '가슴·어깨 프레스, 로우·랫 풀다운·팔·어깨 머신, 핵 스쿼트·레그 프레스·컬·익스텐션·힙·카프 머신',
    focus: ProgramFocus.machine,
    minimumLevel: TrainingLevel.advanced,
    equipment: _machines,
  ),
  'hevy_body_full': ProgramRequirements(
    [TrainingGoal.generalFitness, TrainingGoal.strength],
    '바닥 운동 공간',
    focus: ProgramFocus.bodyweight,
    minimumLevel: TrainingLevel.intermediate,
  ),
  'hevy_body_bar': ProgramRequirements(
    [TrainingGoal.strength, TrainingGoal.hypertrophy],
    '철봉과 바닥 운동 공간',
    equipment: {EquipmentType.bodyweight},
    focus: ProgramFocus.bodyweight,
    minimumLevel: TrainingLevel.advanced,
  ),
  'hevy_mixed_full': ProgramRequirements(
    [TrainingGoal.hypertrophy, TrainingGoal.generalFitness],
    '덤벨, 레그 프레스·컬, 체스트 프레스·로우·랫 풀다운 머신',
    focus: ProgramFocus.mixed,
    minimumLevel: TrainingLevel.intermediate,
    equipment: _gym,
  ),
  'hevy_mixed_upper_lower': ProgramRequirements(
    [TrainingGoal.hypertrophy, TrainingGoal.strength],
    '바벨, 랙, 벤치, 상체 프레스·로우·랫 풀다운, 레그 프레스·컬·카프 머신',
    focus: ProgramFocus.mixed,
    minimumLevel: TrainingLevel.advanced,
    equipment: _gym,
  ),
  'hevy_free_strength': ProgramRequirements(
    [TrainingGoal.strength, TrainingGoal.hypertrophy],
    '바벨, 랙, 벤치, 덤벨',
    focus: ProgramFocus.freeWeight,
    minimumLevel: TrainingLevel.advanced,
    equipment: _freeWeights,
  ),
};

List<WeeklyProgram> _hevyPrograms() {
  const three = '3-day-split-workout-complete-guide';
  const upper = 'upper-lower-split-complete-guide';
  const five = 'pplul-split';
  const home = 'best-home-workout-for-men';
  WeeklyProgram plan(
      String id,
      String title,
      String description,
      String progression,
      String guide,
      Map<int, List<(_Lift, int, int)>> days) {
    final category = _hevyRequirements[id]!;
    return WeeklyProgram(
        id: id,
        title: title,
        level: category.minimumLevel.shortLabel,
        description: description,
        progression: progression,
        sourceTitle: 'Hevy 운동 목록과 분할 가이드 참고 · 앱에서 재구성',
        sourceUrl: 'https://www.hevyapp.com/$guide/',
        icon: category.focus == ProgramFocus.bodyweight
            ? Icons.accessibility_new_rounded
            : Icons.fitness_center_rounded,
        color: Colors.teal,
        weeklyExercises: {
          for (final day in days.entries)
            day.key: [
              for (final (lift, sets, reps) in day.value)
                lift.slot(id, day.key, sets, reps)
            ]
        });
  }

  return [
    plan(
        'hevy_machine_full',
        '머신 전신 3일',
        '월·금은 가슴과 등, 수요일은 어깨와 등을 하체 운동과 함께 훈련합니다.',
        '먼저 좌석 위치와 중량을 정하고, 반복이 안정되면 한 단계씩 올리세요.',
        three, {
      1: [
        (_Lift.legPress, 2, 10),
        (_Lift.chest, 2, 10),
        (_Lift.row, 2, 10),
        (_Lift.curl, 2, 12),
      ],
      3: [
        (_Lift.legPress, 2, 10),
        (_Lift.shoulder, 2, 10),
        (_Lift.lat, 2, 10),
        (_Lift.curl, 2, 12),
      ],
      5: [
        (_Lift.legPress, 2, 12),
        (_Lift.chest, 2, 10),
        (_Lift.row, 2, 10),
        (_Lift.curl, 2, 12),
      ],
    }),
    plan(
        'hevy_machine_upper_lower',
        '머신 상·하체 4일',
        '월·목은 상체, 화·금은 하체입니다. 같은 부위도 요일에 따라 첫 종목을 바꿉니다.',
        '첫 종목부터 중량을 기록하고, 모든 세트의 목표 횟수를 채우면 다음 주에 한 단계 올리세요.',
        upper, {
      1: [
        (_Lift.chest, 3, 8),
        (_Lift.row, 3, 10),
        (_Lift.shoulder, 3, 10),
        (_Lift.lat, 3, 10),
      ],
      2: [
        (_Lift.legPress, 4, 10),
        (_Lift.curl, 3, 12),
        (_Lift.extension, 3, 12),
        (_Lift.calf, 3, 15),
      ],
      4: [
        (_Lift.lat, 3, 8),
        (_Lift.shoulder, 3, 10),
        (_Lift.row, 3, 10),
        (_Lift.chest, 3, 12),
        (_Lift.rear, 2, 15),
      ],
      5: [
        (_Lift.curl, 3, 10),
        (_Lift.legPress, 3, 12),
        (_Lift.extension, 3, 12),
        (_Lift.calf, 3, 15),
      ],
    }),
    plan(
        'hevy_machine_ppl',
        '머신 3분할과 상·하체 5일',
        '월~수는 밀기·당기기·하체로 나눕니다. 목요일에 쉬고 금·토에는 상체와 하체를 한 번씩 더 훈련합니다.',
        '같은 종목이라도 주 초와 주 후반의 목표 횟수가 다릅니다. 같은 요일의 기록을 비교하세요.',
        five, {
      1: [
        (_Lift.chest, 4, 8),
        (_Lift.incline, 3, 10),
        (_Lift.shoulder, 3, 10),
        (_Lift.side, 3, 15),
      ],
      2: [
        (_Lift.lat, 4, 8),
        (_Lift.row, 4, 10),
        (_Lift.rear, 3, 15),
        (_Lift.arm, 3, 12),
      ],
      3: [
        (_Lift.hack, 4, 8),
        (_Lift.curl, 3, 10),
        (_Lift.extension, 3, 12),
        (_Lift.calf, 3, 15),
      ],
      5: [
        (_Lift.incline, 3, 12),
        (_Lift.row, 3, 12),
        (_Lift.shoulder, 3, 12),
        (_Lift.lat, 3, 12),
      ],
      6: [
        (_Lift.legPress, 4, 12),
        (_Lift.hip, 3, 10),
        (_Lift.curl, 3, 12),
        (_Lift.calf, 3, 15),
      ],
    }),
    plan(
        'hevy_body_full',
        '기구 없는 전신 3일',
        '스쿼트와 런지에 푸시업, 등과 코어 운동을 조합했습니다. 철봉 없이 따라 할 수 있습니다.',
        '좌우 동작은 한쪽 기준입니다. 반복 수를 늘리기 전에 내려가는 속도를 일정하게 맞추세요.',
        home, {
      1: [
        (_Lift.squat, 3, 15),
        (_Lift.push, 3, 10),
        (_Lift.superman, 3, 12),
        (_Lift.deadBug, 3, 8),
      ],
      3: [
        (_Lift.lunge, 3, 10),
        (_Lift.pike, 3, 6),
        (_Lift.bridge, 3, 10),
        (_Lift.crunch, 3, 10),
      ],
      5: [
        (_Lift.squat, 3, 15),
        (_Lift.push, 3, 12),
        (_Lift.bridge, 3, 10),
        (_Lift.superman, 3, 12),
        (_Lift.deadBug, 2, 10),
      ],
    }),
    plan(
        'hevy_body_bar',
        '철봉 맨몸 상·하체 4일',
        '풀업과 친업을 다른 날에 연습합니다. 하체는 한 발씩 지지하는 동작에 집중합니다.',
        '좌우 동작은 한쪽 기준입니다. 반동 없이 정한 범위를 유지한 횟수만 기록하세요.',
        home, {
      1: [
        (_Lift.pull, 4, 6),
        (_Lift.push, 4, 15),
        (_Lift.pike, 3, 8),
        (_Lift.superman, 3, 12),
      ],
      2: [
        (_Lift.lunge, 4, 12),
        (_Lift.bridge, 4, 12),
        (_Lift.squat, 3, 20),
        (_Lift.deadBug, 3, 12),
      ],
      4: [
        (_Lift.chin, 4, 8),
        (_Lift.pike, 4, 10),
        (_Lift.push, 3, 15),
        (_Lift.superman, 3, 15),
      ],
      5: [
        (_Lift.squat, 4, 20),
        (_Lift.lunge, 3, 12),
        (_Lift.bridge, 4, 15),
        (_Lift.crunch, 3, 15),
      ],
    }),
    plan(
        'hevy_mixed_full',
        '덤벨과 머신 전신 3일',
        '덤벨 두 종목과 머신 두 종목으로 매번 하체와 상체를 함께 훈련합니다.',
        '원암 로우와 런지는 한쪽 기준입니다. 머신과 덤벨의 중량은 각각 정하세요.',
        three, {
      1: [
        (_Lift.goblet, 3, 10),
        (_Lift.chest, 3, 10),
        (_Lift.dbRow, 3, 10),
        (_Lift.curl, 3, 12),
      ],
      3: [
        (_Lift.legPress, 3, 10),
        (_Lift.dbPress, 3, 8),
        (_Lift.lat, 3, 10),
        (_Lift.dbHinge, 3, 10),
      ],
      5: [
        (_Lift.dbLunge, 3, 10),
        (_Lift.chest, 3, 12),
        (_Lift.row, 3, 10),
        (_Lift.dbHinge, 3, 10),
      ],
    }),
    plan(
        'hevy_mixed_upper_lower',
        '바벨과 머신 상·하체 4일',
        '바벨 복합 운동을 먼저 하고 머신으로 같은 부위를 보완합니다. 주 초는 낮은 반복 수에 집중합니다.',
        '바벨과 머신의 세트 수는 같습니다. 주 후반에는 반복 수에 맞춰 중량을 조절하세요.',
        upper, {
      1: [
        (_Lift.bench, 4, 5),
        (_Lift.barRow, 4, 6),
        (_Lift.lat, 4, 10),
        (_Lift.shoulder, 4, 10),
      ],
      2: [
        (_Lift.front, 4, 5),
        (_Lift.rdl, 3, 8),
        (_Lift.curl, 3, 12),
        (_Lift.calf, 4, 12),
      ],
      4: [
        (_Lift.press, 3, 8),
        (_Lift.barRow, 3, 10),
        (_Lift.chest, 3, 12),
        (_Lift.lat, 3, 12),
      ],
      5: [
        (_Lift.deadlift, 3, 5),
        (_Lift.front, 3, 8),
        (_Lift.legPress, 3, 12),
        (_Lift.curl, 3, 12),
      ],
    }),
    plan(
        'hevy_free_strength',
        '바벨 중심 근력 4일',
        '벤치 프레스, 프론트 스쿼트, 오버헤드 프레스, 데드리프트를 하루에 하나씩 주 운동으로 배치했습니다.',
        '런지와 원암 로우는 한쪽 기준입니다. 주 운동의 마지막 세트까지 자세가 안정적이면 소폭 증량하세요.',
        upper, {
      1: [
        (_Lift.bench, 4, 5),
        (_Lift.barRow, 4, 6),
        (_Lift.dbPress, 3, 10),
        (_Lift.dbCurl, 3, 12),
      ],
      2: [
        (_Lift.front, 4, 5),
        (_Lift.rdl, 3, 8),
        (_Lift.dbLunge, 3, 8),
        (_Lift.dbCalf, 3, 15),
      ],
      4: [
        (_Lift.press, 4, 5),
        (_Lift.dbRow, 4, 8),
        (_Lift.dbBench, 3, 10),
        (_Lift.dbSide, 3, 12),
      ],
      5: [
        (_Lift.deadlift, 3, 4),
        (_Lift.front, 3, 8),
        (_Lift.dbLunge, 3, 10),
        (_Lift.dbCalf, 3, 15),
      ],
    }),
  ];
}
