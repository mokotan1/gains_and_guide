import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/user_identity.dart';
import 'package:gains_and_guide/core/data/cardio_history_repository_impl.dart';
import 'package:gains_and_guide/core/data/deload_repository_impl.dart';
import 'package:gains_and_guide/core/data/progression_repository_impl.dart';
import 'package:gains_and_guide/core/data/workout_history_repository_impl.dart';
import 'package:gains_and_guide/core/database/database_helper.dart';
import 'package:gains_and_guide/core/workout_provider.dart';
import 'package:gains_and_guide/features/deload/application/deload_service.dart';
import 'package:gains_and_guide/features/routine/application/workout_service.dart';
import 'package:gains_and_guide/features/routine/data/routine_repository.dart';
import 'package:gains_and_guide/features/routine/domain/beginner_program_catalog.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _TestIdentity implements UserIdentity {
  @override
  String get userId => 'beginner';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('program selection, deload choice, restart, settlement and next session',
      () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
    final helper = await DatabaseHelper.openForTesting(inMemoryDatabasePath);
    final db = await helper.database;
    addTearDown(db.close);
    final history =
        WorkoutHistoryRepositoryImpl(helper, userIdentity: _TestIdentity());
    final progression = ProgressionRepositoryImpl(helper);
    final deload = DeloadService(
        history, DeloadRepositoryImpl(helper, userIdentity: _TestIdentity()));
    final service = WorkoutService(
        RoutineRepository(helper),
        history,
        CardioHistoryRepositoryImpl(helper, userIdentity: _TestIdentity()),
        progression,
        userIdentity: _TestIdentity());
    Future<WorkoutNotifier> launch() async {
      final notifier = WorkoutNotifier(service, deload, _TestIdentity());
      await notifier.ready;
      return notifier;
    }

    final now = DateTime.now();
    final program = beginnerPrograms().first;
    final firstSession = program.weeklyExercises[1]!;
    final lift = firstSession.first.name;
    await history.saveWorkoutHistory([
      {
        'name': lift,
        'date': now
            .subtract(const Duration(days: 3))
            .toIso8601String()
            .split('T')
            .first,
        'sets': 1,
        'reps': 8,
        'weight': 20.0,
        'rpe': 10,
        'is_failed': 1
      },
    ]);
    final notifier = await launch();
    await notifier.applyWeeklyProgram({now.weekday: firstSession});
    expect(notifier.deloadRecommendation!.shouldDeload, isTrue);
    expect(await deload.isCurrentlyInDeload(), isFalse);
    expect(notifier.state.first.setWeights, [0, 0]);
    notifier.updateSetWeight(0, 0, 20, applyToRemaining: true);
    await notifier.startSessionDeload();
    expect(notifier.state.first.setWeights, [12, 12]);
    expect(notifier.state.last.setReps, [12]); // 20-minute walk

    final restored = await launch();
    expect(restored.deloadRecommendation!.hasTrainingData, true);
    expect(restored.deloadRecommendation!.totalScore,
        notifier.deloadRecommendation!.totalScore);
    expect(restored.state.first.setWeights, [12, 12]);
    expect(restored.state.last.setReps, [12]);
    await restored.toggleWorkoutTimer();
    restored.toggleSet(0, 0, 7);
    restored.toggleSet(firstSession.length - 1, 0, 6);
    await restored.saveCurrentWorkoutToHistory();
    final row = (await history.getAllHistory()).first;
    expect(row['is_deload'], 1);
    expect(row['is_failed'], 0);
    expect(row['weight'], 12);
    expect((await db.query('cardio_history')).single['duration_minutes'], 12);
    expect(await deload.isCurrentlyInDeload(), isFalse);

    final next = await launch();
    expect(next.isFinished, isTrue);
    expect(next.state, isEmpty);
    expect(next.deloadRecommendation, isNull);
    await next.updateRoutineByDay();
    expect(next.deloadRecommendation!.shouldDeload, isFalse);
    expect(next.state.first.setWeights, [20, 20]);
    expect(next.state.last.setReps, [20]);
  });
}
