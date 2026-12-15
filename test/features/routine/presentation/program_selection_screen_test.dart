import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/domain/models/user_profile.dart';
import 'package:gains_and_guide/core/domain/repositories/workout_history_repository.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/routine/application/workout_service.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/routine/presentation/program_selection_screen.dart';

import '../../../mocks/fake_deload_service.dart';
import '../../../mocks/fake_workout_service.dart';

class _ProgramNotifier extends WorkoutNotifier {
  _ProgramNotifier()
      : super(FakeWorkoutService(), FakeDeloadService(),
            const TokenUserIdentity('program-test'));

  bool settling = false;
  bool unfinished = false;
  int applied = 0;
  Map<int, List<Exercise>>? appliedPlan;
  @override
  bool get isSettling => settling;

  @override
  bool get hasUnfinishedRecordedSets => unfinished;

  @override
  Future<void> applyWeeklyProgram(
      Map<int, List<Exercise>> weeklyRoutine) async {
    applied++;
    appliedPlan = weeklyRoutine;
  }
}

class _HistoryRepository implements WorkoutHistoryRepository {
  int loads = 0;
  Future<List<Map<String, dynamic>>> Function() respond = () async => [];

  @override
  Future<List<Map<String, dynamic>>> getAllHistory() {
    loads++;
    return respond();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected history call: ${invocation.memberName}');
}

class _CommitService extends FakeWorkoutService {
  final checkedUsers = <String>[];
  final checkedDates = <String>[];
  Future<bool> Function()? respond;

  @override
  Future<bool> hasCommittedWorkoutOnDate(String userId, String date) {
    checkedUsers.add(userId);
    checkedDates.add(date);
    return respond?.call() ?? super.hasCommittedWorkoutOnDate(userId, date);
  }
}

final _programAccountProvider =
    StateProvider((_) => const TokenUserIdentity('account-a'));
final _programFrequencyProvider = StateProvider<WeeklyFrequency?>((_) => null);

Future<ProviderContainer> _pumpProgram(
    WidgetTester tester, _ProgramNotifier notifier, _CommitService service,
    {_HistoryRepository? history,
    String userId = 'account-a',
    UserProfile? profile}) async {
  await notifier.ready;
  final container = ProviderContainer(overrides: [
    userIdentityProvider
        .overrideWith((ref) => ref.watch(_programAccountProvider)),
    workoutProvider.overrideWith((_) => notifier),
    workoutServiceProvider.overrideWithValue(service),
    onboardingProfileProvider.overrideWith((ref) async {
      final frequency = ref.watch(_programFrequencyProvider);
      return frequency == null ? profile : profile?.copyWith(frequency: frequency);
    }),
    workoutHistoryRepositoryProvider
        .overrideWithValue(history ?? _HistoryRepository()),
  ]);
  addTearDown(container.dispose);
  container.read(_programAccountProvider.notifier).state =
      TokenUserIdentity(userId);
  await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: ProgramSelectionScreen())));
  await tester.pumpAndSettle();
  return container;
}

Future<void> _startFirstProgram(WidgetTester tester) async {
  final button = find.text('요일별 자동 모드 시작').first;
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump();
}

void main() {
  testWidgets('주 2일 맨몸 사용자는 걷기와 맨몸 프로그램을 우선 볼 수 있다', (tester) async {
    final notifier = _ProgramNotifier();
    await _pumpProgram(tester, notifier, _CommitService(),
        profile: UserProfile(
          goal: TrainingGoal.fatLoss,
          level: TrainingLevel.beginner,
          frequency: WeeklyFrequency.low,
          equipment: const {EquipmentType.bodyweight},
          createdAt: DateTime(2026),
        ));
    expect(find.text('내 운동 설정에 맞는 추천'), findsOneWidget);
    expect(find.text('걷기 체력 2일'), findsOneWidget);
    await _startFirstProgram(tester);
    await tester.pumpAndSettle();
    expect(notifier.appliedPlan!.keys, [DateTime.tuesday, DateTime.friday]);
    expect(
        notifier.appliedPlan!.values
            .expand((day) => day)
            .every((exercise) => exercise.isCardio),
        isTrue);
    final list = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('맨몸 전신 2일'), 220,
        scrollable: list);
    expect(find.text('맨몸 전신 2일'), findsOneWidget);
  });

  testWidgets('주 3~4일 중급 근육량 목표에서는 덤벨 상·하체를 먼저 적용할 수 있다', (tester) async {
    final notifier = _ProgramNotifier();
    await _pumpProgram(tester, notifier, _CommitService(),
        profile: UserProfile(
          goal: TrainingGoal.hypertrophy,
          level: TrainingLevel.intermediate,
          frequency: WeeklyFrequency.moderate,
          equipment: const {EquipmentType.freeWeight},
          createdAt: DateTime(2026),
        ));
    expect(find.text('덤벨 상·하체 4일'), findsOneWidget);
    await _startFirstProgram(tester);
    await tester.pumpAndSettle();
    expect(notifier.appliedPlan!.keys, [
      DateTime.monday,
      DateTime.tuesday,
      DateTime.thursday,
      DateTime.friday
    ]);
    expect(notifier.appliedPlan![DateTime.monday]!.first.name, '덤벨 플로어 프레스');
  });

  testWidgets('기구와 목표가 같아도 선택한 운동 일수에 따라 첫 추천이 바뀐다', (tester) async {
    final notifier = _ProgramNotifier();
    final container = await _pumpProgram(tester, notifier, _CommitService(),
        profile: UserProfile(
          goal: TrainingGoal.fatLoss,
          level: TrainingLevel.intermediate,
          frequency: WeeklyFrequency.low,
          equipment: const {EquipmentType.freeWeight},
          createdAt: DateTime(2026),
        ));
    await _startFirstProgram(tester);
    await tester.pumpAndSettle();
    expect(notifier.appliedPlan!.keys, [DateTime.tuesday, DateTime.friday]);

    container.read(_programFrequencyProvider.notifier).state =
        WeeklyFrequency.moderate;
    await tester.pumpAndSettle();
    await _startFirstProgram(tester);
    await tester.pumpAndSettle();
    expect(notifier.appliedPlan!.keys,
        [DateTime.monday, DateTime.wednesday, DateTime.friday]);
    final walking = find.byKey(const ValueKey('program_foundation_walking'));
    await tester.scrollUntilVisible(walking, 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.descendant(of: walking, matching: find.text('운동 일수가 적은 대안')),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'narrow program preview shows sessions and progression without next-session fatigue prescriptions',
      (tester) async {
    tester.view.physicalSize = const Size(320, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const ProviderScope(
        child: MaterialApp(home: ProgramSelectionScreen())));
    expect(find.text('체중관리 · 웨이트와 걷기'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('preview_beginner_diet')));
    await tester.pumpAndSettle();
    expect(find.text('월요일'), findsOneWidget);
    expect(find.textContaining('고블릿 스쿼트 · 2세트 × 10회'), findsWidgets);
    expect(find.textContaining('원전 주4회 상하체를 주3회 전신으로 줄인 재구성'), findsOneWidget);
    expect(find.textContaining('이번 회차만 디로드를 선택해'), findsOneWidget);
    expect(find.textContaining('다음 회차 수동 조절'), findsNothing);
    expect(find.textContaining('안정 (<40)'), findsNothing);
    expect(find.textContaining('가벼운 피로 (40–64)'), findsNothing);
    expect(find.textContaining('높은 피로 반복'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('운동 정산 중에는 프로그램 조회나 적용 없이 안내한다', (tester) async {
    final notifier = _ProgramNotifier()..settling = true;
    final service = _CommitService();
    await _pumpProgram(tester, notifier, service);
    await _startFirstProgram(tester);
    await tester.pumpAndSettle();
    expect(service.checkedUsers, isEmpty);
    expect(notifier.applied, 0);
    expect(find.text('운동 기록을 저장하고 있어요. 잠시 후 다시 선택해 주세요.'), findsOneWidget);
  });

  testWidgets('진행 중인 세트 기록을 지우는 프로그램 변경을 막는다', (tester) async {
    final notifier = _ProgramNotifier()..unfinished = true;
    await _pumpProgram(tester, notifier, _CommitService());
    await _startFirstProgram(tester);
    await tester.pumpAndSettle();
    expect(notifier.appliedPlan, isNull);
    expect(find.text('기록 중인 운동을 마친 후 프로그램을 선택해 주세요.'), findsOneWidget);
  });

  testWidgets('조회 중 정산이 시작되면 프로그램 적용을 막고 정산 후 재시도할 수 있다', (tester) async {
    final notifier = _ProgramNotifier();
    final pending = Completer<bool>();
    final service = _CommitService()..respond = () => pending.future;
    await _pumpProgram(tester, notifier, service);
    await _startFirstProgram(tester);
    expect(service.checkedUsers, ['account-a']);
    notifier.settling = true;
    pending.complete(false);
    await tester.pumpAndSettle();
    expect(notifier.applied, 0);
    expect(find.text('운동 기록을 저장하고 있어요. 잠시 후 다시 선택해 주세요.'), findsOneWidget);
    notifier.settling = false;
    service.respond = () async => false;
    await _startFirstProgram(tester);
    await tester.pumpAndSettle();
    expect(notifier.applied, 1);
  });

  testWidgets('현재 계정이 오늘 유산소만 완료했어도 새 프로그램 적용을 막는다', (tester) async {
    final notifier = _ProgramNotifier();
    final today = DateTime.now().toString().split(' ')[0];
    final service = _CommitService()
      ..committedDates.add('account-a/$today')
      ..savedCardioRows.add({
        'user_id': 'account-a',
        'date': today,
        'cardio_name': '걷기',
        'duration_minutes': 20,
      });
    final globalStrength = _HistoryRepository();
    await _pumpProgram(tester, notifier, service, history: globalStrength);
    await _startFirstProgram(tester);
    await tester.pumpAndSettle();
    expect(service.checkedUsers, ['account-a']);
    expect(service.checkedDates, [today]);
    expect(globalStrength.loads, 0);
    expect(notifier.applied, 0);
    expect(find.text('운동 완료'), findsOneWidget);
  });

  testWidgets('다른 계정의 오늘 근력 기록이 있어도 본인 완료 기록이 없으면 프로그램을 적용한다', (tester) async {
    final notifier = _ProgramNotifier();
    final today = DateTime.now().toString().split(' ')[0];
    final service = _CommitService()..committedDates.add('account-a/$today');
    final globalStrength = _HistoryRepository()
      ..respond = () async => [
            {'date': today, 'name': '스쿼트', 'weight': 60, 'reps': 5}
          ];
    await _pumpProgram(tester, notifier, service,
        history: globalStrength, userId: 'account-b');
    await _startFirstProgram(tester);
    await tester.pumpAndSettle();
    expect(service.checkedUsers, ['account-b']);
    expect(globalStrength.loads, 0);
    expect(notifier.applied, 1);
    expect(find.text('운동 완료'), findsNothing);
  });

  testWidgets('오늘 완료 여부 조회 중 계정이 바뀌면 이전 응답으로 프로그램을 적용하지 않는다', (tester) async {
    final notifier = _ProgramNotifier();
    final pending = Completer<bool>();
    final service = _CommitService()..respond = () => pending.future;
    final container = await _pumpProgram(tester, notifier, service);
    await _startFirstProgram(tester);
    container.read(_programAccountProvider.notifier).state =
        const TokenUserIdentity('account-b');
    pending.complete(false);
    await tester.pumpAndSettle();
    expect(service.checkedUsers, ['account-a']);
    expect(notifier.applied, 0);
    expect(find.textContaining('요일별 자동 루틴이 설정되었습니다'), findsNothing);
  });
}
