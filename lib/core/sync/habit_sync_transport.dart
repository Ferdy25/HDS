import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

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
  final _client = http.Client();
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

  Future<HabitSyncResponse> profile(
    String access,
    Map<String, dynamic> payload,
  ) => _request(
    'POST',
    'profile',
    access,
    body: jsonEncode(payload),
    maxBytes: 12 * 1024 * 1024,
  );
  Future<HabitSyncResponse> live(String access, Map<String, dynamic> payload) =>
      _request('POST', 'live', access, body: jsonEncode(payload));
  Future<HabitSyncResponse> journal(
    String access,
    Map<String, dynamic> payload,
  ) => _request('POST', 'journal', access, body: jsonEncode(payload));
  Future<HabitSyncResponse> _request(
    String method,
    String endpoint,
    String access, {
    int maxBytes = 2 * 1024 * 1024,
    String? body,
    Map<String, String>? query,
  }) async {
    final base = identityApiBase(_baseUrl, debug: kDebugMode);
    final url = base.replace(
      path: '/api/v1/sync/$endpoint',
      queryParameters: query,
    );
    final request = http.Request(method, url);
    if (!kIsWeb) {
      request.followRedirects = false;
    }
    request.headers['Authorization'] = 'Bearer $access';
    request.headers['Accept'] = 'application/json';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json; charset=utf-8';
      request.bodyBytes = utf8.encode(body);
    }
    final response = await _client.send(request).timeout(_timeout);
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(_timeout)) {
      bytes.add(chunk);
      if (bytes.length > maxBytes) {
        throw const FormatException('Sync response too large');
      }
    }
    final decoded = jsonDecode(utf8.decode(bytes.takeBytes()));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid sync response');
    }
    return HabitSyncResponse(response.statusCode, decoded);
  }

  @override
  void close() => _client.close();
}
