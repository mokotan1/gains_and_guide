import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/home/presentation/cardio_record_dialog.dart';

void main() {
  testWidgets('즉시 종료는 계획 시간을 저장하지 않고 실제 0분의 확인을 요청한다', (tester) async {
    CardioRecord? recorded;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () async {
                  recorded = await showDialog<CardioRecord>(
                      context: context,
                      builder: (_) =>
                          CardioRecordDialog(name: '걷기', plannedMinutes: 3));
                },
                child: const Text('시작')))));
    await tester.tap(find.text('시작'));
    await tester.pumpAndSettle();
    expect(find.text('계획 3분'), findsOneWidget);
    await tester.tap(find.text('운동 종료'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        '0');
    await tester.tap(find.text('확인하고 기록'));
    await tester.pumpAndSettle();
    expect(recorded, isNull);
    expect(find.text('1~1440분을 입력해 주세요.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '2');
    await tester.tap(find.text('확인하고 기록'));
    await tester.pumpAndSettle();
    expect(recorded!.minutes, 2);
    expect(recorded!.rpe, isNull);
  });

  testWidgets('시간 경과 후에도 실제 분과 선택한 RPE만 확인 저장한다', (tester) async {
    await tester.binding.setSurfaceSize(const Size(440, 1100));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var now = DateTime(2026, 12, 4, 12);
    CardioRecord? recorded;
    await tester.pumpWidget(MaterialApp(
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () async {
                  recorded = await showDialog<CardioRecord>(
                      context: context,
                      builder: (_) => CardioRecordDialog(
                          name: '걷기', plannedMinutes: 3, now: () => now));
                },
                child: const Text('시작')))));
    await tester.tap(find.text('시작'));
    await tester.pumpAndSettle();
    now = now.add(const Duration(minutes: 1, seconds: 20));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('1:40'), findsOneWidget);
    await tester.tap(find.text('운동 종료'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<TextFormField>(find.byType(TextFormField))
            .controller!
            .text,
        '1');
    expect(find.text('이번 구간은 얼마나 숨이 찼나요?'), findsOneWidget);
    await tester.ensureVisible(find.widgetWithText(ChoiceChip, '10'));
    await tester.tap(find.widgetWithText(ChoiceChip, '10'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('확인하고 기록'));
    await tester.pumpAndSettle();
    expect(recorded!.minutes, 1);
    expect(recorded!.rpe, 10);
  });
}
