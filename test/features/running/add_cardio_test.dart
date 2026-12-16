import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/domain/models/cardio_catalog.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/exercise_search/application/exercise_search_service.dart';
import 'package:gains_and_guide/features/exercise_search/presentation/exercise_search_bottom_sheet.dart';
import 'package:gains_and_guide/features/exercise_search/presentation/providers/exercise_search_providers.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/running/presentation/run_launcher.dart';
import 'package:gains_and_guide/core/domain/models/muscle_group.dart';
import 'package:gains_and_guide/features/routine/domain/exercise_catalog.dart';

class _Search extends Fake implements ExerciseSearchService {
  @override
  Future<List<ExerciseCatalog>> searchStrength(
          {String query = '',
          MuscleGroup muscleGroup = MuscleGroup.all,
          String? equipment}) async =>
      [];
  @override
  Future<List<CardioCatalog>> searchCardio({String query = ''}) async => [
        for (final name in [
          'Walking',
          'Running, Treadmill',
          'Stairmaster',
          'Bicycling, Stationary',
          'Elliptical Trainer',
          'Rowing, Stationary',
          'Running'
        ])
          CardioCatalog(name: name, id: name.hashCode)
      ];
  @override
  Future<List<String>> getRecentExerciseNames({int limit = 5}) async => [];
  @override
  Future<Set<int>> getFavoriteStrengthIds() async => {};
  @override
  Future<Set<int>> getFavoriteCardioIds() async => {};
}

void main() {
  testWidgets('운동 추가의 유산소 탭에서 트레드밀 계획을 적용하고 실제 기록은 비워 둔다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Exercise? result;
    await tester.pumpWidget(ProviderScope(
        overrides: [
          userIdentityProvider
              .overrideWithValue(const TokenUserIdentity('test')),
          exerciseSearchServiceProvider.overrideWithValue(_Search()),
          previousRunProvider.overrideWith((ref, kind) async => null),
        ],
        child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
                body: Builder(
                    builder: (context) => Center(
                        child: TextButton(
                            onPressed: () async {
                              result =
                                  await ExerciseSearchBottomSheet.show(context);
                            },
                            child: const Text('운동 추가'))))))));
    await tester.tap(find.text('운동 추가'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('유산소'));
    await tester.pumpAndSettle();
    expect(find.text('실외 러닝'), findsOneWidget);
    expect(find.text('시간 · 속도 · 경사'), findsOneWidget);
    await tester.tap(find.text('트레드밀'));
    await tester.pumpAndSettle();
    expect(find.text('트레드밀 계획'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(2), '8.5');
    await tester.enterText(find.byType(TextFormField).at(3), '4');
    await tester.pumpAndSettle();
    await tester.tap(find.text('계획 적용'));
    await tester.pumpAndSettle();
    expect(result!.isCardio, isTrue);
    expect(result!.runPlans.single!.segments.single.speed, 8.5);
    expect(result!.runPlans.single!.segments.single.incline, 4);
    expect(result!.runRecords.single, isNull);
    expect(result!.setStatus.single, isFalse);
  });
}
