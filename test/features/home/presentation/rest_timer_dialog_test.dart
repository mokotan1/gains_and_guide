import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/theme/app_theme.dart';
import 'package:gains_and_guide/features/home/presentation/rest_timer_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  var current = true;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    current = true;
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Builder(
          builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => RestTimerDialog(
                        owner: 'test', isCurrent: () => current),
                  ),
                  child: const Text('열기'),
                ),
              )),
    ));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('직접 입력한 시간을 다음 세트에서도 쓰고 프리셋으로 전환한다', (tester) async {
    await open(tester);
    expect(find.text('3:00'), findsOneWidget);
    await tap(tester, '직접 입력');
    await tester.enterText(find.byType(TextField).first, '2');
    await tester.enterText(find.byType(TextField).last, '15');
    await tap(tester, '적용');
    expect(find.text('2:15'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('2:14'), findsOneWidget);
    await tap(tester, '건너뛰기');
    await tap(tester, '열기');
    expect(find.text('2:15'), findsOneWidget);
    await tap(tester, '5분');
    expect(find.text('5:00'), findsOneWidget);
    await tap(tester, '건너뛰기');
  });

  testWidgets('입력 중 일시정지, 유효성 검사, 취소 후 재개, 초 단위 종료', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await open(tester);
    await tap(tester, '직접 입력');
    await tester.pump(const Duration(seconds: 10));
    await tap(tester, '적용');
    expect(find.textContaining('1초 이상'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '60');
    await tap(tester, '적용');
    expect(find.textContaining('0~59'), findsOneWidget);
    await tap(tester, '취소');
    expect(find.text('3:00'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('2:59'), findsOneWidget);
    await tap(tester, '직접 입력');
    await tester.enterText(find.byType(TextField).last, '2');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('0:02'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byType(RestTimerDialog), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('회차가 바뀌면 시간 편집 중에도 대화상자를 닫는다', (tester) async {
    await open(tester);
    await tap(tester, '직접 입력');
    current = false;
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byType(RestTimerDialog), findsNothing);
  });
}
