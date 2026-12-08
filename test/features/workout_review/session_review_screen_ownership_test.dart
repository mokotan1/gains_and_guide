import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/core/auth/token_user_identity.dart';
import 'package:gains_and_guide/core/providers/repository_providers.dart';
import 'package:gains_and_guide/features/workout_review/domain/session_review_generator.dart';
import 'package:gains_and_guide/features/workout_review/presentation/session_review_screen.dart';

final _identity = StateProvider((_) => const TokenUserIdentity('a'));

void main() {
  testWidgets('열려 있던 평가 카드는 계정이 바뀌면 내용과 공유 동작을 숨긴다', (tester) async {
    await tester.pumpWidget(ProviderScope(
        overrides: [
          userIdentityProvider.overrideWith((ref) => ref.watch(_identity)),
        ],
        child: MaterialApp(
            home: SessionReviewScreen(
                ownerId: 'a',
                review: SessionReviewGenerator.generate(
                    date: '2026-12-04', exercises: [])))));
    await tester.pumpAndSettle();
    expect(find.text('이번 운동 수행'), findsOneWidget);
    final container = ProviderScope.containerOf(
        tester.element(find.byType(SessionReviewScreen)));
    container.read(_identity.notifier).state = const TokenUserIdentity('b');
    await tester.pumpAndSettle();
    expect(find.text('이번 운동 수행'), findsNothing);
    expect(find.byIcon(Icons.share_outlined), findsNothing);
    expect(find.textContaining('계정이 변경되었습니다'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
