import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/running/domain/run_record.dart';
import 'package:gains_and_guide/features/running/presentation/indoor_screen.dart';

void main() {
  RunRecord? saved;

  Future<void> open(WidgetTester tester, IndoorScreen screen) async {
    saved = null;
    await tester.binding.setSurfaceSize(const Size(340, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Builder(
          builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () async {
                    saved = await Navigator.push<RunRecord>(
                      context,
                      MaterialPageRoute(builder: (_) => screen),
                    );
                  },
                  child: const Text('열기'),
                ),
              )),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> change(WidgetTester tester, int field, String value) async {
    final finder = find.byType(TextFormField).at(field);
    await tester.ensureVisible(finder);
    await tester.enterText(finder, value);
    await tester.pumpAndSettle();
  }

  testWidgets('구간 복제와 반복, 기기 거리, 소수 속도, 선택한 체감 강도를 함께 저장한다', (tester) async {
    await open(tester, const IndoorScreen(kind: RunKind.treadmill));
    await change(tester, 0, '5');
    await change(tester, 2, '6');
    await change(tester, 3, '0');
    await tap(tester, find.byTooltip('구간 복제'));
    await change(tester, 4, '10');
    await change(tester, 6, '9.3');
    await change(tester, 7, '4.5');
    await tap(tester, find.text('전체 한 번 더'));
    expect(find.textContaining('4.10 km'), findsOneWidget);
    await change(tester, 16, '4.22');
    await tap(tester, find.byTooltip('체감 강도 6'));
    await tap(tester, find.text('확인하고 기록'));
    expect(saved!.segments.map((s) => s.seconds), [300, 600, 300, 600]);
    expect(saved!.averageIncline, 3);
    expect(saved!.km, 4.22);
    expect(saved!.rpe, 6);
    expect(saved!.startedAt, isNull);
  });

  testWidgets('이전 설정의 기기 레벨을 경사율과 구분하고 계획에 실제 수행값을 복사하지 않는다', (tester) async {
    await open(
        tester,
        const IndoorScreen(
          kind: RunKind.treadmill,
          planOnly: true,
          previous: RunRecord(
            kind: RunKind.treadmill,
            segments: [RunSegment(seconds: 125, speed: 7, level: 4)],
            rpe: 8,
            machineKm: 0.4,
          ),
        ));
    expect(find.text('실시간 측정 시작'), findsNothing);
    await tap(tester, find.text('이전 운동 불러오기'));
    await tap(tester, find.text('계획 적용'));
    expect(saved!.segments.single.level, 4);
    expect(saved!.averageIncline, isNull);
    expect(saved!.seconds, 125);
    expect(saved!.machineKm, isNull);
    expect(saved!.rpe, isNull);
  });

  testWidgets('실시간 측정은 연속 조절을 합치고 일시정지 시간을 제외한다', (tester) async {
    final start = DateTime(2026, 1, 1, 10);
    var now = start;
    await open(
        tester,
        IndoorScreen(
          kind: RunKind.treadmill,
          now: () => now,
          plan: const RunRecord(
              kind: RunKind.treadmill,
              segments: [RunSegment(seconds: 90, speed: 6, incline: 1)]),
        ));
    await tap(tester, find.text('실시간 측정 시작'));
    now = start.add(const Duration(seconds: 20));
    await tap(tester, find.byTooltip('속도 9 km/h'));
    now = start.add(const Duration(seconds: 21));
    await tap(tester, find.byTooltip('경사 % 올리기'));
    now = start.add(const Duration(seconds: 30));
    await tap(tester, find.text('일시정지'));
    now = start.add(const Duration(seconds: 80));
    await tap(tester, find.text('계속하기'));
    now = start.add(const Duration(seconds: 100));
    await tap(tester, find.text('운동 종료'));
    await tap(tester, find.text('확인하고 기록'));
    expect(saved!.segments.map((s) => s.seconds), [20, 30]);
    expect(saved!.segments.last.incline, 1.5);
    expect(saved!.segments.last.speed, 9);
    expect(saved!.startedAt, start);
    expect(saved!.endedAt, now);
  });

  testWidgets('다음 목표를 직접 적용하고 측정 시간을 수정하면 시각 정보는 남기지 않는다', (tester) async {
    final start = DateTime(2026, 1, 1, 10);
    var now = start;
    await open(
        tester,
        IndoorScreen(
          kind: RunKind.cycle,
          now: () => now,
          plan: const RunRecord(kind: RunKind.cycle, segments: [
            RunSegment(seconds: 60, level: 3),
            RunSegment(seconds: 60, level: 6),
          ]),
        ));
    await tap(tester, find.text('실시간 측정 시작'));
    now = start.add(const Duration(seconds: 65));
    await tester.pump(const Duration(seconds: 1));
    await tap(tester, find.text('다음 설정 적용'));
    now = start.add(const Duration(seconds: 125));
    await tap(tester, find.text('운동 종료'));
    await change(tester, 1, '0');
    await tap(tester, find.text('확인하고 기록'));
    expect(saved!.segments.map((s) => s.level), [3, 6]);
    expect(saved!.seconds, 120);
    expect(saved!.startedAt, isNull);
    expect(saved!.endedAt, isNull);
  });

  testWidgets('행마다 시간을 확인하고 0초, 유효하지 않은 거리 입력을 막는다', (tester) async {
    await open(tester, const IndoorScreen(kind: RunKind.rowing));
    await tap(tester, find.text('확인하고 기록'));
    expect(saved, isNull);
    await change(tester, 0, '4');
    await change(tester, 2, '-1');
    await tap(tester, find.text('확인하고 기록'));
    expect(saved, isNull);
    await change(tester, 2, '1000');
    expect(find.textContaining('02:00'), findsOneWidget);
    await tap(tester, find.text('확인하고 기록'));
    expect(saved!.km, 1);
  });

  for (final kind in [
    RunKind.stairs,
    RunKind.cycle,
    RunKind.elliptical,
    RunKind.other
  ]) {
    testWidgets('${kind.label}의 기기별 설정을 보존한다', (tester) async {
      await open(tester, IndoorScreen(kind: kind));
      await change(tester, 0, '12');
      await change(tester, 2, '5');
      if (kind != RunKind.other) await change(tester, 3, '10');
      if (kind == RunKind.cycle) await change(tester, 4, '120');
      await tap(tester, find.text('확인하고 기록'));
      final segment = saved!.segments.single;
      expect(segment.level, 5);
      expect(segment.floors, kind == RunKind.stairs ? 10 : null);
      expect(segment.watts, kind == RunKind.cycle ? 120 : null);
      expect(segment.rpm, kind == RunKind.cycle ? 10 : null);
      expect(segment.incline, kind == RunKind.elliptical ? 10 : null);
    });
  }
}
