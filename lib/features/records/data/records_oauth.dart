import 'dart:async';
import 'dart:convert';

import 'package:app_links/app_links.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config/api_origin.dart';
import 'records_api.dart';

const recordsCallback = 'com.gainsandguide.records://auth/callback';

// Supabase adds "scopes" to the defaults, including account_email. Kakao's
// singular scope must explicitly override all three defaults (KOE205).
const _kakaoScope = '';

enum RecordsProvider {
  google('google', 'Google', 'accounts.google.com',
      {'/o/oauth2/auth', '/o/oauth2/v2/auth'}),
  kakao('kakao', '카카오', 'kauth.kakao.com', {'/oauth/authorize'}),
  naver('custom:naver', '네이버', 'nid.naver.com',
      {'/oauth2.0/authorize', '/oauth2/authorize'});

  const RecordsProvider(this.id, this.label, this.host, this.paths);
  final String id, label, host;
  final Set<String> paths;

  bool allows(Uri uri) {
    if (uri.scheme != 'https' ||
        uri.authority != host ||
        !paths.contains(uri.path) ||
        uri.hasFragment) {
      return false;
    }
    final params = uri.queryParametersAll;
    String? single(String key) =>
        params[key]?.length == 1 ? params[key]?.single : null;
    return single('redirect_uri') == '$recordsUrl/auth/v1/callback' &&
        single('response_type') == 'code' &&
        (this != kakao ||
            (!params.containsKey('scopes') &&
                (!params.containsKey('scope') ||
                    single('scope') == _kakaoScope))) &&
        (single('client_id')?.isNotEmpty ?? false) &&
        (single('state')?.isNotEmpty ?? false);
  }
}

final recordsWeb = _recordsWebOrigin();

String _recordsWebOrigin() {
  const value = String.fromEnvironment('GG_RECORDS_WEB_ORIGIN',
      defaultValue: 'https://gains-and-guide.vercel.app');
  final origin = parseWorkerApiOrigin(value, setting: 'GG_RECORDS_WEB_ORIGIN');
  return origin.isEmpty ? 'https://gains-and-guide.vercel.app/' : '$origin/';
}

List<RecordsProvider> configuredProviders(Object? external) {
  if (external is! Map) return const [];
  // The records project has custom:naver enabled, but the public settings
  // endpoint on some Auth versions only serializes built-in providers.
  return RecordsProvider.values
      .where((p) =>
          external[p.id] == true ||
          (p == RecordsProvider.naver &&
              !external.containsKey(p.id) &&
              external['email'] is bool))
      .toList();
}

final availableLogins =
    FutureProvider.autoDispose<List<RecordsProvider>>((ref) async {
  if (localRecordsMode) return const [];
  final response = await http.get(Uri.parse('$recordsUrl/auth/v1/settings'),
      headers: {'apikey': recordsKey}).timeout(const Duration(seconds: 8));
  if (response.statusCode != 200) return const [];
  return configuredProviders(jsonDecode(response.body)['external']);
});

String recordsAccountLabel(User user) {
  final email = user.email?.trim();
  if (email != null && email.isNotEmpty) return email;
  final provider = user.appMetadata['provider'];
  final name = RecordsProvider.values
      .where((p) => provider == p.id || provider == p.name)
      .firstOrNull
      ?.label;
  final id = user.id.length > 8 ? user.id.substring(0, 8) : user.id;
  return '${name ?? '연결된 계정'} · $id';
}

class RecordsLoginIssue implements Exception {
  const RecordsLoginIssue(this.message);
  final String message;
}

final recordsLoginFactory =
    Provider<RecordsLogin Function()>((ref) => () => RecordsLogin(
          links: AppLinks().uriLinkStream,
          open: (url) => launchUrl(url, mode: LaunchMode.externalApplication),
          client: http.Client(),
        ));

/// One verifier and one listener per attempt. A late response from a cancelled
/// attempt never signs the records client (or the app's primary client) in.
class RecordsLogin {
  RecordsLogin({required this.links, required this.open, required this.client});
  final Stream<Uri> links;
  final Future<bool> Function(Uri) open;
  final http.Client client;
  final _callback = Completer<Uri?>();
  bool _cancelled = false;
  StreamSubscription<Uri>? _listener;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    if (!_callback.isCompleted) _callback.complete(null);
    _listener?.cancel();
    client.close();
  }

  Future<Uri> _authorize(GoTrueClient auth, RecordsProvider provider) async {
    // GoTrue 2.19 has no custom enum. It applies queryParams after the enum.
    // Only this fixed provider list can supply the override.
    final request = await auth.getOAuthSignInUrl(
      provider: provider == RecordsProvider.kakao
          ? OAuthProvider.kakao
          : OAuthProvider.google,
      redirectTo: recordsCallback,
      queryParams: {
        'provider': provider.id,
        'skip_http_redirect': 'true',
        if (provider == RecordsProvider.kakao) 'scope': _kakaoScope,
        if (provider == RecordsProvider.naver) 'scopes': 'openid',
      },
    );
    final target = Uri.parse(request.url);
    if (target.origin != recordsUrl ||
        target.path != '/auth/v1/authorize' ||
        target.queryParameters['redirect_to'] != recordsCallback ||
        target.queryParameters['provider'] != provider.id ||
        target.queryParameters['code_challenge_method'] != 's256' ||
        target.queryParameters['code_challenge'] == null ||
        (provider == RecordsProvider.kakao &&
            (target.queryParametersAll['scope']?.length != 1 ||
                target.queryParameters['scope'] != _kakaoScope ||
                target.queryParameters.containsKey('scopes'))) ||
        target.queryParameters['skip_http_redirect'] != 'true') {
      throw const FormatException();
    }
    final req = http.Request('GET', target)
      ..followRedirects = false
      ..headers.addAll({'apikey': recordsKey, 'Accept': 'application/json'});
    final response = await http.Response.fromStream(await client.send(req));
    if (const {400, 404, 422}.contains(response.statusCode)) {
      throw RecordsLoginIssue(
          '${provider.label} 로그인이 아직 설정되지 않았어요. 이메일로 로그인해 주세요.');
    }
    final location = switch (response.statusCode) {
      302 => response.headers['location'],
      200 => jsonDecode(utf8.decode(response.bodyBytes))['url'] as String?,
      _ => null,
    };
    if (location == null) throw const FormatException();
    final url = Uri.parse(location);
    if (!provider.allows(url)) throw const FormatException();
    if (provider == RecordsProvider.kakao &&
        url.queryParameters.containsKey('scope')) {
      // Kakao's normal authorization request needs no extra consent parameter.
      return url.replace(
          queryParameters: {...url.queryParametersAll}..remove('scope'));
    }
    return url;
  }

  void _receive(Uri uri) {
    if (_callback.isCompleted ||
        uri.scheme != 'com.gainsandguide.records' ||
        uri.authority != 'auth' ||
        uri.path != '/callback') {
      return;
    }
    _callback.complete(uri);
  }

  Future<Session?> start(RecordsProvider provider) async {
    final auth = GoTrueClient(
      url: '$recordsUrl/auth/v1',
      headers: {'apikey': recordsKey},
      autoRefreshToken: false,
      asyncStorage: RecordsAuthStorage(),
      httpClient: client,
    );
    try {
      final url =
          await _authorize(auth, provider).timeout(const Duration(seconds: 12));
      if (_cancelled) return null;
      _listener = links.listen(_receive, onError: (Object _) {
        if (!_callback.isCompleted) _callback.complete(null);
      });
      if (!await open(url).timeout(const Duration(seconds: 10))) {
        throw const RecordsLoginIssue('로그인 브라우저를 열지 못했어요. 기본 브라우저를 확인해 주세요.');
      }
      final uri = await _callback.future.timeout(const Duration(minutes: 5));
      if (_cancelled || uri == null) return null;
      final params = uri.queryParametersAll;
      final fragment = Uri.splitQueryString(uri.fragment);
      final reason = uri.queryParameters['error'] ?? fragment['error'];
      if (reason == 'access_denied') return null;
      if (reason != null ||
          params.containsKey('error_code') ||
          fragment.containsKey('error_code')) {
        throw RecordsLoginIssue(
            '${provider.label} 인증을 완료하지 못했어요. 계정의 이용 권한과 로그인 설정을 확인하세요.');
      }
      final codes = params['code'];
      if (uri.hasFragment ||
          codes == null ||
          codes.length != 1 ||
          codes.single.trim().isEmpty ||
          codes.single.length > 1024) {
        throw const FormatException();
      }
      final result = await auth
          .exchangeCodeForSession(codes.single)
          .timeout(const Duration(seconds: 20));
      return _cancelled ? null : result.session;
    } on TimeoutException {
      throw const RecordsLoginIssue('로그인 시간이 지났어요. 다시 시도해 주세요.');
    } on RecordsLoginIssue {
      rethrow;
    } catch (_) {
      if (_cancelled) return null;
      throw const RecordsLoginIssue('로그인을 마치지 못했어요. 연결을 확인하고 다시 시도해 주세요.');
    } finally {
      cancel();
      auth.dispose();
    }
  }
}
