import 'dart:async' show TimeoutException;
import 'dart:convert';
import 'dart:io' show SocketException;

import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../error/app_exception.dart';

/// 음식 검색 등 백엔드 통신을 관리하는 네트워크 클라이언트.
///
/// raw HTTP 예외를 [AppException] 계층으로 변환하여
/// 서비스/UI 계층이 도메인 예외만 다루도록 보장한다.
class ApiClient {
  final AppConfig _config;
  final http.Client _httpClient;
  final Map<String, String> Function()? _extraHeaders;

  ApiClient(
    this._config, {
    http.Client? httpClient,
    Map<String, String> Function()? extraHeaders,
  })  : _httpClient = httpClient ?? http.Client(),
        _extraHeaders = extraHeaders;

  Future<Map<String, dynamic>> get(String path, {Duration? timeout}) =>
      _request(path, timeout,
          (uri, headers) => _httpClient.get(uri, headers: headers));

  Future<Map<String, dynamic>> put(
    String path,
    Map<String, dynamic> body, {
    Duration? timeout,
  }) =>
      _request(
          path,
          timeout,
          (uri, headers) =>
              _httpClient.put(uri, headers: headers, body: jsonEncode(body)));

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    Duration? timeout,
  }) =>
      _request(
          path,
          timeout,
          (uri, headers) =>
              _httpClient.post(uri, headers: headers, body: jsonEncode(body)));

  Future<Map<String, dynamic>> _request(
    String path,
    Duration? timeout,
    Future<http.Response> Function(Uri, Map<String, String>) send,
  ) async {
    if (_config.apiBaseUrl.isEmpty) throw const NetworkException();
    final uri = Uri.parse('${_config.apiBaseUrl}$path');
    final headers = {
      'Content-Type': 'application/json',
      ...?_extraHeaders?.call(),
    };
    try {
      final response =
          await send(uri, headers).timeout(timeout ?? _config.defaultTimeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ServerException(response.statusCode);
      }
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is! Map<String, dynamic>) throw const ParseException();
      return data;
    } on FormatException catch (e) {
      throw ParseException(cause: e);
    } on SocketException catch (e) {
      throw NetworkException(cause: e);
    } on TimeoutException catch (e) {
      throw ApiTimeoutException(cause: e);
    } on http.ClientException catch (e) {
      throw NetworkException(cause: e);
    }
  }

  void dispose() => _httpClient.close();
}
