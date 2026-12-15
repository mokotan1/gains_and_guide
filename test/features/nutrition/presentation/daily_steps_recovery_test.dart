import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/nutrition/application/nutrition_providers.dart';
import 'package:gains_and_guide/features/nutrition/data/diary_health_repository.dart';
import 'package:gains_and_guide/features/nutrition/domain/daily_energy.dart';
import 'package:gains_and_guide/features/nutrition/presentation/daily_activity_cards.dart';

void main() {
  const channel = MethodChannel('gains_and_guide/step_notification');
  final now = DateTime(2026, 12, 15, 12);
  final today = DiaryEnergyWindow.forDate(now, now: now);
  testWidgets('삼성 헬스 정정값도 우선하며 지난 날짜는 알림에 전달하지 않는다', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    int calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      expect(call.method, 'dailySteps');
      expect(call.arguments['today'], calls == 4 ? isNull : '2026-12-15');
      if (calls < 4) {
        expect(call.arguments['start'], today.start.millisecondsSinceEpoch);
        expect(call.arguments['end'],
            DateTime(2026, 12, 16).millisecondsSinceEpoch);
        expect(call.arguments['through'], today.end.millisecondsSinceEpoch);
      } else {
        expect(call.arguments['end'], today.start.millisecondsSinceEpoch);
      }
      return {'steps': 5032, 'samsung': 5032, 'failed': false};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect((await resolveDailySteps(today, 2000)).steps, 5032);
    expect((await resolveDailySteps(today, null)).steps, 5032);
    expect((await resolveDailySteps(today, 5500)).steps, 5032);
    final yesterday =
        DiaryEnergyWindow.forDate(DateTime(2026, 12, 14), now: now);
    expect((await resolveDailySteps(yesterday, 2000)).steps, 5032);
    expect(calls, 4);
  });

  testWidgets('하루 단위 걸음 기록은 낮에도 전체 구간으로 조회하고 에너지 기준 시각은 유지한다', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    final midnight = DateTime(2026, 12, 15);
    final next = DateTime(2026, 12, 16);
    final captured = DateTime(2026, 12, 15, 12, 49, 59);
    final window = DiaryEnergyWindow.forDate(midnight, now: captured);
    int aggregate(int end) => (5032 *
            (end - midnight.millisecondsSinceEpoch) /
            next.difference(midnight).inMilliseconds)
        .round();
    expect(aggregate(captured.millisecondsSinceEpoch), 2691);
    messenger.setMockMethodCallHandler(channel, (call) async {
      final count = aggregate(call.arguments['end'] as int);
      if (count == 2691) {
        expect(call.arguments.containsKey('today'), isFalse);
      } else {
        expect(call.arguments['through'], captured.millisecondsSinceEpoch);
      }
      return {'samsung': count, 'steps': count, 'failed': false};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect((await resolveDailySteps(window, 2691)).steps, 5032);
    expect(await readPartialSamsungSteps(window), 2691);
    expect(window.end, captured);
  });

  testWidgets('기기 집계를 못 읽어도 헬스 커넥트 수치를 유지한다', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        channel, (call) async => throw PlatformException(code: 'unavailable'));
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    expect((await resolveDailySteps(today, 2012)).steps, 2012);
    expect((await resolveDailySteps(today, null)).steps, isNull);
  });

  testWidgets('당일 표시값과 다른 헬스 커넥트 집계를 함께 보여준다', (tester) async {
    final events =
        StreamController<({String date, int? steps, int? samsung})>();
    addTearDown(events.close);
    tester.view.physicalSize = const Size(320, 940);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          liveStepsProvider.overrideWith((_) => events.stream),
          diaryClockProvider.overrideWithValue(() => now),
          dayHealthProvider.overrideWith((_, __) => (
                today,
                const DiaryHealthDay(
                    steps: 5000,
                    stepsPermission: true,
                    healthConnectSteps: 2000,
                    usingLocalSteps: true)
              )),
          bodyCompositionProvider.overrideWith((_, __) => null),
        ],
        child: MaterialApp(
            theme: AppTheme.lightTheme,
            debugShowCheckedModeBanner: false,
            home: const Scaffold(
                body: SingleChildScrollView(
                    padding: EdgeInsets.all(16),
                    child: DailyActivityCards(date: '2026-12-15'))))));
    await tester.pumpAndSettle();
    expect(find.text('5,000보'), findsOneWidget);
    expect(find.textContaining('헬스 커넥트 2,000보'), findsOneWidget);
    events.add((date: '2026-12-15', steps: 5032, samsung: 5032));
    await tester.pumpAndSettle();
    expect(find.text('5,032보'), findsOneWidget);
    expect(find.text('삼성 헬스 하루 합계'), findsOneWidget);
    events.add((date: '2026-12-15', steps: 4930, samsung: 4930));
    await tester.pumpAndSettle();
    expect(find.text('4,930보'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
