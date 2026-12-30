import 'dart:convert';
import 'package:url_launcher/url_launcher.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/providers/repository_providers.dart';
import '../../nutrition/application/nutrition_providers.dart';
import '../../workout_review/application/session_review_providers.dart';
import '../data/records_api.dart';
import '../data/records_sync.dart';
import '../data/records_oauth.dart';
import '../data/local_records.dart';
import 'social_mark.dart';
import 'body_transfer.dart';

class RecordsScreen extends ConsumerWidget {
  const RecordsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final owner = ref.watch(userIdentityProvider).userId;
    return _Exchange(
        key: ValueKey(owner),
        owner: owner,
        providers: ref.watch(availableLogins).asData?.value ?? const [],
        client: ref.watch(recordsClientProvider));
  }
}

class _Exchange extends ConsumerStatefulWidget {
  final String owner;
  final SupabaseClient client;
  final List<RecordsProvider> providers;
  const _Exchange(
      {required super.key,
      required this.owner,
      required this.providers,
      required this.client});
  @override
  ConsumerState<_Exchange> createState() => _ExchangeState();
}

class _ExchangeState extends ConsumerState<_Exchange> {
  final email = TextEditingController();
  final password = TextEditingController();
  final store = LocalRecords(DatabaseHelper.instance);
  bool busy = false, signup = false, visible = false;
  RecordsLogin? _login;
  RecordsProvider? _provider;
  DateTime selected = DateTime.now();
  String get date => nutritionDateKey(selected);
  String note = '';
  Map<String, Transfer>? local, cloud;
  SupabaseClient get api => widget.client;
  bool get current =>
      mounted && ref.read(userIdentityProvider).userId == widget.owner;

  @override
  void dispose() {
    _login?.cancel();
    email.dispose();
    password.dispose();
    super.dispose();
  }

  void _cancelLogin() {
    _login?.cancel();
    setState(() {
      _login = null;
      _provider = null;
      busy = false;
      note = '로그인을 취소했어요. 다시 시도할 수 있어요.';
    });
  }

  Future<void> _socialLogin(RecordsProvider provider) async {
    if (busy || !current || api.auth.currentUser != null) return;
    final attempt = ref.read(recordsLoginFactory)();
    final client = api;
    bool active() => current && _login == attempt && api == client;
    FocusScope.of(context).unfocus();
    password.clear();
    setState(() {
      _login = attempt;
      _provider = provider;
      busy = true;
      note = '';
    });
    try {
      final session = await attempt.start(provider);
      if (!active() || api.auth.currentUser != null) return;
      if (session == null) {
        note = '로그인을 취소했어요. 다시 시도할 수 있어요.';
        return;
      }
      if (session.isExpired) throw const FormatException();
      final credentials = session.toJson()
        ..remove('provider_token')
        ..remove('provider_refresh_token');
      await client.auth.recoverSession(jsonEncode(credentials));
      if (!active()) return;
      local = cloud = null;
      email.clear();
    } on RecordsLoginIssue catch (error) {
      if (active()) note = error.message;
    } catch (_) {
      if (active()) note = '로그인을 마치지 못했어요. 다시 시도해 주세요.';
    } finally {
      if (active()) {
        setState(() {
          _login = null;
          _provider = null;
          busy = false;
        });
      }
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (busy || !current) return;
    setState(() {
      busy = true;
      note = '';
    });
    try {
      await action();
    } on AuthException catch (e) {
      note = switch (e.code) {
        'email_not_confirmed' => '먼저 이메일을 인증해 주세요. 인증 메일을 다시 받을 수 있어요.',
        'over_email_send_rate_limit' ||
        'over_request_rate_limit' =>
          '요청이 많아요. 잠시 후 다시 시도하세요.',
        'weak_password' => '더 긴 비밀번호에 문자와 숫자를 섞어 주세요.',
        _ => '계정 정보와 이메일 인증을 확인한 뒤 다시 시도해 주세요.',
      };
    } on PostgrestException catch (e) {
      local = cloud = null;
      note = e.code == 'PT409' || e.code == '40001'
          ? '기록이 바뀌었어요. 다시 비교해 주세요.'
          : '서버가 요청을 처리하지 못했어요. 다시 비교해 주세요.';
    } on StateError {
      local = cloud = null;
      note = '기기에 같은 기록이 있거나 내용이 바뀌었어요. 다시 비교해 주세요.';
    } catch (_) {
      local = cloud = null;
      note = '연결 또는 기록을 확인할 수 없어요. 다시 비교해 주세요.';
    } finally {
      if (current) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  String? get confirmUrl =>
      localRecordsMode ? null : '$recordsWeb?records_confirm=1';

  Future<void> resend() async {
    final address = email.text.trim();
    password.clear();
    if (!address.contains('@')) {
      note = '인증 메일을 받을 이메일 주소를 입력하세요.';
      return;
    }
    await api.auth.resend(
        type: OtpType.signup, email: address, emailRedirectTo: confirmUrl);
    note = '인증이 필요한 계정이면 메일이 발송됩니다. 스팸함도 확인하세요.';
  }

  Future<void> login() async {
    final address = email.text.trim();
    final secret = password.text;
    password.clear();
    if (!address.contains('@') || secret.isEmpty) {
      note = '이메일과 비밀번호를 입력하세요.';
      return;
    }
    if (signup) {
      if (secret.length < 8) {
        note = '가입용 비밀번호는 8자 이상 입력하세요.';
        return;
      }
      await api.auth.signUp(
          email: address, password: secret, emailRedirectTo: confirmUrl);
      signup = false;
      note = api.auth.currentSession == null
          ? '받은 메일에서 인증을 마치고 같은 계정으로 로그인해 주세요.'
          : '';
    } else {
      await api.auth.signInWithPassword(email: address, password: secret);
    }
  }

  Future<void> compare() async {
    final user = api.auth.currentUser!.id;
    local = cloud = null;
    final remote = await readRecords(api, date);
    if (!current || api.auth.currentUser?.id != user) return;
    final here = await store.read(widget.owner, date);
    if (!current || api.auth.currentUser?.id != user) return;
    cloud = {for (final row in remote) recordKey(row): row};
    local = {for (final row in here) recordKey(row): row};
  }

  Future<void> copy(String key, bool upload) async {
    final here = local?[key], there = cloud?[key];
    final user = api.auth.currentUser!;
    final item = (upload ? here : there)!;
    final previous = upload ? there : here;
    final action = upload ? '계정에 보내기' : '기기에 가져오기';
    final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: Text(action),
                content: SingleChildScrollView(
                    child: Text([
                  recordsAccountLabel(user),
                  if (item['kind'] != 'goal') date,
                  describeRecord(item),
                  if (previous != null) '대상에 있는 같은 기록을 선택한 내용으로 바꿉니다.',
                  if (!upload) '가져온 기록은 로그아웃 후에도 이 기기에 남습니다.'
                ].join('\n'))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('취소')),
                  FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(action))
                ]));
    if (ok != true || !current || api.auth.currentUser?.id != user.id) return;
    if (upload) {
      await sendRecord(api, item, there?['version'] as int? ?? 0);
    } else {
      await store.importRecord(widget.owner, item, expectedLocal: here ?? {});
      if (!current) return;
      ref.read(nutritionRevisionProvider.notifier).state++;
      ref.read(sessionReviewRevisionProvider.notifier).state++;
    }
    if (!current || api.auth.currentUser?.id != user.id) return;
    await ref.read(recordsSyncProvider).acknowledge(item,
        upload ? (there?['version'] as int? ?? 0) + 1 : item['version'] as int);
    if (!current) return;
    await compare();
    note = upload ? '계정에 저장했어요. 웹에서 같은 날짜를 비교해 주세요.' : '기기에 저장했어요.';
  }

  Future<void> toggleSync(bool value) async {
    final sync = ref.read(recordsSyncProvider);
    if (!value) return run(sync.stop);
    final user = api.auth.currentUser!;
    bool history = false;
    final ok = await showDialog<bool>(
        context: context,
        builder: (context) => StatefulBuilder(
            builder: (context, change) => AlertDialog(
                    title: const Text('웹 자동 동기화 켜기'),
                    content: SingleChildScrollView(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(
                          '${recordsAccountLabel(user)} 계정으로 이 기기의 완료한 근력 운동, 식사, 섭취 목표를 보냅니다. 앱에 로그인 상태를 저장합니다. 삭제는 전송하지 않습니다.'),
                      CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: history,
                          title: const Text('기존 기록도 함께 보내기'),
                          subtitle: const Text(
                              '이 기기에 직접 가져온 기록도 포함됩니다. 본인 기록만 있는지 확인하세요.'),
                          onChanged: (v) => change(() => history = v ?? false))
                    ])),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(context, false),
                          child: const Text('취소')),
                      FilledButton(
                          onPressed: () => Navigator.pop(context, true),
                          child: const Text('켜기'))
                    ])));
    if (ok == true && current && api.auth.currentUser?.id == user.id) {
      await run(() => sync.start(history));
    }
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(recordsSyncProvider);
    final user = api.auth.currentUser;
    final keys = {...?local?.keys, ...?cloud?.keys};
    final theme = Theme.of(context);
    return Scaffold(
        appBar: AppBar(title: const Text('웹과 앱 연결')),
        body: SafeArea(
            child: ListView(padding: const EdgeInsets.all(20), children: [
          Text('같은 계정으로 기록 옮기기', style: theme.textTheme.titleLarge),
          const SizedBox(height: 10),
          const Text(localRecordsMode
              ? '로컬 테스트용입니다. 가상 계정과 예시 기록만 사용하세요. 개인 기록은 여기에서 보이지 않아요.'
              : '같은 계정으로 로그인하고 웹 자동 동기화를 켜세요. 신체·활동·유산소 기록은 항목별로 동의할 때만 보냅니다.'),
          const SizedBox(height: 16),
          if (sync.restoring)
            const LinearProgressIndicator()
          else if (user == null) ...[
            if (sync.status.isNotEmpty) Text(sync.status),
            TextField(
                controller: email,
                enabled: !busy,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                decoration: const InputDecoration(labelText: '이메일')),
            const SizedBox(height: 12),
            TextField(
                controller: password,
                enabled: !busy,
                obscureText: !visible,
                onSubmitted: (_) => run(login),
                enableSuggestions: false,
                autocorrect: false,
                decoration: InputDecoration(
                    labelText: '비밀번호',
                    hintText: signup ? '8자 이상' : null,
                    suffixIcon: IconButton(
                        tooltip: visible ? '비밀번호 숨기기' : '비밀번호 보기',
                        onPressed: busy
                            ? null
                            : () => setState(() => visible = !visible),
                        icon: Icon(visible
                            ? Icons.visibility_off
                            : Icons.visibility)))),
            const SizedBox(height: 16),
            FilledButton(
                onPressed: busy ? null : () => run(login),
                child: Text(signup
                    ? (localRecordsMode ? '테스트 계정 만들기' : '인증 메일 받기')
                    : '로그인')),
            TextButton(
                onPressed: busy
                    ? null
                    : () => setState(() {
                          signup = !signup;
                          visible = false;
                          note = '';
                          password.clear();
                        }),
                child: Text(signup ? '로그인으로 돌아가기' : '이메일로 가입하기')),
            if (!signup) ...[
              if (!localRecordsMode)
                Wrap(alignment: WrapAlignment.center, children: [
                  TextButton(
                      onPressed: busy ? null : () => run(resend),
                      child: const Text('인증 메일 재발송')),
                  TextButton(
                      onPressed: busy
                          ? null
                          : () => run(() async {
                                password.clear();
                                if (!await launchUrl(
                                    Uri.parse('$recordsWeb?records_reset=1'),
                                    mode: LaunchMode.externalApplication)) {
                                  note = '웹 프로필에서 비밀번호 재설정을 선택하세요.';
                                }
                              }),
                      child: const Text('비밀번호 재설정')),
                ]),
              if (note.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Semantics(liveRegion: true, child: Text(note)),
                ),
            ],
            if (!signup && widget.providers.isNotEmpty) ...[
              const SizedBox(height: 8),
              const Row(children: [
                Expanded(child: Divider()),
                Padding(
                    padding: EdgeInsets.symmetric(horizontal: 12),
                    child: Text('또는 간편 로그인')),
                Expanded(child: Divider()),
              ]),
              const SizedBox(height: 16),
              if (_provider != null) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 12),
                Text('${_provider!.label} 로그인을 브라우저에서 마쳐 주세요.'),
                TextButton(
                    onPressed: _cancelLogin, child: const Text('로그인 취소')),
              ],
              for (final provider in widget.providers)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _SocialButton(
                    provider: provider,
                    onPressed: busy ? null : () => _socialLogin(provider),
                  ),
                ),
            ],
          ] else ...[
            Text(recordsAccountLabel(user)),
            SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('웹 자동 동기화'),
                subtitle: Text(
                    sync.enabled ? sync.status : '앱에서 저장한 기록을 웹에 자동으로 표시합니다.'),
                value: sync.enabled,
                onChanged: busy ? null : toggleSync),
            if (!localRecordsMode)
              BodyTransfer(key: ValueKey(user.id), owner: widget.owner, api: api),
            TextButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                          local = cloud = null;
                          email.clear();
                          visible = false;
                          if (sync.enabled) await sync.stop();
                          await api.auth.signOut(scope: SignOutScope.local);
                        }),
                child: const Text('로그아웃')),
            OutlinedButton.icon(
                icon: const Icon(Icons.calendar_month),
                onPressed: busy
                    ? null
                    : () async {
                        final picked = await showDatePicker(
                            context: context,
                            initialDate: selected,
                            firstDate: DateTime(1900),
                            lastDate: DateTime(2200, 12, 31));
                        if (picked != null && current) {
                          setState(() {
                            selected = picked;
                            local = cloud = null;
                            note = '';
                          });
                        }
                      },
                label: Text(date)),
            FilledButton(
                onPressed: busy ? null : () => run(compare),
                child: const Text('기록 비교')),
          ],
          if (busy && _provider == null) const LinearProgressIndicator(),
          if ((user != null || signup) && note.isNotEmpty)
            Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(note)),
          if (user != null && cloud != null) ...[
            if (keys.isEmpty) const Text('이 날짜에는 옮길 기록이 없어요.'),
            for (final k in keys) itemCard(k),
          ]
        ])));
  }

  Widget itemCard(String key) {
    final here = local?[key], there = cloud?[key];
    final locked = here != null && there != null && here['kind'] == 'workout';
    final identical =
        here != null && there != null && sameRecordData(here, there);
    return Card(
        child: Padding(
            padding: const EdgeInsets.all(14),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (here != null) Text('기기 · ${describeRecord(here)}'),
              if (there != null) Text('계정 · ${describeRecord(there)}'),
              if (locked) const Text('양쪽에 있는 운동은 중복 저장하지 않아요.'),
              if (identical && !locked) const Text('양쪽 기록이 일치해요.'),
              if (!locked && !identical)
                Wrap(spacing: 8, children: [
                  if (here != null)
                    TextButton(
                        onPressed:
                            busy ? null : () => run(() => copy(key, true)),
                        child: const Text('계정에 보내기')),
                  if (there != null)
                    TextButton(
                        onPressed:
                            busy ? null : () => run(() => copy(key, false)),
                        child: const Text('기기에 가져오기')),
                ])
            ])));
  }
}

class _SocialButton extends StatelessWidget {
  const _SocialButton({required this.provider, required this.onPressed});

  final RecordsProvider provider;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final (background, foreground, label) = switch (provider) {
      RecordsProvider.google => (
          Colors.white,
          const Color(0xff1f1f1f),
          'Google 계정으로 로그인'
        ),
      RecordsProvider.kakao => (
          const Color(0xfffee500),
          const Color(0xff191919),
          '카카오 로그인'
        ),
      RecordsProvider.naver => (
          const Color(0xff03c75a),
          Colors.white,
          '네이버 로그인'
        ),
    };
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        foregroundColor: foreground,
        backgroundColor: background,
        minimumSize: const Size.fromHeight(48),
        side: provider == RecordsProvider.google
            ? const BorderSide(color: Color(0xff747775))
            : BorderSide.none,
      ),
      child: Row(children: [
        CustomPaint(size: const Size.square(20), painter: SocialMark(provider)),
        const SizedBox(width: 8),
        Expanded(child: Text(label, textAlign: TextAlign.center)),
        const SizedBox(width: 28),
      ]),
    );
  }
}
