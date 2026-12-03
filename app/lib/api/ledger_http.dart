// The one way the app talks to the Ledger API (owner: Dhruv): HTTPS, the Firebase ID token as
// `Authorization: Bearer …` on every call (R4), JSON in and out, a time limit, and every failure
// turned into [AccountApiException] with the contract's error code. A call the server refuses as
// signed out (401), or one made with no sign-in at all, also tells [LedgerHttp.onSignedOut], so the
// app goes back to sign-in from wherever it is.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../account/account_api.dart';

class LedgerHttp {
  LedgerHttp({
    required Uri baseUrl,
    required this.idToken,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
  }) : baseUrl = checkedBaseUrl(baseUrl),
       _client = client ?? http.Client();

  /// Plain HTTP only to this computer or the Android emulator's alias for it (local mock
  /// server); anything else must be HTTPS (security checks, P5).
  static Uri checkedBaseUrl(Uri url) {
    const local = {'localhost', '127.0.0.1', '10.0.2.2'};
    final ok =
        url.scheme == 'https' ||
        (url.scheme == 'http' && local.contains(url.host));
    if (!ok || url.host.isEmpty) {
      throw ArgumentError.value(url, 'baseUrl', 'must be https');
    }
    // A trailing slash so routes resolve under a path prefix such as /api/.
    return url.path.endsWith('/') ? url : url.replace(path: '${url.path}/');
  }

  final Uri baseUrl;
  final Future<String?> Function() idToken;
  final Duration timeout;
  final http.Client _client;

  /// Called when a call finds the user signed out: no ID token, or the server answers 401. Set
  /// once the account exists (main.dart), so every Ledger API call shares one way back to sign-in.
  void Function()? onSignedOut;

  Future<Map<String, Object?>> get(String path) => _send('GET', path);

  Future<Map<String, Object?>> post(String path, Map<String, Object?> body) =>
      _send('POST', path, body);

  Future<Map<String, Object?>> put(String path, Map<String, Object?> body) =>
      _send('PUT', path, body);

  Future<Map<String, Object?>> _send(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async {
    final token = await idToken();
    if (token == null) {
      onSignedOut?.call();
      throw const AccountApiException(401, 'unauthenticated');
    }
    final route = path.startsWith('/') ? path.substring(1) : path;
    final request = http.Request(method, baseUrl.resolve(route))
      ..headers['Authorization'] = 'Bearer $token'
      ..headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final http.Response response;
    try {
      final streamed = await _client.send(request).timeout(timeout);
      response = await http.Response.fromStream(streamed).timeout(timeout);
    } on TimeoutException {
      throw const AccountApiException.unreachable();
    } on http.ClientException {
      throw const AccountApiException.unreachable();
    }
    final json = _json(response);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (json == null) {
        throw AccountApiException(response.statusCode, 'bad_response');
      }
      return json;
    }
    if (response.statusCode == 401) onSignedOut?.call();
    throw AccountApiException(
      response.statusCode,
      errorCode(response.statusCode, json),
    );
  }

  static Map<String, Object?>? _json(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map<String, Object?> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  /// The contract's code from an error body. Contract 3 names the codes but not the body, so
  /// both FastAPI's `{"detail": "not_member"}` (or `{"detail": {"code": …}}`) and
  /// `{"error": "not_member"}` / `{"code": …}` are read. With no code, the status decides.
  static String errorCode(int status, Map<String, Object?>? body) {
    String? pick(Object? value) => switch (value) {
      final String s when s.isNotEmpty && !s.contains(' ') => s,
      final Map<String, Object?> m => pick(m['code']) ?? pick(m['error']),
      _ => null,
    };
    final code = body == null
        ? null
        : pick(body['error']) ?? pick(body['code']) ?? pick(body['detail']);
    if (code != null) return code;
    return switch (status) {
      401 => 'unauthenticated',
      403 => 'forbidden',
      429 => 'too_many_tries',
      >= 500 => 'server_error',
      _ => 'http_$status',
    };
  }

  void close() => _client.close();
}

/// Runs [parse] on an answer; a malformed answer is an [AccountApiException], not a crash.
T parsed<T>(Map<String, Object?> json, T Function(Map<String, Object?>) parse) {
  try {
    return parse(json);
  } on FormatException {
    throw const AccountApiException(200, 'bad_response');
  } on TypeError {
    throw const AccountApiException(200, 'bad_response');
  }
}
