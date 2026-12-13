import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/server_identity.dart';

Uri identityApiBase(String configured, {required bool debug}) {
  final raw = configured.isEmpty && debug ? 'http://10.0.2.2:8080' : configured;
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      !uri.hasAuthority ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      (uri.path.isNotEmpty && uri.path != '/')) {
    throw const IdentityFailure('Configure HDS_API_BASE_URL.');
  }
  final devHttp =
      debug &&
      uri.scheme == 'http' &&
      (uri.host == '10.0.2.2' || uri.host == '127.0.0.1') &&
      uri.port == 8080;
  if (uri.scheme != 'https' && !devHttp) {
    throw const IdentityFailure(
      'HTTPS is required outside emulator development.',
    );
  }
  return uri;
}

class ServerIdentityRepository implements IdentityRepository {
  ServerIdentityRepository({FlutterSecureStorage? storage, String? baseUrl})
    : _storage =
          storage ??
          const FlutterSecureStorage(
            aOptions: AndroidOptions(resetOnError: false),
          ),
      _baseUrl = baseUrl ?? const String.fromEnvironment('HDS_API_BASE_URL');

  final FlutterSecureStorage _storage;
  final String _baseUrl;
  static const _key = 'hds.server.identity.v1';
  static const _deadline = Duration(seconds: 12);

  @override
  Future<ServerSession?> read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return null;
    return ServerSession.fromJson(
      Map<String, dynamic>.from(jsonDecode(raw) as Map),
    );
  }

  @override
  Future<void> write(ServerSession session) =>
      _storage.write(key: _key, value: jsonEncode(session.toJson()));

  @override
  Future<void> clear() => _storage.delete(key: _key);

  Future<Map<String, dynamic>> _request(
    String method,
    String endpoint, {
    Map<String, String>? body,
    String? access,
  }) async {
    final base = identityApiBase(_baseUrl, debug: kDebugMode);
    final client = HttpClient()..connectionTimeout = _deadline;
    try {
      final request = await client
          .openUrl(method, base.replace(path: '/api/v1/auth/$endpoint'))
          .timeout(_deadline);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      if (access != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $access');
      }
      if (body != null) {
        request.headers.contentType = ContentType.json;
        request.write(jsonEncode(body));
      }
      final response = await request.close().timeout(_deadline);
      final bytes = <int>[];
      await for (final chunk in response.timeout(_deadline)) {
        bytes.addAll(chunk);
        if (bytes.length > 65536) {
          throw const IdentityFailure('Unexpected server response.');
        }
      }
      final code = response.statusCode;
      if (code < 200 || code >= 300) {
        final message = switch (code) {
          400 => 'Check the submitted information.',
          401 => 'Credentials or session are no longer valid.',
          409 => 'Registration is unavailable for this email.',
          429 => 'Too many attempts. Try again in a minute.',
          _ => 'Server unavailable. Try again later.',
        };
        throw IdentityFailure(message, statusCode: code);
      }
      if (code == 204) return {};
      return Map<String, dynamic>.from(jsonDecode(utf8.decode(bytes)) as Map);
    } on IdentityFailure {
      rethrow;
    } catch (_) {
      // Never expose request bodies, tokens, or transport internals in UI logs.
      throw const IdentityFailure('Cannot reach the HDS server.');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<ServerSession> register(
    String email,
    String password,
    String name,
  ) async => ServerSession.fromJson(
    await _request(
      'POST',
      'register',
      body: {
        'email': email.trim(),
        'password': password,
        'display_name': name.trim(),
      },
    ),
  );

  @override
  Future<ServerSession> login(String email, String password) async =>
      ServerSession.fromJson(
        await _request(
          'POST',
          'login',
          body: {'email': email.trim(), 'password': password},
        ),
      );

  @override
  Future<ServerAccount> me(String accessToken) async =>
      ServerAccount.fromJson(await _request('GET', 'me', access: accessToken));

  @override
  Future<ServerSession> refresh(String refreshToken) async =>
      ServerSession.fromJson(
        await _request(
          'POST',
          'refresh',
          body: {'refresh_token': refreshToken},
        ),
      );

  @override
  Future<void> logout(String refreshToken) async {
    await _request('POST', 'logout', body: {'refresh_token': refreshToken});
  }

  @override
  Future<ServerAccount> update(
    String accessToken,
    String name,
    String bio,
  ) async => ServerAccount.fromJson(
    await _request(
      'PATCH',
      'me',
      access: accessToken,
      body: {'display_name': name.trim(), 'bio': bio.trim()},
    ),
  );
}
