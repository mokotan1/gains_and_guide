import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:uuid/uuid.dart';

import '../config/app_config.dart';

const _kTokenKey = 'api_bearer_token';
const _kSubjectKey = 'api_user_subject';

/// 서버 발급 JWT(또는 레거시 로컬 subject)를 보관하고 API 헤더를 제공한다.
///
/// [initialize] 는 사용자별 저장소를 만들기 전에 한 번 호출해야 한다.
class AuthSession {
  AuthSession._();

  static final AuthSession instance = AuthSession._();

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  static const _uuid = Uuid();

  String _subject = '';
  String? _token;

  String get subject => _subject;

  bool get hasBearer => _token != null && _token!.isNotEmpty;

  Map<String, String>? get authorizationHeader {
    if (!hasBearer) return null;
    return {'Authorization': 'Bearer $_token'};
  }

  /// 저장된 사용자를 먼저 복원한다. 기본 시작 경로는 네트워크를 사용하지 않는다.
  ///
  /// 레거시 메모리 동기화를 명시적으로 켠 새 설치만 서버 토큰을 요청한다.
  /// 기존 로컬 사용자를 서버의 새 익명 사용자로 자동 교체하지 않는다.
  Future<void> initialize(
    AppConfig config, {
    bool requestAnonymousToken = false,
  }) async {
    String? storedSubject;
    try {
      final storedToken = await _storage.read(key: _kTokenKey);
      storedSubject = await _storage.read(key: _kSubjectKey);
      if (storedSubject != null && storedSubject.isNotEmpty) {
        _token =
            storedToken != null && storedToken.isNotEmpty ? storedToken : null;
        _subject = storedSubject;
        return;
      }
    } on Object catch (e, st) {
      debugPrint('AuthSession: secure storage unavailable ($e)\n$st');
      _token = null;
      _subject = 'local_${_uuid.v4()}';
      return;
    }

    if (!requestAnonymousToken ||
        config.apiBaseUrl.isEmpty ||
        config.useWorkerApi) {
      await _useLocalSubjectOnly(storedSubject);
      return;
    }

    try {
      final uri = Uri.parse('${config.apiBaseUrl}/auth/anonymous');
      final response = await http.post(
        uri,
        headers: const {'Content-Type': 'application/json'},
      ).timeout(config.defaultTimeout);

      if (response.statusCode == 200) {
        final data =
            jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final token = data['access_token'] as String?;
        final sub = data['subject'] as String?;
        if (token != null &&
            token.isNotEmpty &&
            sub != null &&
            sub.isNotEmpty) {
          _token = token;
          _subject = sub;
          try {
            await _storage.write(key: _kTokenKey, value: token);
            await _storage.write(key: _kSubjectKey, value: sub);
          } on Object catch (_) {}
          return;
        }
      }
    } on Object catch (e, st) {
      debugPrint('AuthSession: anonymous token failed: $e\n$st');
    }

    await _useLocalSubjectOnly(storedSubject);
  }

  Future<void> _useLocalSubjectOnly(String? storedSubject) async {
    _token = null;
    _subject = (storedSubject != null && storedSubject.isNotEmpty)
        ? storedSubject
        : 'local_${_uuid.v4()}';
    try {
      await _storage.write(key: _kSubjectKey, value: _subject);
      await _storage.delete(key: _kTokenKey);
    } on Object catch (_) {
      // 테스트·플러그인 미초기화 환경에서는 무시
    }
  }
}
