import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/domain/health/workout_timing.dart';
import '../../../core/providers/repository_providers.dart';
import '../../../core/workout_provider.dart';
import '../../routine/domain/exercise.dart';
import '../../nutrition/application/nutrition_providers.dart';
import '../../weekly_report/application/workout_progress_providers.dart';
import '../../workout_review/application/session_review_providers.dart';
import '../domain/run_record.dart';
import '../data/run_store.dart';
import 'indoor_screen.dart';
import 'outdoor_screen.dart';

extension RunDisplay on RunKind {
  String get hint => switch (this) {
        RunKind.treadmill => '시간 · 속도 · 경사',
        RunKind.outdoor => 'GPS 경로 · 거리 · 페이스',
        RunKind.cycle => '시간 · 저항 · RPM · 출력',
        RunKind.elliptical => '시간 · 저항 · 경사',
        RunKind.stairs => '시간 · 레벨 · 층수',
        RunKind.rowing => '시간 · 거리 · 500m 페이스',
        RunKind.other => '시간 · 레벨',
      };
  IconData get icon => switch (this) {
        RunKind.outdoor => Icons.route_outlined,
        RunKind.treadmill => Icons.directions_run,
        RunKind.cycle => Icons.directions_bike,
        RunKind.stairs => Icons.stairs_outlined,
        RunKind.rowing => Icons.rowing,
        RunKind.elliptical => Icons.directions_walk,
        RunKind.other => Icons.timer_outlined
      };
}

final previousRunProvider =
    FutureProvider.autoDispose.family<RunRecord?, RunKind>((ref, kind) async {
  final owner = ref.watch(userIdentityProvider).userId;
  ref.watch(sessionReviewRevisionProvider);
  return RunStore(await DatabaseHelper.instance.database, owner).previous(kind);
});
String _owner(WidgetRef ref) => ref.read(userIdentityProvider).userId;
String _prefix(String owner) => '${base64Url.encode(utf8.encode(owner))}:';
void _notice(BuildContext context, String text) {
  if (context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }
}

Future<RunRecord?> openIndoor(BuildContext context, WidgetRef ref, RunKind kind,
    {bool planOnly = false, RunRecord? plan, double? weightKg}) async {
  final user = _owner(ref);
  RunRecord? previous;
  try {
    previous = await ref.read(previousRunProvider(kind).future);
  } on Exception {
    // Optional history must not prevent entry on a fresh or unavailable store.
  }
  if (!context.mounted || user != _owner(ref)) return null;
  final result = await Navigator.of(context).push<RunRecord>(MaterialPageRoute(
      builder: (_) => IndoorScreen(
          kind: kind,
          previous: previous,
          plan: plan,
          planOnly: planOnly,
          weightKg: weightKg)));
  return context.mounted && user == _owner(ref) ? result : null;
}

Future<void> recordRun(BuildContext context, WidgetRef ref, RunKind kind,
    {Exercise? exercise, int set = 0}) async {
  final owner = _owner(ref);
  final session = ref.read(workoutProvider.notifier);
  final date = session.sessionDate;
  final prefix = _prefix(owner);
  bool valid() =>
      context.mounted &&
      owner == _owner(ref) &&
      session == ref.read(workoutProvider.notifier);
  try {
    final now = DateTime.now();
    final day = nutritionDateKey(now);
    final key = exercise == null
        ? 'solo'
        : jsonEncode([session.workoutId, exercise.id, set]);
    final scope = '$prefix${base64Url.encode(utf8.encode(key))}:';
    var id = '$scope${const Uuid().v4()}';
    if (kind == RunKind.outdoor) {
      final pending = await OutdoorScreen.pendingId();
      if (!context.mounted || !valid()) return;
      if (pending != null) {
        if (!pending.startsWith(prefix)) {
          _notice(context, '다른 계정에서 진행한 러닝이 남아 있어요. 해당 계정에서 먼저 마쳐 주세요.');
          return;
        }
        if (!pending.startsWith(scope) && exercise != null) {
          _notice(context, '진행 중인 러닝이 있어요. 오늘 화면에서 이어서 기록해 주세요.');
          return;
        }
        id = pending;
      }
    }
    double? kg;
    try {
      kg = (await ref.read(diaryWeightProvider(day).future))?.kg;
    } on Exception {
      // Weight is optional.
    }
    if (!valid()) return;
    if (!context.mounted) return;
    final result = await (kind == RunKind.outdoor
        ? Navigator.of(context).push<RunRecord>(MaterialPageRoute(
            builder: (_) => OutdoorScreen(id: id, weightKg: kg)))
        : openIndoor(context, ref, kind,
            weightKg: kg,
            plan: exercise == null
                ? null
                : exercise.runPlans[set] ??
                    RunRecord(kind: kind, segments: [
                      RunSegment(seconds: exercise.setReps[set] * 60)
                    ])));
    if (result == null || !context.mounted || !valid()) return;
    final run = result.identified(id, kg);
    if (exercise == null) {
      final db = await DatabaseHelper.instance.database;
      if (!context.mounted || !valid()) return;
      await RunStore(db, owner)
          .save(run, nutritionDateKey(run.startedAt ?? now));
      if (valid()) {
        ref.invalidate(weeklyWorkoutDaysProvider);
        ref.read(nutritionRevisionProvider.notifier).state++;
        ref.read(sessionReviewRevisionProvider.notifier).state++;
      }
    } else {
      final index =
          ref.read(workoutProvider).indexWhere((e) => identical(e, exercise));
      if (index < 0 ||
          !session.canRecordSets ||
          date != session.sessionDate ||
          exercise.setStatus[set]) {
        _notice(context, '운동 상태가 변경됐어요. 해당 세트를 다시 열어 주세요.');
        return;
      }
      final start = run.startedAt, end = run.endedAt;
      await session.recordCardioSet(index, set, (run.seconds / 60).ceil(),
          rpe: run.rpe,
          run: run,
          interval: start != null && end != null && end.isAfter(start)
              ? WorkoutInterval(start, end)
              : null);
    }
    if (kind == RunKind.outdoor && run.startedAt != null) {
      try {
        await OutdoorScreen.clear(id);
      } on Exception {
        if (context.mounted) _notice(context, '기록은 저장됐지만 GPS 임시 기록 정리에 실패했어요.');
        return;
      }
    }
    if (context.mounted && valid()) {
      _notice(
          context,
          exercise == null
              ? '${kind.label} 기록을 저장했어요.'
              : '${kind.label} 완료 · 운동 종료 시 함께 저장됩니다.');
    }
  } on Exception {
    if (context.mounted) {
      _notice(context, '기록을 저장하지 못했어요. 저장 공간을 확인하고 다시 시도해 주세요.');
    }
  }
}

Future<void> chooseRun(
    BuildContext context, WidgetRef ref, VoidCallback showWorkout) async {
  final owner = _owner(ref);
  final session = ref.read(workoutProvider.notifier);
  await session.ready;
  final pending = await OutdoorScreen.pendingId();
  if (!context.mounted ||
      owner != _owner(ref) ||
      session != ref.read(workoutProvider.notifier)) {
    return;
  }
  final owned = pending != null && pending.startsWith(_prefix(owner));
  final kind = await showModalBottomSheet<RunKind>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
              child: ListView(shrinkWrap: true, children: [
            Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                    session.timer == null ? '러닝 및 유산소' : '현재 운동에 유산소 추가',
                    style: Theme.of(ctx).textTheme.titleLarge)),
            for (final k in RunKind.values)
              ListTile(
                  leading: Icon(k.icon),
                  title: Text(
                      k == RunKind.outdoor && owned ? '실외 러닝 이어서 기록' : k.label),
                  subtitle: Text(k.hint),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.pop(ctx, k)),
          ])));
  if (kind == null ||
      !context.mounted ||
      owner != _owner(ref) ||
      session != ref.read(workoutProvider.notifier)) {
    return;
  }
  final exercises = ref.read(workoutProvider);
  if (kind == RunKind.outdoor && owned) {
    if (exercises.any((e) => e.runRecords.any((r) => r?.id == pending))) {
      try {
        await OutdoorScreen.clear(pending);
      } on Exception {
        if (context.mounted) _notice(context, '이미 기록한 러닝의 임시 파일을 정리하지 못했어요.');
      }
      if (context.mounted) showWorkout();
      return;
    }
    for (final e in exercises) {
      for (var i = 0; i < e.sets; i++) {
        final scope = base64Url
            .encode(utf8.encode(jsonEncode([session.workoutId, e.id, i])));
        if (pending.startsWith('${_prefix(owner)}$scope:') && !e.setStatus[i]) {
          if (!session.canRecordSets) {
            _notice(context, '운동 타이머를 재개한 뒤 실외 러닝을 선택해 주세요.');
            showWorkout();
            return;
          }
          return recordRun(context, ref, kind, exercise: e, set: i);
        }
      }
    }
    return recordRun(context, ref, kind);
  }
  if (owned) {
    _notice(context, '실외 러닝을 마친 뒤 다른 유산소를 시작해 주세요.');
    return;
  }
  if (session.timer == null) return recordRun(context, ref, kind);
  if (!session.canRecordSets) {
    _notice(context, '운동 타이머를 재개한 뒤 유산소를 추가해 주세요.');
    showWorkout();
    return;
  }
  for (final e in exercises.where((e) =>
      e.isCardio && RunKind.forName(e.name) == kind && kind != RunKind.other)) {
    final i = e.setStatus.indexOf(false);
    if (i >= 0) return recordRun(context, ref, kind, exercise: e, set: i);
  }
  final ex = Exercise.initial(
      id: const Uuid().v4(),
      name: kind.label,
      sets: 1,
      reps: 20,
      weight: 0,
      isCardio: true);
  session.addExercise(ex);
  await recordRun(context, ref, kind, exercise: ex);
  // Cancelled quick entries should not leave an extra set in a running workout.
  final savedGps =
      kind == RunKind.outdoor ? await OutdoorScreen.pendingId() : null;
  if (context.mounted &&
      owner == _owner(ref) &&
      savedGps == null &&
      session == ref.read(workoutProvider.notifier) &&
      ref.read(workoutProvider).contains(ex)) {
    session.removeExercise(ex.id);
    return;
  }
  if (context.mounted && owner == _owner(ref)) showWorkout();
}
