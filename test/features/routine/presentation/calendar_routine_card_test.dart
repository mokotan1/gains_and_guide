import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/calendar/application/calendar_providers.dart';
import 'package:gains_and_guide/features/routine/domain/calendar_exercise_details.dart';
import 'package:gains_and_guide/features/routine/domain/exercise.dart';
import 'package:gains_and_guide/features/routine/presentation/calendar_routine_card.dart';
import 'package:gains_and_guide/features/routine/presentation/routine_list_screen.dart';

final routineOverrides = [
  routinesProvider.overrideWith((_) async => []),
  calendarImportedDatesProvider
      .overrideWith((_, range) async => {'2030-04-09', '2030-04-02'}),
  calendarRoutinePlanProvider.overrideWith((_, date) async => [
        if (date == '2030-04-02') ...[
          Exercise.initial(
                  id: 'a',
                  name: '스쿼트',
                  sets: 3,
                  reps: 5,
                  weight: 50,
                  calendarDetails: CalendarExerciseDetails(
                      sourceKey: 'a', rawText: '', amrap: [false, false, true]))
              .copyWith(setWeights: [50, 60, 70]),
          Exercise.initial(
              id: 'b',
              name: '덤벨 로우',
              sets: 3,
              reps: 8,
              weight: 12,
              calendarDetails: CalendarExerciseDetails(
                  sourceKey: 'b',
                  rawText: '',
                  perHand: true,
                  minWeights: [12, 12, 12],
                  maxWeights: [16, 16, 16],
                  repMax: [12, 12, 12])),
        ] else
          Exercise.initial(
              id: 'c',
              name: '걷기',
              sets: 1,
              reps: 20,
              weight: 0,
              isCardio: true,
              calendarDetails: CalendarExerciseDetails(
                  sourceKey: 'c',
                  rawText: '',
                  isScheduledDeload: true,
                  repMax: [30])),
      ]),
];

void main() {
  testWidgets('내 루틴에서 운동일만 이동하고 세트별 목표와 디로드를 보존한다', (t) async {
    await t.pumpWidget(ProviderScope(
        overrides: routineOverrides,
        child: const MaterialApp(home: RoutineListScreen())));
    await t.pumpAndSettle();
    expect(find.text('등록된 루틴이 없습니다'), findsNothing);
    for (final target in ['50kg × 5회', '60kg × 5회', '70kg × 5+회']) {
      expect(find.text(target), findsOneWidget);
    }
    expect(find.text('한 손 12–16kg × 8–12회 · 3세트'), findsOneWidget);
    await t.tap(find.byTooltip('다음 운동일'));
    await t.pumpAndSettle();
    expect(find.text('디로드'), findsOneWidget);
    expect(find.text('20–30분'), findsOneWidget);
    expect(find.text('스쿼트'), findsNothing);
    await t.tap(find.byTooltip('이전 운동일'));
    await t.pumpAndSettle();
    expect(find.text('스쿼트'), findsOneWidget);
  });
}
