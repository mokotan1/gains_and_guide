/// Small additive pack for existing installations, plus search aliases for
/// common gym vocabulary. Existing catalog names and IDs stay authoritative.
class CommonExerciseCatalog {
  CommonExerciseCatalog._();

  static const additions = <CommonCatalogExercise>[
    CommonCatalogExercise(
      name: 'Bird Dog',
      koreanName: '버드독',
      equipment: 'none',
      primaryMuscles: 'abs, lower back',
      secondaryMuscles: 'glutes',
      force: 'static',
      mechanic: 'compound',
      instructions: '네발기기 자세에서 한쪽 팔과 반대쪽 다리를 뻗는 코어 운동입니다. 좌우를 구분해 기록합니다.',
      aliases: ['버드 독', 'birddog'],
    ),
    CommonCatalogExercise(
      name: 'Machine Lateral Raise',
      koreanName: '머신 레터럴 레이즈',
      equipment: 'machine',
      primaryMuscles: 'shoulders',
      force: 'push',
      instructions: '측면 어깨 레이즈 머신을 이용하는 운동입니다. 머신 표시 중량을 기록합니다.',
      aliases: ['머신 사레레', '레터럴 레이즈 머신', '사이드 레터럴 머신'],
    ),
    CommonCatalogExercise(
      name: 'Machine Hip Thrust',
      koreanName: '머신 힙 쓰러스트',
      equipment: 'machine',
      primaryMuscles: 'glutes',
      secondaryMuscles: 'hamstrings',
      force: 'push',
      mechanic: 'compound',
      instructions: '힙 쓰러스트 전용 머신을 이용하는 운동입니다. 머신에 설정한 중량을 기록합니다.',
      aliases: ['힙 쓰러스트 머신', '힙쓰러스트 머신', '힙스러스트 머신', '글루트 드라이브'],
    ),
    CommonCatalogExercise(
      name: 'Machine Back Extension',
      koreanName: '머신 백 익스텐션',
      equipment: 'machine',
      primaryMuscles: 'lower back',
      secondaryMuscles: 'glutes, hamstrings',
      force: 'pull',
      instructions: '허리 신전 전용 머신을 이용하는 운동입니다. 맨몸 백 익스텐션과 별도 종목으로 기록합니다.',
      aliases: ['백 익스텐션 머신', '로워 백 머신', '허리 머신'],
    ),
    CommonCatalogExercise(
      name: 'Machine Glute Kickback',
      koreanName: '머신 글루트 킥백',
      equipment: 'machine',
      primaryMuscles: 'glutes',
      secondaryMuscles: 'hamstrings',
      force: 'push',
      instructions: '둔근 킥백 전용 머신을 이용하는 운동입니다. 좌우를 구분하고 머신 표시 중량을 기록합니다.',
      aliases: ['글루트 킥백 머신', '힙 킥백 머신', '머신 힙 킥백'],
    ),
    CommonCatalogExercise(
      name: 'Single-Arm Landmine Press',
      koreanName: '원암 랜드마인 프레스',
      equipment: 'barbell',
      primaryMuscles: 'shoulders',
      secondaryMuscles: 'chest, triceps',
      force: 'push',
      mechanic: 'compound',
      instructions: '한쪽 끝이 고정된 바벨을 한 손으로 미는 운동입니다. 기록하는 중량의 기준을 일정하게 유지합니다.',
      aliases: ['한팔 랜드마인 프레스', '싱글암 랜드마인 프레스'],
    ),
    CommonCatalogExercise(
      name: 'Bodyweight Reverse Lunge',
      koreanName: '맨몸 리버스 런지',
      equipment: 'none',
      primaryMuscles: 'quadriceps',
      secondaryMuscles: 'glutes, hamstrings',
      force: 'push',
      mechanic: 'compound',
      instructions: '뒤로 발을 내딛는 맨몸 런지입니다. 추가 중량 없이 좌우 반복수를 기록합니다.',
      aliases: ['맨몸 백 런지', '맨몸 뒤로 런지'],
    ),
    CommonCatalogExercise(
      name: 'Bodyweight Step-Up',
      koreanName: '맨몸 스텝업',
      equipment: 'other',
      primaryMuscles: 'quadriceps',
      secondaryMuscles: 'glutes, hamstrings',
      force: 'push',
      mechanic: 'compound',
      instructions: '발판 위로 올라서는 맨몸 운동입니다. 발판 높이와 좌우 반복수를 함께 기록할 수 있습니다.',
      aliases: ['맨몸 스텝 업', '맨몸 박스 스텝업'],
    ),
    CommonCatalogExercise(
      name: 'Walking',
      koreanName: '걷기',
      category: 'cardio',
      equipment: 'none',
      instructions: '장소나 기구를 지정하지 않은 걷기입니다. 시간과 필요하면 거리도 기록합니다.',
      aliases: ['산책', '야외 걷기', '일반 걷기'],
    ),
    CommonCatalogExercise(
      name: 'Running',
      koreanName: '러닝',
      category: 'cardio',
      equipment: 'none',
      instructions: '러닝머신이나 트레일을 지정하지 않은 달리기입니다. 시간과 필요하면 거리도 기록합니다.',
      aliases: ['달리기', '런닝', '야외 러닝', '실외 러닝', 'GPS', '조깅'],
    ),
    CommonCatalogExercise(
      name: 'Swimming',
      koreanName: '수영',
      category: 'cardio',
      equipment: 'other',
      instructions: '수영 시간과 필요하면 거리·영법을 함께 기록합니다.',
      aliases: ['수영 운동', 'swim'],
    ),
    CommonCatalogExercise(
      name: 'Hiking',
      koreanName: '등산',
      category: 'cardio',
      equipment: 'none',
      instructions: '등산이나 하이킹의 활동 시간을 기록합니다. 필요하면 거리·고도도 메모합니다.',
      aliases: ['하이킹', '트레킹', '산행'],
    ),
    CommonCatalogExercise(
      name: 'Air Resistance Bike',
      koreanName: '에어바이크',
      category: 'cardio',
      equipment: 'machine',
      instructions: '공기 저항 방식의 실내 자전거입니다. 복근 운동인 바이시클 크런치와 별도로 시간을 기록합니다.',
      aliases: ['에어 바이크', '어썰트 바이크', '어썰트바이크', 'air bike', 'assault bike'],
    ),
    CommonCatalogExercise(
      name: 'Ski Ergometer',
      koreanName: '스키 에르고미터',
      category: 'cardio',
      equipment: 'machine',
      instructions: '스키 동작을 수행하는 에르고미터입니다. 운동 시간과 필요하면 머신의 거리도 기록합니다.',
      aliases: ['스키에르그', '스키 에르그', '스키에르', 'skierg', 'ski erg'],
    ),
  ];

  /// One alias can intentionally belong to multiple variants. Search returns
  /// candidates; future calendar matching must also resolve equipment/context.
  static const aliases = <String, List<String>>{
    'Barbell Squat': ['스쿼트', '바벨 스쿼트', '백스쿼트', 'back squat'],
    'Barbell Bench Press - Medium Grip': [
      '벤치',
      '벤치프레스',
      '플랫 벤치 프레스',
      '바벨 벤치',
      'bench press'
    ],
    'Barbell Deadlift': ['데드', '컨벤셔널 데드리프트', '데드리프트', 'deadlift'],
    'Romanian Deadlift': ['RDL', '루마니안', '루마니안 데드리프트', '루마데'],
    'Sumo Deadlift': ['스모 데드리프트', '스모데드'],
    'Front Barbell Squat': ['프론트 스쿼트', '프론트스쿼트'],
    'Goblet Squat': ['고블릿', '고블릿 스쿼트', '가블릿 스쿼트'],
    'Standing Military Press': ['OHP', '오버헤드 프레스', '밀리터리 프레스', '스탠딩 바벨 프레스'],
    'Dumbbell Shoulder Press': ['덤벨 숄더프레스', '덤벨 어깨 프레스'],
    'Incline Dumbbell Press': ['인클라인 덤벨 프레스', '인클 덤벨 프레스'],
    'Barbell Incline Bench Press - Medium Grip': ['인클라인 벤치', '인클라인 벤치프레스'],
    'Side Lateral Raise': ['사레레', '사이드 레터럴 레이즈', '레터럴 레이즈', '덤벨 레터럴 레이즈'],
    'Split Squat with Dumbbells': [
      '불가리안 스플릿 스쿼트',
      '불스스',
      '불가리안 덤벨 스쿼트',
      'bulgarian split squat'
    ],
    'Lying Leg Curls': ['라잉 레그컬', '레그 컬', '레그컬'],
    'Seated Leg Curl': ['시티드 레그컬', '시티드 레그 컬', '레그 컬', '레그컬'],
    'Leg Extensions': ['레그 익스텐션', '레그익스텐션'],
    'Leg Press': ['레그 프레스', '레그프레스'],
    'Hack Squat': ['핵 스쿼트', '핵스쿼트', '핵 스쿼트 머신'],
    'Machine Bench Press': ['체스트 프레스 머신', '머신 체스트 프레스', '머신 벤치프레스'],
    'Butterfly': ['펙덱 플라이', '펙 덱 플라이', '펙덱', '버터플라이 머신'],
    'Reverse Machine Flyes': ['리버스 펙덱', '리버스 펙덱 플라이', '머신 리어 델트 플라이'],
    'Leverage Iso Row': ['머신 로우', '시티드 로우 머신', '아이소 로우'],
    'Seated Cable Rows': ['시티드 로우', '시티드 케이블 로우', '케이블 시티드 로우'],
    'Wide-Grip Lat Pulldown': ['랫풀다운', '랫 풀다운', '렛풀다운', '와이드 랫풀다운'],
    'Close-Grip Front Lat Pulldown': ['클로즈 그립 랫풀다운', '좁은 그립 랫풀다운'],
    'Pullups': ['풀업', '턱걸이', 'pull up', 'pull-up'],
    'Chin-Up': ['친업', '친 업', 'chin up'],
    'Bent Over Barbell Row': ['바벨 로우', '바벨로우', '벤트오버 로우', '벤트오버 바벨로우'],
    'One-Arm Dumbbell Row': ['원암 덤벨로우', '원암 덤벨 로우', '한팔 덤벨 로우'],
    'Face Pull': ['페이스풀', '페이스 풀'],
    'Hammer Curls': ['해머컬', '해머 컬', '덤벨 해머 컬'],
    'Triceps Pushdown': ['트라이셉스 푸시다운', '케이블 푸시다운', '삼두 푸시다운'],
    'Hanging Leg Raise': ['행잉 레그레이즈', '행잉 레그 레이즈'],
    'Side Bridge': ['사이드 플랭크', '사이드플랭크'],
    'Barbell Hip Thrust': ['힙 쓰러스트', '힙쓰러스트', '힙스러스트', '바벨 힙쓰러스트'],
    'Thigh Abductor': ['힙 어브덕션', '힙어브덕션', '아웃타이', '외전 머신'],
    'Thigh Adductor': ['힙 어덕션', '힙어덕션', '이너타이', '내전 머신'],
    'Hyperextensions (Back Extensions)': ['백 익스텐션', '백익스텐션', '하이퍼 익스텐션'],
    'Walking, Treadmill': ['런닝머신 걷기', '러닝머신 걷기', '트레드밀 걷기'],
    'Running, Treadmill': ['런닝머신 달리기', '러닝머신 러닝', '트레드밀 러닝', '트레드 밀'],
    'Bicycling, Stationary': ['실내 자전거', '실내 사이클', '사이클 머신', '싸이클'],
    'Bicycling': ['자전거', '야외 자전거', '자전거 타기'],
    'Rowing, Stationary': ['로잉머신', '로잉 머신', '로잉', '로워'],
    'Stairmaster': ['천국의 계단', '스텝밀', '계단 머신', '스테어마스터'],
    'Elliptical Trainer': ['일립티컬', '엘립티컬', '크로스 트레이너'],
    'Rope Jumping': ['줄넘기', '점프 로프'],
  };

  static final _byName = {for (final item in additions) item.name: item};

  static String? koreanNameFor(String name) => _byName[name]?.koreanName;

  static Iterable<String> aliasesFor(String name) sync* {
    yield* aliases[name] ?? const <String>[];
    yield* _byName[name]?.aliases ?? const <String>[];
  }
}

class CommonCatalogExercise {
  const CommonCatalogExercise({
    required this.name,
    required this.koreanName,
    required this.equipment,
    required this.instructions,
    this.category = 'strength',
    this.primaryMuscles = '',
    this.secondaryMuscles = '',
    this.force = '',
    this.mechanic = 'isolation',
    this.aliases = const [],
  });

  final String name, koreanName, category, equipment, instructions;
  final String primaryMuscles, secondaryMuscles, force, mechanic;
  final List<String> aliases;
  bool get isCardio => category == 'cardio';

  Map<String, dynamic> toDbRow() => {
        'name': name,
        'equipment': equipment,
        'instructions': instructions,
        'level': 'beginner',
        if (!isCardio) ...{
          'category': category,
          'primary_muscles': primaryMuscles,
          'secondary_muscles': secondaryMuscles,
          'force_type': force,
          'mechanic': mechanic,
        },
      };
}
