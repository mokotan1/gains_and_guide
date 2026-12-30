import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/records/data/manual_history.dart';
import 'package:gains_and_guide/features/records/presentation/body_transfer.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  final rows = [
    for (int i = 0; i < 4; i++) {'kind': 'workout', 'id': '$i'}
  ];
  test('only inserts, skips conflicts, reports bad rows and continues',
      () async {
    final progress = <TransferTotals>[];
    final totals = await insertHistory(
        entries: rows,
        kind: 'workout',
        current: () => true,
        progress: progress.add,
        save: (item, version) async {
          expect(version, 0);
          if (item['id'] == '0') {
            throw const PostgrestException(message: 'existing', code: 'PT409');
          }
          if (item['id'] == '2') {
            throw const PostgrestException(message: 'invalid', code: '22023');
          }
        });
    expect(progress.length, 4);
    expect(totals, (saved: 2, skipped: 1, invalid: 1));
  });
  test('rejects a mixed batch and stops when login changes', () async {
    int count = 0;
    Future<TransferTotals> send(String kind) => insertHistory(
        entries: rows,
        kind: kind,
        current: () => count == 0,
        progress: (_) {},
        save: (_, __) async {
          count++;
        });
    await expectLater(send('food'), throwsFormatException);
    expect(count, 0);
    await expectLater(send('workout'), throwsStateError);
    expect(count, 1);
  });
  testWidgets('manual workout consent shows the account and full range',
      (tester) async {
    bool? sent;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () async {
                      sent = await confirmHistory(context, 'synthetic',
                          ['2023-01-01', '2026-12-30'], 'workout');
                    },
                    child: const Text('열기'))))));
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    expect(find.text('근력 운동 기록 보내기'), findsOneWidget);
    expect(find.textContaining('synthetic'), findsOneWidget);
    expect(find.textContaining('2023-01-01 ~ 2026-12-30'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull);
    await tester.ensureVisible(find.byType(Checkbox));
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(find.text('보내기'));
    await tester.pumpAndSettle();
    expect(sent, isTrue);
  });
}
