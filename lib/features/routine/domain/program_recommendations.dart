import 'package:flutter/material.dart';

import '../../../core/domain/models/user_profile.dart';
import 'beginner_program_catalog.dart';
import 'exercise.dart';

part 'hevy_programs.dart';

/// The primary modality is based on weekly strength sets. A tie is mixed.
/// Required equipment still includes accessory work, regardless of focus.
enum ProgramFocus {
  machine('머신', '머신 위주'),
  bodyweight('맨몸', '맨몸 위주'),
  freeWeight('프리웨이트', '프리웨이트 위주'),
  mixed('혼합', '혼합 웨이트'),
  cardio('유산소', '유산소');

  const ProgramFocus(this.label, this.description);
  final String label;
  final String description;
}

extension ProgramLevelLabel on TrainingLevel {
  String get shortLabel => switch (this) {
        TrainingLevel.beginner => '초급',
        TrainingLevel.intermediate => '중급',
        TrainingLevel.advanced => '고급',
      };
}

class ProgramRequirements {
  const ProgramRequirements(this.goals, this.gear,
      {required this.focus,
      this.equipment = const {},
      this.minimumLevel = TrainingLevel.beginner});

  final List<TrainingGoal> goals;
  final String gear;
  final ProgramFocus focus;
  final Set<EquipmentType> equipment;
  final TrainingLevel minimumLevel;

  bool isAvailableTo(UserProfile profile) =>
      profile.equipment.containsAll(equipment) &&
      profile.level.index >= minimumLevel.index;
}

const _freeWeights = {EquipmentType.freeWeight};
const _machines = {EquipmentType.machine};
const _gym = {EquipmentType.freeWeight, EquipmentType.machine};

const _requirements = <String, ProgramRequirements>{
  ..._hevyRequirements,
  'beginner_diet': ProgramRequirements(
    [TrainingGoal.fatLoss, TrainingGoal.generalFitness],
    '덤벨, 벤치, 랫 풀다운 머신',
    focus: ProgramFocus.freeWeight,
    equipment: _gym,
  ),
  'beginner_muscle': ProgramRequirements(
    [TrainingGoal.hypertrophy, TrainingGoal.strength],
    '덤벨, 벤치',
    focus: ProgramFocus.freeWeight,
    equipment: _freeWeights,
  ),
  'beginner_strength': ProgramRequirements(
    [TrainingGoal.strength, TrainingGoal.generalFitness],
    '레그 프레스, 체스트·숄더 프레스, 로우·랫 풀다운 머신',
    focus: ProgramFocus.machine,
    equipment: _machines,
  ),
  'beginner_powerlifting': ProgramRequirements(
    [TrainingGoal.strength],
    '바벨, 랙, 벤치, 덤벨, 로우·랫 풀다운 머신',
    focus: ProgramFocus.freeWeight,
    equipment: _gym,
  ),
  'beginner_mixed': ProgramRequirements(
    [TrainingGoal.generalFitness, TrainingGoal.fatLoss],
    '덤벨, 걷기 공간',
    focus: ProgramFocus.mixed,
    equipment: _freeWeights,
  ),
  'beginner_habit': ProgramRequirements(
    [TrainingGoal.generalFitness, TrainingGoal.fatLoss],
    '벽과 맨손 운동 공간',
    focus: ProgramFocus.bodyweight,
  ),
  'foundation_bodyweight': ProgramRequirements(
    [
      TrainingGoal.strength,
      TrainingGoal.hypertrophy,
      TrainingGoal.generalFitness
    ],
    '벽과 맨손 운동 공간',
    focus: ProgramFocus.bodyweight,
  ),
  'foundation_walking': ProgramRequirements(
    [TrainingGoal.fatLoss, TrainingGoal.generalFitness],
    '걷기 공간',
    focus: ProgramFocus.cardio,
  ),
  'upper_lower_dumbbell': ProgramRequirements(
    [TrainingGoal.hypertrophy, TrainingGoal.strength],
    '덤벨과 운동 공간',
    focus: ProgramFocus.freeWeight,
    equipment: _freeWeights,
    minimumLevel: TrainingLevel.intermediate,
  ),
  'stronglifts': ProgramRequirements(
    [TrainingGoal.strength],
    '바벨, 랙, 벤치',
    focus: ProgramFocus.freeWeight,
    equipment: _freeWeights,
    minimumLevel: TrainingLevel.intermediate,
  ),
  'push_pull_legs': ProgramRequirements(
    [TrainingGoal.hypertrophy],
    '바벨, 랙, 벤치, 철봉, 레그 프레스 머신',
    focus: ProgramFocus.freeWeight,
    equipment: _gym,
    minimumLevel: TrainingLevel.advanced,
  ),
  'daily_cardio': ProgramRequirements(
    [TrainingGoal.fatLoss, TrainingGoal.generalFitness],
    '실내 사이클, 러닝머신',
    focus: ProgramFocus.cardio,
    equipment: _machines,
    minimumLevel: TrainingLevel.intermediate,
  ),
};

ProgramRequirements? programRequirements(WeeklyProgram program) =>
    _requirements[program.id];

List<WeeklyProgram> recommendWeeklyPrograms(
    List<WeeklyProgram> programs, UserProfile profile) {
  final frequency = profile.frequency.days;
  final matches =
      <({WeeklyProgram program, int goal, int level, int days, int order})>[];
  for (final (index, program) in programs.indexed) {
    final requirement = programRequirements(program);
    if (requirement == null ||
        !requirement.isAvailableTo(profile) ||
        program.weeklyExercises.length > frequency.max) {
      continue;
    }
    final goalIndex = requirement.goals.indexOf(profile.goal);
    matches.add((
      program: program,
      goal: goalIndex == -1 ? TrainingGoal.values.length : goalIndex,
      level: requirement.minimumLevel.index,
      days: program.weeklyExercises.length,
      order: index,
    ));
  }
  matches.sort((a, b) {
    final aFits = a.days >= frequency.min;
    final bFits = b.days >= frequency.min;
    if (aFits != bFits) return aFits ? -1 : 1;
    final goal = a.goal.compareTo(b.goal);
    if (goal != 0) return goal;
    final level = b.level.compareTo(a.level);
    if (level != 0) return level;
    final days = b.days.compareTo(a.days);
    return days == 0 ? a.order.compareTo(b.order) : days;
  });
  return matches.take(3).map((match) => match.program).toList();
}

List<WeeklyProgram> additionalWeeklyPrograms() {
  Exercise exercise(String id, String name, int sets, int reps,
          {bool body = false, bool cardio = false}) =>
      Exercise.initial(
        id: id,
        name: name,
        sets: sets,
        reps: reps,
        weight: 0,
        isBodyweight: body,
        isCardio: cardio,
      );

  return [
    WeeklyProgram(
      id: 'foundation_bodyweight',
      title: '맨몸 전신 2일',
      level: '기초 근력',
      description: '벽 푸시업과 맨몸 하체 운동으로 전신을 연습합니다.',
      icon: Icons.accessibility_new,
      color: Colors.indigo,
      progression: '모든 세트에서 같은 자세를 유지할 수 있으면 반복 수를 조금씩 조절하세요.',
      weeklyExercises: {
        DateTime.monday: [
          exercise('body_d1_push', '벽 푸시업', 2, 8, body: true),
          exercise('body_d1_squat', '맨몸 스쿼트', 2, 10, body: true),
          exercise('body_d1_bridge', '글루트 브리지', 2, 10, body: true),
        ],
        DateTime.thursday: [
          exercise('body_d4_push', '벽 푸시업', 2, 8, body: true),
          exercise('body_d4_squat', '맨몸 스쿼트', 2, 10, body: true),
          exercise('body_d4_raise', '엎드린 W 레이즈', 2, 8, body: true),
        ],
      },
    ),
    WeeklyProgram(
      id: 'foundation_walking',
      title: '걷기 체력 2일',
      level: '유산소 입문',
      description: '대화할 수 있는 속도로 걷고 시간과 이동 거리를 기록합니다.',
      icon: Icons.directions_walk,
      color: Colors.teal,
      progression: '비슷한 코스와 체감 강도에서 기록을 비교하세요.',
      weeklyExercises: {
        DateTime.tuesday: [
          exercise('walk_d2', '걷기', 1, 20, body: true, cardio: true),
        ],
        DateTime.friday: [
          exercise('walk_d5', '걷기', 1, 20, body: true, cardio: true),
        ],
      },
    ),
    WeeklyProgram(
      id: 'upper_lower_dumbbell',
      title: '덤벨 상·하체 4일',
      level: '중급 근육량 증가',
      description: '상체와 하체를 번갈아 훈련합니다. 바닥에서 프레스할 수 있습니다.',
      icon: Icons.fitness_center,
      color: Colors.deepPurple,
      progression: '자세를 유지할 수 있는 중량을 선택하고 이전 세트 기록을 참고하세요.',
      weeklyExercises: {
        DateTime.monday: [
          exercise('split_d1_press', '덤벨 플로어 프레스', 3, 8),
          exercise('split_d1_row', '원암 덤벨 로우', 3, 10),
          exercise('split_d1_curl', '덤벨 컬', 2, 12),
        ],
        DateTime.tuesday: [
          exercise('split_d2_squat', '덤벨 스쿼트', 3, 8),
          exercise('split_d2_hinge', '덤벨 루마니안 데드리프트', 3, 8),
          exercise('split_d2_calf', '덤벨 카프 레이즈', 2, 12),
        ],
        DateTime.thursday: [
          exercise('split_d4_press', '덤벨 숄더 프레스', 3, 8),
          exercise('split_d4_row', '원암 덤벨 로우', 3, 10),
          exercise('split_d4_raise', '덤벨 레터럴 레이즈', 2, 12),
        ],
        DateTime.friday: [
          exercise('split_d5_lunge', '덤벨 리버스 런지', 3, 8),
          exercise('split_d5_hinge', '덤벨 루마니안 데드리프트', 3, 8),
          exercise('split_d5_calf', '덤벨 카프 레이즈', 2, 12),
        ],
      },
    ),
    ..._hevyPrograms(),
  ];
}
