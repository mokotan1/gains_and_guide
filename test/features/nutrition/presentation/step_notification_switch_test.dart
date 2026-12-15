import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/nutrition/presentation/step_notification_switch.dart';

void main() {
  const channel = MethodChannel('gains_and_guide/step_notification');
  const label = '알림창에 오늘 걸음 표시';

  testWidgets('걸음 알림은 직접 켜고 끄며 알림창에서 끈 상태를 복귀 시 반영한다', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var enabled = false;
    var denied = true;
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'enable') {
        if (denied) throw PlatformException(code: 'permission');
        enabled = true;
      } else if (call.method == 'disable') {
        enabled = false;
      }
      return enabled;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    tester.view.physicalSize = const Size(320, 750);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    Future<void> show(bool connected) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
          child: StepNotificationSwitch(connected: connected),
        )),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> toggle() async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await show(false);
    expect(find.text(label), findsNothing);
    await show(true);
    expect(calls, ['enabled']);
    await toggle();
    expect(find.textContaining('신체 활동 권한'), findsOneWidget);
    expect(enabled, isFalse);
    await tester.tap(find.text('설정'));
    await tester.pumpAndSettle();
    expect(calls.last, 'settings');
    denied = false;
    await toggle();
    expect(enabled, isTrue);
    await show(false);
    await toggle();
    expect(calls.last, 'disable');
    expect(find.text(label), findsNothing);
    await show(true);
    await toggle();
    enabled = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(calls.last, 'enabled');
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse);
    expect(tester.takeException(), isNull);
  });
}
