import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/running/domain/run_record.dart';
import 'package:gains_and_guide/features/running/presentation/outdoor_screen.dart';
import 'package:gains_and_guide/features/running/presentation/route_map.dart';

void main() {
  const gps = MethodChannel('gains_guide/run_gps');
  const id = 'owner:test';
  late List<MethodCall> calls;
  String? state;
  String owner = id;
  bool denied = false;
  RunRecord? saved;

  setUp(() {
    state = null;
    saved = null;
    owner = id;
    denied = false;
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(gps, (call) async {
      calls.add(call);
      if (call.method == 'status' && call.arguments['metadataOnly'] == true) {
        return state == null ? null : {'id': owner};
      }
      expect(call.arguments['id'], id);
      if (denied && call.method == 'start') {
        throw PlatformException(
            code: 'permission', message: '정확한 위치를 허용해 주세요.');
      }
      state = switch (call.method) {
        'start' || 'resume' => 'running',
        'finish' => 'finished',
        'pause' => 'paused',
        'clear' => null,
        _ => state,
      };
      if (state == null) return null;
      return {
        'id': owner,
        'state': state,
        'startedAt': 1700000000000,
        'endedAt': state == 'finished' ? 1700000360000 : null,
        'seconds': 360,
        'distance': 1200.0,
        'accuracy': 4.5,
        'speed': 12.0,
        'points': [
          {'lat': 37.0, 'lng': 127.0, 'metres': 0, 'seconds': 0},
          {'lat': 37.01, 'lng': 127.005, 'metres': 1200, 'seconds': 360},
        ],
      };
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(gps, null);
  });

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Builder(
          builder: (context) => Scaffold(
                  body: Center(
                child: TextButton(
                  onPressed: () async {
                    saved = await Navigator.push<RunRecord>(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              const OutdoorScreen(id: id, weightKg: 70),
                        ));
                  },
                  child: const Text('열기'),
                ),
              ))),
    ));
    await tap(tester, '열기');
  }

  testWidgets(
      'GPS session stays pending until durable save; route defaults to local',
      (tester) async {
    await open(tester);
    await tap(tester, '자동 일시정지');
    await tap(tester, 'GPS 러닝 시작');
    expect(calls.singleWhere((c) => c.method == 'start').arguments['autoPause'],
        isTrue);
    expect(find.text('1.20 km'), findsOneWidget);
    expect(find.byType(RouteMap), findsOneWidget);
    await tap(tester, '배경 지도 켜기');
    expect(find.textContaining('IP 주소'), findsOneWidget);
    await tap(tester, '취소');
    expect(find.byType(Image), findsNothing);
    await tap(tester, '일시정지');
    expect(state, 'paused');
    await tap(tester, '다시 시작');
    await tap(tester, '러닝 종료');
    await tap(tester, '측정 종료');
    await tap(tester, '기록 확인');
    expect(saved?.kind, RunKind.outdoor);
    expect(saved?.seconds, 360);
    expect(saved?.km, 1.2);
    expect(saved?.points.length, 2);
    expect(saved?.splits.map((s) => s.seconds), [300, 60]);
    expect(await OutdoorScreen.pendingId(), id);
    await OutdoorScreen.clear(id);
    expect(await OutdoorScreen.pendingId(), isNull);
  });

  testWidgets('different owner cannot see, discard or resume an existing route',
      (tester) async {
    owner = 'other:test';
    state = 'interrupted';
    await open(tester);
    expect(find.byType(RouteMap), findsNothing);
    expect(find.text('다시 시작'), findsNothing);
    expect(find.byTooltip('러닝 기록 버리기'), findsNothing);
    expect(calls.map((c) => c.method), ['status']);
  });

  testWidgets('interrupted session resumes and discard requires confirmation',
      (tester) async {
    state = 'interrupted';
    await open(tester);
    await tap(tester, '다시 시작');
    expect(state, 'running');
    await tester.tap(find.byTooltip('러닝 기록 버리기'));
    await tester.pumpAndSettle();
    await tap(tester, '취소');
    expect(state, 'running');
    await tester.tap(find.byTooltip('러닝 기록 버리기'));
    await tester.pumpAndSettle();
    await tap(tester, '버리기');
    expect(state, isNull);
    expect(saved, isNull);
  });

  testWidgets(
      'permission denial offers manual entry without fabricating GPS timing',
      (tester) async {
    denied = true;
    await open(tester);
    await tap(tester, 'GPS 러닝 시작');
    expect(find.text('정확한 위치를 허용해 주세요.'), findsOneWidget);
    await tap(tester, '시간과 거리 직접 입력');
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '12');
    await tester.enterText(fields.at(1), '60');
    await tester.enterText(fields.at(2), '2,2');
    await tap(tester, '기록 확인');
    expect(find.text('0~59초를 입력해 주세요.'), findsOneWidget);
    await tester.enterText(fields.at(1), '15');
    await tester.ensureVisible(find.text('코스 이름 (선택)'));
    await tester.enterText(find.byType(TextField).last, '공원');
    await tap(tester, '기록 확인');
    expect(saved?.seconds, 735);
    expect(saved?.km, 2.2);
    expect(saved?.course, '공원');
    expect(saved?.startedAt, isNull);
    expect(saved?.points, isEmpty);
  });
}
