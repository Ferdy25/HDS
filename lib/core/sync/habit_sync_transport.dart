import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../features/auth/data/server_identity_repository.dart';

class HabitSyncResponse {
  const HabitSyncResponse(this.status, this.body);
  final int status;
  final Map<String, dynamic> body;
}

abstract interface class HabitSyncTransport {
  Future<HabitSyncResponse> push(String access, String requestJson);
  Future<HabitSyncResponse> pull(String access, int cursor);
  void close();
}

/// Deliberately reuses the identity API's HTTPS/emulator-only URL policy.
class HttpHabitSyncTransport implements HabitSyncTransport {
  HttpHabitSyncTransport({String? baseUrl})
    : _baseUrl = baseUrl ?? const String.fromEnvironment('HDS_API_BASE_URL');

  final String _baseUrl;
  final HttpClient _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 12);
  static const _timeout = Duration(seconds: 12);

  @override
  Future<HabitSyncResponse> push(String access, String requestJson) =>
      _request('POST', 'push', access, body: requestJson);

  @override
  Future<HabitSyncResponse> pull(String access, int cursor) => _request(
    'GET',
    'pull',
    access,
    query: {'after': '$cursor', 'limit': '20'},
  );

  Future<HabitSyncResponse> registerDevice(String access, String deviceId) =>
      _request(
        'POST',
        'devices/register',
        access,
        body: jsonEncode({'device_id': deviceId}),
      );

  Future<HabitSyncResponse> _request(
    String method,
    String endpoint,
    String access, {
    String? body,
    Map<String, String>? query,
  }) async {
    final base = identityApiBase(_baseUrl, debug: kDebugMode);
    final url = base.replace(
      path: '/api/v1/sync/$endpoint',
      queryParameters: query,
    );
    final request = await _client.openUrl(method, url).timeout(_timeout);
    request.followRedirects = false;
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $access');
    request.headers.set(HttpHeaders.acceptHeader, 'application/json');
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(body);
    }
    final response = await request.close().timeout(_timeout);
    final bytes = <int>[];
    await for (final chunk in response.timeout(_timeout)) {
      bytes.addAll(chunk);
      if (bytes.length > 2 * 1024 * 1024) {
        throw const FormatException('Sync response too large');
      }
    }
    final decoded = jsonDecode(utf8.decode(bytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid sync response');
    }
    return HabitSyncResponse(response.statusCode, decoded);
  }

  @override
  void close() => _client.close(force: true);
}
