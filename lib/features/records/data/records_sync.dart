import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/providers/repository_providers.dart';
import 'records_api.dart';
import 'records_outbox.dart';
import 'health_auto.dart';

// Do not create an auth client or run a refresh timer at startup on devices
// that never opted into sync. Opening the records screen still starts it.
final restoreRecordsProvider = FutureProvider<void>((ref) async {
  final owner = ref.watch(userIdentityProvider.select((value) => value.userId));
  var active = true;
  ref.onDispose(() => active = false);
  final saved = await RecordsSync._storage
      .containsKey(key: RecordsSync._storageKey(owner))
      .catchError((_) => false);
  if (active && saved) ref.read(recordsSyncProvider.notifier);
});

final recordsSyncProvider = ChangeNotifierProvider((ref) {
  final owner = ref.watch(userIdentityProvider.select((value) => value.userId));
  return RecordsSync(ref.watch(recordsClientProvider), owner);
});

class RecordsSync extends ChangeNotifier with WidgetsBindingObserver {
  RecordsSync(this.client, this.owner) {
    WidgetsBinding.instance.addObserver(this);
    _events = client.auth.onAuthStateChange.listen((event) {
      if (_disposed) return;
      final session = event.session;
      if (_queue != null && event.event != AuthChangeEvent.initialSession) {
        if (session?.user.id != _queue!.account) {
          unawaited(stop().catchError((_) {}));
        } else if (session != null) {
          unawaited(_remember(session).catchError((_) {
            _show('로그인 저장 실패 · 다음 실행 시 다시 연결하세요.');
          }));
        }
      }
      notifyListeners();
    }, onError: (Object error) {});
    unawaited(_restore());
  }

  final SupabaseClient client;
  final String owner;
  static const _storage = FlutterSecureStorage(
      aOptions: AndroidOptions(encryptedSharedPreferences: true));
  static String _storageKey(String owner) => 'records.sync.$recordsUrl.$owner';
  String get _key => _storageKey(owner);
  late final StreamSubscription<AuthState> _events;
  Timer? _timer;
  RecordsOutbox? _queue;
  bool _disposed = false, _busy = false, restoring = true;
  String status = '';
  bool _full = false;
  bool get fullHistory => enabled && _full;
  DateTime? _healthChecked;
  int? _healthChanges;
  bool get enabled =>
      _queue != null && client.auth.currentUser?.id == _queue!.account;
  Future<void> _writes = Future.value();

  Future<void> _remember(Session? session) {
    final value = session == null
        ? null
        : jsonEncode(session.toJson()
          ..['gg_history_consent_v1'] =
              _full && session.user.id == _queue?.account
                  ? session.user.id
                  : null
          ..remove('provider_token')
          ..remove('provider_refresh_token'));
    return _writes = _writes.catchError((_) {}).then((_) => value == null
        ? _storage.delete(key: _key)
        : _storage.write(key: _key, value: value));
  }

  Future<void> _restore() async {
    try {
      final value = await _storage.read(key: _key);
      if (_disposed || client.auth.currentSession != null || value == null) {
        return;
      }
      final stored = jsonDecode(value) as Map<String, dynamic>;
      final consent = stored.remove('gg_history_consent_v1');
      final previous = Session.fromJson(stored);
      if (previous == null) return;
      final binding =
          RecordsOutbox(DatabaseHelper.instance, owner, previous.user.id);
      if (!await binding.linked() ||
          _disposed ||
          client.auth.currentSession != null) {
        return;
      }
      final result = await client.auth.recoverSession(jsonEncode(stored));
      if (!_disposed && result.session?.user.id == previous.user.id) {
        await start(consent == previous.user.id && !localRecordsMode);
      }
    } catch (_) {
      // An offline start must not delete the queue or the stored session.
      status = '연결을 복원하지 못했어요. 같은 계정으로 다시 연결하세요.';
    } finally {
      restoring = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> start(bool history) async {
    final session = client.auth.currentSession!;
    final queue =
        RecordsOutbox(DatabaseHelper.instance, owner, session.user.id);
    await queue.enable(includeHistory: history);
    if (_disposed || client.auth.currentUser?.id != queue.account) {
      await queue.disable();
      return;
    }
    _queue = queue;
    _full = history && !localRecordsMode;
    _healthChecked = null;
    _healthChanges = null;
    try {
      await _remember(client.auth.currentSession!);
    } catch (_) {
      _queue = null;
      await queue.disable();
      rethrow;
    }
    if (_disposed || _queue != queue) return;
    _show(history ? '기존 기록과 새 기록을 확인하고 있어요.' : '새 기록을 확인하고 있어요.');
    _schedule();
  }

  void _show(String message) {
    if (_disposed || message == status) return;
    status = message;
    notifyListeners();
  }

  void _schedule() {
    _timer?.cancel();
    if (!enabled || _disposed) return;
    _timer = Timer.periodic(const Duration(seconds: 8), (_) => sync());
    unawaited(sync());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _healthChecked = null;
      _schedule();
    } else {
      _timer?.cancel();
    }
  }

  Future<void> sync() async {
    if (_busy || !enabled || _disposed) return;
    _busy = true;
    final queue = _queue!;
    bool active() => !_disposed && _queue == queue && enabled;
    // Pin the bearer to this owner even if the auth client changes mid-request.
    SupabaseClient? pinned;
    SupabaseClient transport() => pinned ??=
            SupabaseClient(recordsUrl, recordsKey, accessToken: () async {
          final session = client.auth.currentSession;
          if (!active() ||
              session == null ||
              session.user.id != queue.account ||
              session.isExpired) {
            throw StateError('session');
          }
          return session.accessToken;
        });
    try {
      if (client.auth.currentSession?.isExpired == true) {
        await client.auth.refreshSession();
        if (!active()) return;
      }
      final result = await queue.flush(
          active: active,
          read: (d) => readRecords(transport(), d),
          save: (item, version) => sendRecord(transport(), item, version));
      if (!active()) return;
      int remaining = result.pending;
      if (_full) {
        final db = await DatabaseHelper.instance.database;
        final changes = (await db.rawQuery('SELECT total_changes() AS n'))
            .single['n'] as int;
        if (!active()) return;
        if (_healthChanges != changes ||
            _healthChecked == null ||
            DateTime.now().difference(_healthChecked!) >=
                const Duration(minutes: 2)) {
          final health = await syncHealthAuto(db, owner, queue.account,
              current: active,
              save: (params) => transport()
                  .rpc('save_health_record_v1', params: params)
                  .timeout(const Duration(seconds: 20)));
          if (!active()) return;
          remaining += health.pending;
          _healthChanges = changes;
          _healthChecked = health.pending == 0 ? DateTime.now() : null;
        }
      }
      final day = result.conflict;
      _show(day != null
          ? '${day == "1970-01-01" ? "섭취 목표" : day} 기록 확인 필요 · 기록 비교에서 확인하세요.'
          : remaining > 0
              ? '자동 연동 중 · 남은 기록 $remaining건'
              : _full
                  ? '전체 기록 자동 연동 중 · 전송 대기 없음'
                  : '새 기록만 자동 연동 중');
    } catch (_) {
      if (active()) _show('전송 대기 중 · 연결되면 다시 시도합니다.');
    } finally {
      _busy = false;
      await pinned?.dispose();
    }
  }

  Future<void> acknowledge(Transfer item, int version) async {
    if (enabled) await _queue!.acknowledge(item, version);
  }

  Future<void> stop() async {
    final previous = _queue;
    _queue = null;
    _full = false;
    _timer?.cancel();
    _show('');
    try {
      await previous?.disable();
    } finally {
      await _remember(null);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _events.cancel();
    _timer?.cancel();
    super.dispose();
  }
}
