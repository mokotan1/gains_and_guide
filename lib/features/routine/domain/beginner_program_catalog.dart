import 'package:flutter/material.dart';
import 'exercise.dart';

/// Source-inspired starter weeks. Prescriptions and fatigue guidance are app adaptations.
class WeeklyProgram {
  final String id, title, level, description, progression, stable, mild, high;
  final String? sourceTitle, sourceUrl;
  final Map<int, List<Exercise>> weeklyExercises;
  final IconData icon;
  final Color color;
  WeeklyProgram(
      {this.id = '',
      required this.title,
      required this.level,
      required this.description,
      required this.weeklyExercises,
      required this.icon,
      required this.color,
      this.sourceTitle,
      this.sourceUrl,
      this.progression = '',
      this.stable = '',
      this.mild = '',
      this.high = ''});
}

class _Move {
  final String key, name;
  final int sets, reps;
  final bool bodyweight, cardio;
  const _Move(this.key, this.name,
      {required this.sets,
      required this.reps,
      this.bodyweight = false,
      this.cardio = false});
}

List<WeeklyProgram> beginnerPrograms() {
  Exercise move(
          String cycle, int day, String key, String name, int sets, int reps,
          {bool body = false, bool cardio = false}) =>
      Exercise.initial(
          id: 'beginner_${cycle}_d${day}_$key',
          name: name,
          sets: sets,
          reps: reps,
          weight: 0,
          isBodyweight: body,
          isCardio: cardio);
  Map<int, List<Exercise>> days(String cycle, Map<int, List<_Move>> plan) =>
      plan.map((d, rows) => MapEntry(
          d,
          rows
              .map((r) => move(cycle, d, r.key, r.name, r.sets, r.reps,
                  body: r.bodyweight, cardio: r.cardio))
              .toList()));
  WeeklyProgram program(
          String id,
          String title,
          String goal,
          String source,
          String url,
          Map<int, List<_Move>> plan,
          String progression,
          String stable,
          String mild,
          String high) =>
      WeeklyProgram(
          id: 'beginner_$id',
          title: title,
          level: '$goal · 입문',
          description:
              '원전의 취지를 바탕으로 운동량을 낮춘 입문 1주 사이클입니다. 쉬는 날은 회복하고, 외부 중량은 자세를 유지할 수 있게 직접 정하세요.',
          sourceTitle: source,
          sourceUrl: url,
          weeklyExercises: days(id, plan),
          icon: Icons.fitness_center,
          color: Colors.blue,
          progression: progression,
          stable: stable,
          mild: mild,
          high: high);
  return [
    program(
        'diet',
        '체중관리 · 웨이트와 걷기',
        '다이어트',
        'M&S · 8 Week Fat Loss Workout for Beginners',
        'https://www.muscleandstrength.com/workouts/beginner-fat-loss-workout',
        {
          1: [
            _Move('goblet', '고블릿 스쿼트', sets: 2, reps: 10),
            _Move('press', '덤벨 벤치 프레스', sets: 2, reps: 10),
            _Move('row', '원암 덤벨 로우', sets: 2, reps: 10),
            _Move('walk', '걷기',
                sets: 1, reps: 20, bodyweight: true, cardio: true)
          ],
          3: [
            _Move('hinge', '덤벨 루마니안 데드리프트', sets: 2, reps: 10),
            _Move('press', '덤벨 숄더 프레스', sets: 2, reps: 10),
            _Move('pulldown', '랫 풀다운', sets: 2, reps: 10),
            _Move('walk', '걷기',
                sets: 1, reps: 20, bodyweight: true, cardio: true)
          ],
          5: [
            _Move('goblet', '고블릿 스쿼트', sets: 2, reps: 10),
            _Move('press', '덤벨 벤치 프레스', sets: 2, reps: 10),
            _Move('row', '원암 덤벨 로우', sets: 2, reps: 10),
            _Move('walk', '걷기',
                sets: 1, reps: 20, bodyweight: true, cardio: true)
          ]
        },
        '원전 주4회 상하체를 주3회 전신으로 줄인 재구성입니다. 목표 반복을 편안히 마친 뒤 한 종목만 소폭 증량하세요. 체중 변화는 식사와 활동량도 함께 확인하세요.',
        '웨이트 유지, 걷기는 편하면 5분만 추가하세요.',
        '증량을 쉬고 걷기를 10–15분으로 줄이세요.',
        '웨이트를 종목당 1세트로 줄이고 걷기 또는 휴식을 선택하세요.'),
    program(
        'muscle',
        '근비대 · 덤벨 전신 3일',
        '보디빌딩',
        'Josh England · 3 Day Full Body Dumbbell Workout',
        'https://www.muscleandstrength.com/workouts/3-day-full-body-dumbbell-workout',
        {
          1: [
            _Move('squat', '덤벨 스쿼트', sets: 2, reps: 10),
            _Move('press', '덤벨 벤치 프레스', sets: 2, reps: 10),
            _Move('row', '원암 덤벨 로우', sets: 2, reps: 10),
            _Move('curl', '덤벨 컬', sets: 2, reps: 10)
          ],
          3: [
            _Move('hinge', '덤벨 루마니안 데드리프트', sets: 2, reps: 10),
            _Move('press', '덤벨 숄더 프레스', sets: 2, reps: 10),
            _Move('row', '원암 덤벨 로우', sets: 2, reps: 10),
            _Move('calf', '덤벨 카프 레이즈', sets: 2, reps: 12)
          ],
          5: [
            _Move('lunge', '덤벨 리버스 런지', sets: 2, reps: 8),
            _Move('press', '덤벨 벤치 프레스', sets: 2, reps: 10),
            _Move('row', '원암 덤벨 로우', sets: 2, reps: 10),
            _Move('raise', '덤벨 레터럴 레이즈', sets: 2, reps: 12)
          ]
        },
        '좌우 운동은 각 측 횟수입니다. 2회 정도 여유를 남기고, 모든 세트가 편해지면 다음 회차에 최소 단위로 증량하세요. 세트 수는 우선 유지합니다.',
        '반복과 자세가 안정되면 한 종목만 최소 단위 증량하세요.',
        '중량 유지, 마지막 보조 운동 1세트를 생략하세요.',
        '모든 종목을 1세트로 줄이거나 하루 더 쉬세요.'),
    program(
        'strength',
        '일반체력 · 머신 기초 근력 2일',
        '일반체력 / 기초 근력',
        'Barbell Medicine · Beginner Prescription',
        'https://www.barbellmedicine.com/the-beginner-prescription/',
        {
          1: [
            _Move('legpress', '레그 프레스', sets: 2, reps: 8),
            _Move('chest', '체스트 프레스 머신', sets: 2, reps: 8),
            _Move('row', '시티드 로우 머신', sets: 2, reps: 8)
          ],
          4: [
            _Move('legpress', '레그 프레스', sets: 2, reps: 8),
            _Move('shoulder', '숄더 프레스 머신', sets: 2, reps: 8),
            _Move('lat', '랫 풀다운', sets: 2, reps: 8)
          ]
        },
        '원전의 초보 처방과 머신 선택 취지를 참고한 앱 주2일 재구성입니다. 약 3회 여유를 남기는 중량으로 시작하고 모든 세트가 안정되면 최소 단위 증량하세요.',
        '동일 중량에서 자세 확인 후 한 종목 최소 단위 증량하세요.',
        '증량 없이 반복하고 필요하면 1세트만 수행하세요.',
        '다음 회차는 하루 미루거나 중량과 세트를 낮추세요.'),
    program(
        'powerlifting',
        '3대 운동 · 기술 입문 3일',
        '파워리프팅',
        'PowerliftingToWin · Novice Program',
        'https://www.powerliftingtowin.com/powerlifting-novice-program/',
        {
          1: [
            _Move('squat', '백 스쿼트', sets: 3, reps: 5),
            _Move('bench', '벤치 프레스', sets: 3, reps: 5),
            _Move('row', '시티드 케이블 로우', sets: 2, reps: 10)
          ],
          3: [
            _Move('deadlift', '컨벤셔널 데드리프트', sets: 2, reps: 5),
            _Move('bench', '벤치 프레스', sets: 3, reps: 5),
            _Move('lat', '랫 풀다운', sets: 2, reps: 10)
          ],
          5: [
            _Move('squat', '백 스쿼트', sets: 3, reps: 5),
            _Move('bench', '벤치 프레스', sets: 3, reps: 5),
            _Move('hinge', '덤벨 루마니안 데드리프트', sets: 2, reps: 8)
          ]
        },
        '원전 기반의 낮은 운동량 기술 입문 구성입니다. 빈 봉도 무거우면 가벼운 봉을 사용하고, 2–3회 여유가 있을 때만 다음 회차 최소 단위 증량하세요. 최대중량 검사는 하지 않습니다.',
        '스쿼트·벤치·데드리프트 중 한 종목만 최소 단위 증량하세요.',
        '증량을 쉬고 주 운동 한 세트를 줄여 기술을 확인하세요.',
        '고중량 연습을 쉬고 가벼운 기술 연습 또는 휴식을 선택하세요.'),
    program(
        'mixed',
        '균형 체력 · 근력과 유산소',
        '혼합',
        'ACE · Kick Start Workout',
        'https://www.acefitness.org/resources/everyone/blog/6595/ace-s-kick-start-workout-phase-ii/',
        {
          1: [
            _Move('squat', '고블릿 스쿼트', sets: 1, reps: 10),
            _Move('row', '덤벨 벤트오버 로우', sets: 1, reps: 10),
            _Move('pushup', '무릎 푸시업', sets: 1, reps: 8, bodyweight: true),
            _Move('walk', '걷기',
                sets: 1, reps: 15, bodyweight: true, cardio: true)
          ],
          3: [
            _Move('walk', '빠르게 걷기',
                sets: 1, reps: 20, bodyweight: true, cardio: true)
          ],
          5: [
            _Move('lunge', '맨몸 리버스 런지', sets: 1, reps: 8, bodyweight: true),
            _Move('press', '덤벨 숄더 프레스', sets: 1, reps: 10),
            _Move('bridge', '글루트 브리지', sets: 1, reps: 12, bodyweight: true),
            _Move('walk', '걷기',
                sets: 1, reps: 15, bodyweight: true, cardio: true)
          ]
        },
        'ACE 전체 12주의 복제가 아닌 2단계 동작을 참고한 입문 주간입니다. 근력과 유산소 중 하나만 늘리세요. 감량 전용 원전이 아닙니다.',
        '근력 1세트 추가 또는 걷기 5분 추가 중 하나만 선택하세요.',
        '근력량 유지, 걷기는 대화 가능한 편한 속도로 하세요.',
        '근력 대신 편한 걷기 10분 또는 휴식을 선택하세요.'),
    program(
        'habit',
        '일반체력 · 짧은 맨몸 습관 3일',
        '습관 형성',
        'Nerd Fitness · Beginner Body Weight Workout',
        'https://www.nerdfitness.com/blog/beginner-body-weight-workout-burn-fat-build-muscle/',
        {
          1: [
            _Move('squat', '맨몸 스쿼트', sets: 1, reps: 8, bodyweight: true),
            _Move('pushup', '벽 푸시업', sets: 1, reps: 8, bodyweight: true),
            _Move('wraise', '엎드린 W 레이즈', sets: 1, reps: 8, bodyweight: true),
            _Move('walk', '걷기',
                sets: 1, reps: 10, bodyweight: true, cardio: true)
          ],
          3: [
            _Move('squat', '맨몸 스쿼트', sets: 1, reps: 8, bodyweight: true),
            _Move('pushup', '벽 푸시업', sets: 1, reps: 8, bodyweight: true),
            _Move('wraise', '엎드린 W 레이즈', sets: 1, reps: 8, bodyweight: true),
            _Move('walk', '걷기',
                sets: 1, reps: 10, bodyweight: true, cardio: true)
          ],
          5: [
            _Move('squat', '맨몸 스쿼트', sets: 1, reps: 8, bodyweight: true),
            _Move('pushup', '벽 푸시업', sets: 1, reps: 8, bodyweight: true),
            _Move('wraise', '엎드린 W 레이즈', sets: 1, reps: 8, bodyweight: true),
            _Move('walk', '걷기',
                sets: 1, reps: 10, bodyweight: true, cardio: true)
          ]
        },
        'Nerd Fitness 맨몸 서킷을 더 짧게 줄이고 벽 푸시업으로 낮추고 등·견갑 움직임을 위한 W 레이즈를 보탠 앱 적응 주간입니다. 출석과 편안한 동작을 먼저 익히고 2주간 편하면 걷기만 5분 늘리세요.',
        '짧은 구성을 그대로 반복해 출석을 이어가세요.',
        '맨몸 한 종목과 걷기 5분만 해도 됩니다.',
        '휴식한 뒤 가장 쉬운 한 동작부터 다시 시작하세요.'),
  ];
}
