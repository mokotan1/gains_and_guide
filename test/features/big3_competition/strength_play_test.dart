import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gains_and_guide/features/big3_competition/domain/models/big3_stats.dart';
import 'package:gains_and_guide/features/big3_competition/domain/models/competition_profile.dart';
import 'package:gains_and_guide/features/big3_competition/domain/models/competition_season.dart';
import 'package:gains_and_guide/features/big3_competition/domain/models/leaderboard_entry.dart';
import 'package:gains_and_guide/features/big3_competition/domain/models/rank_summary.dart';
import 'package:gains_and_guide/features/big3_competition/domain/repositories/big3_competition_repository.dart';
import 'package:gains_and_guide/features/big3_competition/presentation/big3_competition_screen.dart';
import 'package:gains_and_guide/features/big3_competition/presentation/providers/big3_competition_providers.dart';

void main() {
  testWidgets('participates, submits three lifts, hides rank and opts out',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _PilotCompetition();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          big3CompetitionRepositoryProvider.overrideWithValue(repository),
        ],
        child: const MaterialApp(home: Big3CompetitionScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('합성 대회 시즌'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'Pilot-Lifter');
    await _tapText(tester, '시즌 참가하기');
    expect(find.text('시즌 참가 중'), findsOneWidget);
    expect(find.text('공개 별칭: Pilot-Lifter'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isTrue);

    await _submit(tester, '백 스쿼트', '100');
    await _submit(tester, '플랫 벤치 프레스', '70');
    await _submit(tester, '컨벤셔널 데드리프트', '130');
    expect(repository.submittedWeights,
        {'squat': 100.0, 'bench': 70.0, 'deadlift': 130.0});
    expect(repository.submittedReps, [3, 3, 3]);
    await _tapText(tester, '리더보드');
    expect(find.text('Pilot-Lifter'), findsOneWidget);
    expect(find.text('330.0'), findsOneWidget);
    expect(find.text('내 순위 1위 · 전체 1명'), findsOneWidget);

    await _tapText(tester, '내 기록');
    await _scrollTo(tester, find.text('리더보드에 표시'), delta: -250);
    await _tapText(tester, '리더보드에 표시');
    expect(repository.profile?.leaderboardOptIn, isFalse);
    await _tapText(tester, '리더보드');
    expect(find.text('Pilot-Lifter'), findsNothing);
    expect(find.text('아직 완전한 3대 기록을 가진 참가자가 없습니다.'), findsOneWidget);

    await _tapText(tester, '내 기록');
    await _scrollTo(tester, find.text('시즌 합산: 330.0 kg'), delta: -200);
    expect(find.text('시즌 합산: 330.0 kg'), findsOneWidget);
    await _scrollTo(tester, find.text('참가 취소'), delta: -250);
    await _tapText(tester, '참가 취소');
    expect(repository.profile?.competitionOptedIn, isFalse);
    expect(find.text('시즌 참가하기'), findsOneWidget);

    final squat = await _liftCard(tester, '백 스쿼트');
    final submit =
        find.descendant(of: squat, matching: find.byType(FilledButton));
    expect(tester.widget<FilledButton>(submit).onPressed, isNull);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _tapText(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

Future<void> _scrollTo(WidgetTester tester, Finder target,
    {required double delta}) async {
  final scrollable = find.descendant(
    of: find.byType(ListView),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Scrollable && widget.axisDirection == AxisDirection.down,
    ),
  );
  await tester.scrollUntilVisible(target, delta, scrollable: scrollable);
  await tester.pumpAndSettle();
}

Future<Finder> _liftCard(WidgetTester tester, String name) async {
  final label = find.text(name);
  await _scrollTo(tester, label, delta: 250);
  return find.ancestor(of: label, matching: find.byType(Card));
}

Future<void> _submit(WidgetTester tester, String name, String weight) async {
  final card = await _liftCard(tester, name);
  final fields = find.descendant(of: card, matching: find.byType(TextField));
  await tester.enterText(fields.first, weight);
  await tester.enterText(fields.last, '3');
  final submit = find.descendant(of: card, matching: find.text('기록 제출'));
  await tester.ensureVisible(submit);
  await tester.tap(submit);
  await tester.pumpAndSettle();
}

class _PilotCompetition implements Big3CompetitionRepository {
  CompetitionProfile? profile;
  final submittedWeights = <String, double>{};
  final submittedReps = <int>[];
  final _bests = <String, double>{};

  @override
  Future<CompetitionSeason> fetchCurrentSeason() async => CompetitionSeason(
        id: 'pilot-season',
        slug: 'pilot-season',
        name: '합성 대회 시즌',
        startsAt: DateTime.utc(2026),
        endsAt: DateTime.utc(2027),
        isActive: true,
      );

  @override
  Future<CompetitionProfile?> fetchMyProfile() async => profile;

  @override
  Future<CompetitionProfile> optIn({String? displayAlias}) async =>
      profile = CompetitionProfile(
        displayAlias: displayAlias ?? 'Pilot-Default',
        competitionOptedIn: true,
        leaderboardOptIn: true,
      );

  @override
  Future<CompetitionProfile> setLeaderboardVisibility(
          {required bool visible}) async =>
      profile = CompetitionProfile(
        displayAlias: profile!.displayAlias,
        competitionOptedIn: true,
        leaderboardOptIn: visible,
      );

  @override
  Future<CompetitionProfile> optOut() async => profile = CompetitionProfile(
        displayAlias: profile!.displayAlias,
        competitionOptedIn: false,
        leaderboardOptIn: false,
      );

  @override
  Future<Big3Stats> submitLift(
      {required String liftType,
      required double weightKg,
      required int reps}) async {
    submittedWeights[liftType] = weightKg;
    submittedReps.add(reps);
    _bests[liftType] =
        double.parse((weightKg * (1 + reps / 30)).toStringAsFixed(2));
    return fetchMyStats();
  }

  @override
  Future<Big3Stats> fetchMyStats({String? seasonId}) async =>
      Big3Stats.fromBestsMap(_bests,
          total: _bests.length == 3
              ? _bests.values.reduce((a, b) => a + b)
              : null);

  @override
  Future<RankSummary> fetchMyRank({String? seasonId}) async {
    final stats = await fetchMyStats();
    final reason = profile?.competitionOptedIn != true
        ? 'not_opted_in'
        : profile?.leaderboardOptIn != true
            ? 'leaderboard_hidden'
            : !stats.isComplete
                ? 'incomplete_lifts'
                : null;
    return RankSummary(
      ranked: reason == null,
      rank: reason == null ? 1 : null,
      displayAlias: profile?.displayAlias,
      reason: reason,
      records: stats,
      totalParticipants: reason == null ? 1 : 0,
    );
  }

  @override
  Future<List<LeaderboardEntry>> fetchLeaderboard({
    String? seasonId,
    int limit = 50,
    int offset = 0,
  }) async {
    final rank = await fetchMyRank();
    if (!rank.ranked) return [];
    return [
      LeaderboardEntry(
        rank: rank.rank!,
        displayAlias: rank.displayAlias!,
        squat1rmKg: rank.records.squat1rmKg!,
        bench1rmKg: rank.records.bench1rmKg!,
        deadlift1rmKg: rank.records.deadlift1rmKg!,
        total1rmKg: rank.records.total1rmKg!,
      ),
    ];
  }
}
