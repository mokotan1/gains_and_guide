import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/records/presentation/body_transfer.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test(
      'daily activity and cardio preserve their distinct keys and never replace account rows',
      () async {
    for (final kind in ['activity', 'cardio']) {
      await sendBodyEntries(
          [
            (date: '2026-12-01', data: <String, Object>{'steps': 12})
          ],
          kind: kind,
          cardioIds: ['run-1'],
          accountId: 'test',
          current: () => true,
          save: (args) async {
            expect(args['p_input']['kind'], kind);
            expect(args['p_input']['id'],
                kind == 'cardio' ? 'run-1' : '2026-12-01');
            expect(args['p_input']['expected_version'], 0);
            expect(args['p_input']['consent'], true);
            return {'version': 1};
          });
    }
  });
  const entries = <BodyEntry>[
    (date: '2026-04-03', data: {'kind': 'weightOnly', 'weight': 71}),
    (date: '2026-04-05', data: {'kind': 'measuredBmr', 'value': 1610}),
  ];

  test('measured days only, scoped by local owner and active method', () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    addTearDown(db.close);
    await db.execute('''CREATE TABLE body_composition_measurements (
      user_id TEXT, date TEXT, weight_kg REAL, muscle_kg REAL,
      kind TEXT, value REAL, height_cm REAL, age_years INTEGER,
      equation_sex TEXT, PRIMARY KEY(user_id,date))''');
    await db.execute('''INSERT INTO body_composition_measurements VALUES
      ('other','2026-04-01',83,NULL,NULL,NULL,NULL,NULL,NULL),
      ('mine','2026-04-05',68,25,'heightWeight',NULL,172,28,'female'),
      ('mine','2026-04-03',71,NULL,NULL,NULL,183,37,'male'),
      ('mine','2026-04-02',NULL,NULL,NULL,NULL,NULL,NULL,NULL),
      ('mine','2026-04-06',70,NULL,'bodyFatPercent',18,NULL,NULL,NULL)''');
    final result = await readBodyEntries(db, 'mine');
    expect(result.map((row) => row.date),
        ['2026-04-03', '2026-04-05', '2026-04-06']);
    expect(result.first.data, entries.first.data);
    expect(result[1].data, {
      'kind': 'heightWeight',
      'weight': 68,
      'muscle': 25,
      'height': 172,
      'age': 28,
      'sex': 'female'
    });
    expect(result.last.data,
        {'kind': 'bodyFatPercent', 'weight': 70, 'value': 18});
    await expectLater(readBodyEntries(db, ''), throwsFormatException);
  });

  test('uses insert-only writes and skips conflicts without retrying',
      () async {
    final calls = <Map<String, dynamic>>[];
    final result = await sendBodyEntries(entries,
        accountId: 'test-account',
        current: () => true,
        save: (params) async {
          calls.add(params);
          if (calls.length == 1) {
            throw const PostgrestException(message: 'conflict', code: 'PT409');
          }
          return {'version': 1};
        });
    expect(result, (saved: 1, skipped: 1));
    expect(calls, [
      for (final entry in entries)
        {
          'p_input': {
            'account_id': 'test-account',
            'consent': true,
            'kind': 'body',
            'id': entry.date,
            'date': entry.date,
            'data': entry.data,
            'expected_version': 0,
          }
        },
    ]);
  });

  test('stops before the next entry on account change or server error',
      () async {
    for (final switched in [true, false]) {
      int attempts = 0;
      final result = sendBodyEntries(entries,
          accountId: 'first',
          current: () => attempts == 0 || !switched,
          save: (_) async {
            attempts++;
            if (!switched) {
              throw const PostgrestException(message: 'denied', code: '42501');
            }
            return {'version': 1};
          });
      await expectLater(result,
          switched ? throwsStateError : throwsA(isA<PostgrestException>()));
      expect(attempts, 1);
    }
  });

  testWidgets('requires fresh opt-in after cancellation', (tester) async {
    bool? approved;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
      builder: (context) => TextButton(
          onPressed: () async {
            approved =
                await confirmBodyTransfer(context, 'test-account', entries);
          },
          child: const Text('열기')),
    ))));
    for (final action in ['취소', '보내기']) {
      await tester.tap(find.text('열기'));
      await tester.pumpAndSettle();
      expect(find.textContaining('test-account'), findsOneWidget);
      expect(find.textContaining('2건'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
          isNull);
      await tester.ensureVisible(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      await tester.tap(find.text(action));
      await tester.pumpAndSettle();
      expect(approved, action == '보내기');
    }
  });
}
