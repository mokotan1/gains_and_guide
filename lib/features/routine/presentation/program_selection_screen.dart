import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/repository_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/workout_provider.dart';
import '../application/workout_service.dart';
import '../domain/exercise.dart';
import '../domain/beginner_program_catalog.dart';
import '../domain/program_recommendations.dart';
import 'routine_list_screen.dart';

class ProgramSelectionScreen extends ConsumerWidget {
  const ProgramSelectionScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(onboardingProfileProvider).asData?.value;
    final List<WeeklyProgram> programs = [
      ...beginnerPrograms(),
      ...additionalWeeklyPrograms(),
      WeeklyProgram(
        id: 'stronglifts',
        title: 'Stronglifts 5x5 (Master Custom)',
        level: '초중급 스트렝스',
        description: 'A/B 코스가 자동 교대됩니다. 중량은 운동 기록에서 자동 반영됩니다.',
        weeklyExercises: {
          1: [
            // 월 (Workout A)
            Exercise.initial(
                id: 's1_a', name: '백 스쿼트', sets: 5, reps: 5, weight: 0),
            Exercise.initial(
                id: 's2_a', name: '플랫 벤치 프레스', sets: 5, reps: 5, weight: 0),
            Exercise.initial(
                id: 's3_a', name: '펜들레이 로우', sets: 5, reps: 5, weight: 0),
          ],
          3: [
            // 수 (Workout B)
            Exercise.initial(
                id: 's1_b', name: '백 스쿼트', sets: 5, reps: 5, weight: 0),
            Exercise.initial(
                id: 's4_b',
                name: '오버헤드 프레스 (OHP)',
                sets: 5,
                reps: 5,
                weight: 0),
            Exercise.initial(
                id: 's5_b', name: '컨벤셔널 데드리프트', sets: 1, reps: 5, weight: 0),
          ],
          5: [
            // 금 (Workout A 다시)
            Exercise.initial(
                id: 's1_c', name: '백 스쿼트', sets: 5, reps: 5, weight: 0),
            Exercise.initial(
                id: 's2_c', name: '플랫 벤치 프레스', sets: 5, reps: 5, weight: 0),
            Exercise.initial(
                id: 's3_c', name: '펜들레이 로우', sets: 5, reps: 5, weight: 0),
          ],
        },
        icon: Icons.fitness_center,
        color: Colors.red,
      ),
      WeeklyProgram(
        id: 'push_pull_legs',
        title: 'PPL 3분할 (월~토)',
        level: '고급자',
        description: '월/목(Push), 화/금(Pull), 수/토(Legs) 순서로 자동으로 루틴이 바뀝니다.',
        weeklyExercises: {
          1: [
            Exercise.initial(
                id: 'p1_d1', name: '벤치프레스', sets: 4, reps: 10, weight: 60),
            Exercise.initial(
                id: 'p2_d1', name: '숄더프레스', sets: 3, reps: 10, weight: 30)
          ],
          4: [
            Exercise.initial(
                id: 'p1_d4', name: '벤치프레스', sets: 4, reps: 10, weight: 60),
            Exercise.initial(
                id: 'p2_d4', name: '숄더프레스', sets: 3, reps: 10, weight: 30)
          ],
          2: [
            Exercise.initial(
                id: 'l1_d2', name: '데드리프트', sets: 3, reps: 8, weight: 100),
            Exercise.initial(
                id: 'l2_d2', name: '풀업', sets: 3, reps: 10, weight: 0)
          ],
          5: [
            Exercise.initial(
                id: 'l1_d5', name: '데드리프트', sets: 3, reps: 8, weight: 100),
            Exercise.initial(
                id: 'l2_d5', name: '풀업', sets: 3, reps: 10, weight: 0)
          ],
          3: [
            Exercise.initial(
                id: 'h1_d3', name: '스쿼트', sets: 4, reps: 8, weight: 80),
            Exercise.initial(
                id: 'h2_d3', name: '레그프레스', sets: 3, reps: 12, weight: 120)
          ],
          6: [
            Exercise.initial(
                id: 'h1_d6', name: '스쿼트', sets: 4, reps: 8, weight: 80),
            Exercise.initial(
                id: 'h2_d6', name: '레그프레스', sets: 3, reps: 12, weight: 120)
          ],
        },
        icon: Icons.repeat,
        color: Colors.purple,
      ),
      WeeklyProgram(
        id: 'daily_cardio',
        title: '다이어트 유산소 루틴 (매일)',
        level: '체지방 연소',
        description: '매일 실내 사이클과 런닝머신을 병행하여 체지방을 효과적으로 태웁니다.',
        weeklyExercises: {
          1: [
            Exercise.initial(
                id: 'c1_d1', name: '실내 사이클', sets: 1, reps: 30, weight: 0),
            Exercise.initial(
                id: 't1_d1', name: '런닝머신', sets: 1, reps: 20, weight: 0)
          ],
          2: [
            Exercise.initial(
                id: 'c1_d2', name: '실내 사이클', sets: 1, reps: 30, weight: 0),
            Exercise.initial(
                id: 't1_d2', name: '런닝머신', sets: 1, reps: 20, weight: 0)
          ],
          3: [
            Exercise.initial(
                id: 'c1_d3', name: '실내 사이클', sets: 1, reps: 30, weight: 0),
            Exercise.initial(
                id: 't1_d3', name: '런닝머신', sets: 1, reps: 20, weight: 0)
          ],
          4: [
            Exercise.initial(
                id: 'c1_d4', name: '실내 사이클', sets: 1, reps: 30, weight: 0),
            Exercise.initial(
                id: 't1_d4', name: '런닝머신', sets: 1, reps: 20, weight: 0)
          ],
          5: [
            Exercise.initial(
                id: 'c1_d5', name: '실내 사이클', sets: 1, reps: 30, weight: 0),
            Exercise.initial(
                id: 't1_d5', name: '런닝머신', sets: 1, reps: 20, weight: 0)
          ],
          6: [
            Exercise.initial(
                id: 'c1_d6', name: '실내 사이클', sets: 1, reps: 30, weight: 0),
            Exercise.initial(
                id: 't1_d6', name: '런닝머신', sets: 1, reps: 20, weight: 0)
          ],
          7: [
            Exercise.initial(
                id: 'c1_d7', name: '실내 사이클', sets: 1, reps: 30, weight: 0),
            Exercise.initial(
                id: 't1_d7', name: '런닝머신', sets: 1, reps: 20, weight: 0)
          ],
        },
        icon: Icons.directions_run,
        color: Colors.orange,
      ),
    ];
    final recommended = profile == null
        ? <WeeklyProgram>[]
        : recommendWeeklyPrograms(programs, profile);
    final otherPrograms =
        programs.where((program) => !recommended.contains(program));

    return Scaffold(
      backgroundColor: const Color(0xFFF3F4F6),
      appBar: AppBar(
        title: const Text('요일별 프로그램',
            style: TextStyle(color: Colors.black, fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        elevation: 0,
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const RoutineListScreen()),
            ),
            icon: const Icon(Icons.list, color: AppTheme.primaryBlue),
            label: const Text('나의 루틴',
                style: TextStyle(
                    color: AppTheme.primaryBlue, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (profile != null && recommended.isNotEmpty) ...[
            Semantics(
              header: true,
              child: Text('내 운동 설정에 맞는 추천',
                  style: Theme.of(context).textTheme.titleLarge),
            ),
            const SizedBox(height: 6),
            Text(
                '${profile.goal.label} · ${profile.level.label} · ${profile.frequency.label}'),
            const SizedBox(height: 12),
            for (final program in recommended)
              _buildProgramCard(context, ref, program, recommended: true),
            const SizedBox(height: 6),
            Semantics(
              header: true,
              child: Text('다른 프로그램',
                  style: Theme.of(context).textTheme.titleLarge),
            ),
            const SizedBox(height: 12),
          ],
          for (final program in otherPrograms)
            _buildProgramCard(context, ref, program),
        ],
      ),
    );
  }

  Widget _buildProgramCard(
      BuildContext context, WidgetRef ref, WeeklyProgram program,
      {bool recommended = false}) {
    final requirements = programRequirements(program);
    return Container(
      key: ValueKey('program_${program.id}'),
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: recommended
            ? Border.all(color: AppTheme.primaryBlue.withValues(alpha: .35))
            : null,
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10)
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: program.color.withValues(alpha: 0.1),
              borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16), topRight: Radius.circular(16)),
            ),
            child: Row(
              children: [
                Icon(program.icon, color: program.color, size: 30),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        '${program.level} · 주 ${program.weeklyExercises.length}회',
                        style: TextStyle(
                            color: program.color,
                            fontWeight: FontWeight.bold,
                            fontSize: 12)),
                    Text(program.title,
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                  ],
                )),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(program.description,
                    style: const TextStyle(color: Colors.grey, fontSize: 14)),
                if (requirements != null) ...[
                  const SizedBox(height: 8),
                  Text('필요한 기구 · ${requirements.gear}',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
                if (program.sourceTitle != null) ...[
                  const SizedBox(height: 8),
                  Text('원전: ${program.sourceTitle} · 앱 입문용 재구성',
                      style: const TextStyle(fontSize: 12)),
                  SelectableText(program.sourceUrl!,
                      style: const TextStyle(fontSize: 11)),
                ],
                if (program.progression.isNotEmpty) ...[
                  ExpansionTile(
                    key: ValueKey('preview_${program.id}'),
                    tilePadding: EdgeInsets.zero,
                    title: const Text('요일별 구성과 진행 안내'),
                    children: [
                      for (final day in program.weeklyExercises.entries)
                        ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text('${[
                              '월',
                              '화',
                              '수',
                              '목',
                              '금',
                              '토',
                              '일'
                            ][day.key - 1]}요일'),
                            subtitle: Text(day.value
                                .map((e) => e.isCardio
                                    ? '${e.name} · ${e.reps}분'
                                    : '${e.name} · ${e.sets}세트 × ${e.reps}회')
                                .join('\n'))),
                      Text(program.progression),
                      const SizedBox(height: 8),
                      const Text(
                          '이번 회차만 디로드를 선택해 중량·맨몸 횟수·유산소 시간을 기존의 약 60%로 줄일 수 있습니다.'),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () async {
                      if (_blockDuringSettlement(context, ref)) return;
                      final userId = ref.read(userIdentityProvider).userId;
                      final today = DateTime.now().toString().split(' ')[0];
                      final didWorkoutToday = await ref
                          .read(workoutServiceProvider)
                          .hasCommittedWorkoutOnDate(userId, today);

                      if (!context.mounted) return;
                      if (ref.read(userIdentityProvider).userId != userId) {
                        return;
                      }
                      if (_blockDuringSettlement(context, ref)) return;
                      if (didWorkoutToday) {
                        showDialog(
                          context: context,
                          builder: (context) => AlertDialog(
                            title: const Text('운동 완료'),
                            content: const Text(
                                '오늘은 이미 운동을 완료하셨습니다. 내일 다시 시도해 주세요!'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(context),
                                child: const Text('확인'),
                              ),
                            ],
                          ),
                        );
                        return;
                      }

                      try {
                        if (_blockDuringSettlement(context, ref)) return;
                        final workout = ref.read(workoutProvider.notifier);
                        if (workout.hasUnfinishedRecordedSets) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('기록 중인 운동을 마친 후 프로그램을 선택해 주세요.'),
                            ),
                          );
                          return;
                        }
                        await workout
                            .applyWeeklyProgram(program.weeklyExercises);
                      } catch (_) {
                        if (!context.mounted) return;
                        if (ref.read(userIdentityProvider).userId != userId) {
                          return;
                        }
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content:
                                    Text("프로그램을 저장하지 못했습니다. 다시 시도해 주세요.")));
                        return;
                      }
                      if (context.mounted &&
                          ref.read(userIdentityProvider).userId == userId) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                              content:
                                  Text('${program.title} 요일별 자동 루틴이 설정되었습니다!'),
                              backgroundColor: program.color),
                        );
                      }
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: program.color,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    child: const Text('요일별 자동 모드 시작',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _blockDuringSettlement(BuildContext context, WidgetRef ref) {
    if (!ref.read(workoutProvider.notifier).isSettling) return false;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('운동 기록을 저장하고 있어요. 잠시 후 다시 선택해 주세요.')),
    );
    return true;
  }
}
