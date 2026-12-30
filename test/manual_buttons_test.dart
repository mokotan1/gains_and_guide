import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/records/presentation/body_transfer.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _Auth extends Fake implements GoTrueClient {
  @override
  User? get currentUser => null;
}

class _Client extends Fake implements SupabaseClient {
  @override
  final GoTrueClient auth = _Auth();
}

void main() {
  testWidgets('manual transfer choices fit a narrow phone and stay separate',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = _Client();
    await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
            home: Scaffold(
                body: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: BodyTransfer(owner: 'local-user', api: api))))));
    await tester.pumpAndSettle();
    double last = 0;
    for (final title in ['근력 운동', '식단', '섭취 목표', '신체 측정', '하루 활동', '유산소']) {
      final label = find.text('$title 기록 보내기');
      expect(label, findsOneWidget);
      final rect = tester.getRect(label);
      expect(rect.top, greaterThan(last));
      expect(rect.left, greaterThanOrEqualTo(20));
      expect(rect.right, lessThanOrEqualTo(340));
      last = rect.bottom;
    }
    expect(tester.takeException(), isNull);
  });
}
