import 'dart:io';

import 'package:gains_and_guide/core/config/app_config.dart';
import 'package:gains_and_guide/core/error/app_exception.dart';
import 'package:gains_and_guide/core/network/api_client.dart';
import 'package:gains_and_guide/features/big3_competition/data/big3_competition_repository_impl.dart';
import 'package:gains_and_guide/features/big3_competition/domain/models/big3_stats.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

Future<void> main(List<String> args) async {
  final uri = args.length == 1 ? Uri.tryParse(args.single) : null;
  if (uri == null ||
      uri.scheme != 'http' ||
      !(InternetAddress.tryParse(uri.host)?.isLoopback ?? false) ||
      !uri.hasPort ||
      uri.port <= 0 ||
      uri.port > 65535 ||
      uri.userInfo.isNotEmpty ||
      (uri.path.isNotEmpty && uri.path != '/') ||
      uri.hasQuery ||
      uri.hasFragment) {
    stderr.writeln('Usage: dart run apps/api/test/flutter_pilot.dart '
        'http://127.0.0.1:<port>');
    exitCode = 64;
    return;
  }

  final config = AppConfig(
    apiBaseUrl: uri.origin,
    defaultTimeout: const Duration(seconds: 10),
    supabaseUrl: '',
    supabaseAnonKey: '',
  );
  final clients = <ApiClient>[];
  ApiClient client([String? token]) {
    final api = ApiClient(
      config,
      httpClient: _PilotHttpClient(),
      extraHeaders:
          token == null ? null : () => {'Authorization': 'Bearer $token'},
    );
    clients.add(api);
    return api;
  }

  var stage = 'anonymous accounts';
  try {
    final auth = client();
    final first = await auth.post('/auth/anonymous', {});
    final second = await auth.post('/auth/anonymous', {});
    _check(first['subject'] != second['subject'] &&
        first['access_token'] != second['access_token']);
    final a = Big3CompetitionRepositoryImpl(client(_token(first)));
    final b = Big3CompetitionRepositoryImpl(client(_token(second)));

    stage = 'season and pre-participation state';
    final season = await a.fetchCurrentSeason();
    _check(season != null && season.isActive && season.id.isNotEmpty);
    final seasonId = season!.id;
    _check((await b.fetchCurrentSeason())?.id == seasonId);
    _check(
        await a.fetchMyProfile() == null && await b.fetchMyProfile() == null);
    _check((await a.fetchMyRank(seasonId: seasonId)).reason == 'not_opted_in');

    stage = 'participation and duplicate aliases';
    const aliasA = 'Pilot-Lifter-A';
    const aliasB = 'Pilot-Lifter-B';
    final optedIn = await a.optIn(displayAlias: aliasA);
    _check(optedIn.canSubmit &&
        optedIn.leaderboardOptIn &&
        optedIn.displayAlias == aliasA &&
        optedIn.optedInAt != null);
    await _expectStatus(409, () => b.optIn(displayAlias: aliasA.toLowerCase()));
    _check(await b.fetchMyProfile() == null);
    _check((await b.optIn(displayAlias: aliasB)).displayAlias == aliasB);
    _check(
        (await a.fetchMyRank(seasonId: seasonId)).reason == 'incomplete_lifts');

    stage = 'lift submissions and personal records';
    await _lifts(a, squat: 100, bench: 70, deadlift: 130);
    _checkStats(await a.fetchMyStats(seasonId: seasonId), 110, 77, 143);
    final empty = await b.fetchMyStats(seasonId: seasonId);
    _check(empty.squat1rmKg == null &&
        empty.bench1rmKg == null &&
        empty.deadlift1rmKg == null &&
        empty.total1rmKg == null);
    await _lifts(b, squat: 80, bench: 60, deadlift: 110);
    _checkStats(await b.fetchMyStats(seasonId: seasonId), 88, 66, 121);
    _checkStats(await a.fetchMyStats(seasonId: seasonId), 110, 77, 143);

    stage = 'private ranks and public leaderboard';
    final rankA = await a.fetchMyRank(seasonId: seasonId);
    final rankB = await b.fetchMyRank(seasonId: seasonId);
    _check(rankA.ranked &&
        rankA.rank == 1 &&
        rankA.displayAlias == aliasA &&
        rankA.totalParticipants == 2);
    _checkStats(rankA.records, 110, 77, 143);
    _check(rankB.ranked &&
        rankB.rank == 2 &&
        rankB.displayAlias == aliasB &&
        rankB.totalParticipants == 2);
    final board = await b.fetchLeaderboard(seasonId: seasonId);
    _check(board.length == 2 &&
        board.first.displayAlias == aliasA &&
        board.first.total1rmKg == 330 &&
        board.last.displayAlias == aliasB &&
        board.last.total1rmKg == 275);

    stage = 'leaderboard opt-out and retained private records';
    final hidden = await a.setLeaderboardVisibility(visible: false);
    _check(hidden.canSubmit && !hidden.leaderboardOptIn);
    final hiddenRank = await a.fetchMyRank(seasonId: seasonId);
    _check(!hiddenRank.ranked && hiddenRank.reason == 'leaderboard_hidden');
    _checkStats(await a.fetchMyStats(seasonId: seasonId), 110, 77, 143);
    final hiddenBoard = await b.fetchLeaderboard(seasonId: seasonId);
    _check(hiddenBoard.length == 1 &&
        hiddenBoard.single.displayAlias == aliasB &&
        hiddenBoard.single.rank == 1);

    stage = 'participation opt-out and rejoin';
    final optedOut = await a.optOut();
    _check(!optedOut.canSubmit &&
        !optedOut.leaderboardOptIn &&
        optedOut.optedInAt == null);
    _check((await a.fetchMyRank(seasonId: seasonId)).reason == 'not_opted_in');
    await _expectStatus(
        400, () => a.submitLift(liftType: 'squat', weightKg: 100, reps: 3));
    _check((await b.fetchMyProfile())?.competitionOptedIn == true);
    final rejoined = await a.optIn();
    _check(rejoined.canSubmit &&
        rejoined.leaderboardOptIn &&
        rejoined.displayAlias == aliasA);
    _check((await a.fetchMyRank(seasonId: seasonId)).rank == 1);
    _checkStats(await a.fetchMyStats(seasonId: seasonId), 110, 77, 143);

    stdout.writeln('Flutter pilot passed for two synthetic accounts. '
        'Verified season, participation, duplicate alias, three lifts, records, '
        'rank, leaderboard privacy, account isolation, opt-out and rejoin.');
  } on ServerException catch (error) {
    stderr.writeln(
        'Flutter pilot failed during $stage (HTTP ${error.statusCode}).');
    exitCode = 1;
  } catch (error) {
    stderr
        .writeln('Flutter pilot failed during $stage (${error.runtimeType}).');
    exitCode = 1;
  } finally {
    for (final api in clients) {
      api.dispose();
    }
  }
}

String _token(Map<String, dynamic> response) {
  final token = response['access_token'];
  _check(response['token_type'] == 'bearer' &&
      response['subject'] is String &&
      token is String &&
      token.isNotEmpty);
  return token as String;
}

void _check(bool condition) {
  if (!condition) throw StateError('Pilot expectation failed');
}

Future<void> _expectStatus(
    int status, Future<Object?> Function() action) async {
  try {
    await action();
  } on ServerException catch (error) {
    if (error.statusCode == status) return;
    rethrow;
  }
  throw StateError('Expected HTTP request to fail');
}

Future<void> _lifts(
  Big3CompetitionRepositoryImpl repository, {
  required double squat,
  required double bench,
  required double deadlift,
}) async {
  await repository.submitLift(liftType: 'squat', weightKg: squat, reps: 3);
  await repository.submitLift(liftType: 'bench', weightKg: bench, reps: 3);
  _check((await repository.submitLift(
    liftType: 'deadlift',
    weightKg: deadlift,
    reps: 3,
  ))
      .isComplete);
}

void _checkStats(Big3Stats stats, double squat, double bench, double deadlift) {
  _check(stats.isComplete &&
      stats.squat1rmKg == squat &&
      stats.bench1rmKg == bench &&
      stats.deadlift1rmKg == deadlift &&
      stats.total1rmKg == squat + bench + deadlift);
}

class _PilotHttpClient extends http.BaseClient {
  final _delegate = IOClient(HttpClient()..findProxy = (_) => 'DIRECT');

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.followRedirects = false;
    return _delegate.send(request);
  }

  @override
  void close() => _delegate.close();
}
