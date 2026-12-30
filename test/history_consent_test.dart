import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/records/presentation/history_consent.dart';

void main() {
  for (final alreadyEnabled in [false, true]) {
    testWidgets('좁은 화면에서도 건강 정보 전송에 직접 동의해야 연동 가능 (기존 연동 $alreadyEnabled)',
        (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 480);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const account = 'sample-account-for-narrow-display@example.invalid';
      final results = <bool?>[];
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                results.add(await confirmHistorySync(context, account,
                    alreadyEnabled: alreadyEnabled));
              },
              child: const Text('설정'),
            ),
          ),
        ),
      ));

      final accept = find.widgetWithText(FilledButton, '자동 연동 켜기');
      final checkbox = find.byType(Checkbox);
      Future<void> open() async {
        await tester.tap(find.text('설정'));
        await tester.pumpAndSettle();
        expect(find.text(account), findsOneWidget);
        expect(find.textContaining('GPS 좌표'), findsOneWidget);
        expect(find.textContaining('기존 연동 설정'),
            alreadyEnabled ? findsOneWidget : findsNothing);
        expect(tester.widget<Checkbox>(checkbox).value, isFalse);
        expect(tester.widget<FilledButton>(accept).onPressed, isNull);
        expect(tester.takeException(), isNull);
      }

      Future<void> agree() async {
        await tester.ensureVisible(checkbox);
        await tester.pumpAndSettle();
        await tester.tap(checkbox);
        await tester.pumpAndSettle();
        expect(tester.widget<FilledButton>(accept).onPressed, isNotNull);
      }

      await open();
      await agree();
      expect(results, isEmpty);
      await tester.tap(find.text('취소'));
      await tester.pumpAndSettle();
      expect(results, [false]);

      await open();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(results, [false, null]);

      await open();
      await agree();
      await tester.tap(accept);
      await tester.pumpAndSettle();
      expect(results, [false, null, true]);
      expect(tester.takeException(), isNull);
    });
  }
}
