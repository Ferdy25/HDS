import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../domain/server_identity.dart';

Uri identityApiBase(String configured, {required bool debug}) {
  if (kIsWeb &&
      debug &&
      Uri.base.host == 'localhost' &&
      Uri.base.port == 8731) {
    return Uri.parse(Uri.base.origin);
  }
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

class ServerIdentityRepository
    implements
        IdentityRepository,
        AdvancedIdentityRepository,
        RegistrationFlowRepository {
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
    final client = http.Client();
    try {
      final request = http.Request(
        method,
        base.replace(path: '/api/v1/auth/$endpoint'),
      );
      if (!kIsWeb) {
        request.followRedirects = false;
      }
      request.headers['Accept'] = 'application/json';
      if (access != null) {
        request.headers['Authorization'] = 'Bearer $access';
      }
      if (body != null) {
        request.headers['Content-Type'] = 'application/json; charset=utf-8';
        request.bodyBytes = utf8.encode(jsonEncode(body));
      }
      final response = await client.send(request).timeout(_deadline);
      final bytes = <int>[];
      await for (final chunk in response.stream.timeout(_deadline)) {
        bytes.addAll(chunk);
        if (bytes.length > 65536) {
          throw const IdentityFailure('Unexpected server response.');
        }
      }
      final code = response.statusCode;
      if (kDebugMode && (endpoint == 'google' || endpoint == 'google/link')) {
        debugPrint('[HDS-GOOGLE] HTTP $code ($endpoint)');
      }
      if (code < 200 || code >= 300) {
        String? errorCode;
        try {
          final parsed = jsonDecode(utf8.decode(bytes));
          if (parsed is Map) {
            errorCode = parsed['error'] as String?;
          }
        } catch (_) {
          // Fall back to the status code; never expose the raw response.
        }
        if (kDebugMode && (endpoint == 'google' || endpoint == 'google/link')) {
          const known = {
            'invalid_google_identity',
            'google_not_configured',
            'link_required',
            'google_email_unsupported',
            'google_email_verification_required',
            'google_email_mismatch',
            'verified_matching_email_required',
            'link_unavailable',
            'invalid_credentials',
            'internal_error',
            'invalid_json',
            'rate_limited',
            'unauthorized',
          };
          debugPrint(
            '[HDS-GOOGLE] server error: ${known.contains(errorCode) ? errorCode : 'other_or_missing'}',
          );
        }
        final message = switch (errorCode) {
          'invalid_code' =>
            'Invalid or expired code. Request a new code if needed.',
          'email_not_configured' =>
            'Email delivery is not configured on the server.',
          'email_delivery_failed' =>
            'Could not deliver the code. Try again later.',
          'google_not_configured' =>
            'Google Sign-In is not configured on the server.',
          'link_required' => 'An HDS account already uses this email. Sign in with its password and link Google from Account settings.',
          'google_email_unsupported' => 'This Google email format is not supported. Try another Google account.',
          'google_email_verification_required' => 'This Google account needs additional email verification. Use a Gmail account or register by email and link Google.',
          'google_email_mismatch' =>
            'Choose the Google account matching your HDS email.',
          'invalid_google_identity' =>
            'Google identity could not be verified. Try signing in again.',
          'verified_matching_email_required' => 'Verify your HDS email with an email code before linking this Google account.',
          'link_unavailable' =>
            'This Google identity cannot be linked to this account.',
          _ => switch (code) {
            400 => 'Check the submitted information.',
            401 => 'Credentials or session are no longer valid.',
            409 => 'Registration is unavailable for this email.',
            429 => 'Too many attempts. Try again in a minute.',
            _ => 'Server unavailable. Try again later.',
          },
        };
        throw IdentityFailure(message, statusCode: code);
      }
      if (code == 204) return {};
      return Map<String, dynamic>.from(jsonDecode(utf8.decode(bytes)) as Map);
    } on IdentityFailure {
      rethrow;
    } catch (error) {
      if (kDebugMode && (endpoint == 'google' || endpoint == 'google/link')) {
        debugPrint(
          '[HDS-GOOGLE] request/response failure: ${error.runtimeType}',
        );
      }
      // Never expose request bodies, tokens, or transport internals in UI logs.
      throw const IdentityFailure('Cannot reach the HDS server.');
    } finally {
      client.close();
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

  @override
  Future<void> requestCode(
    String purpose,
    String email, {
    String? access,
  }) async {
    final endpoint = switch (purpose) {
      'register' => 'register/code',
      'verify' => 'email/code',
      'reset' => 'password/code',
      _ => throw const IdentityFailure('Unknown verification request.'),
    };
    await _request(
      'POST',
      endpoint,
      body: {'email': email.trim()},
      access: access,
    );
  }

  @override
  Future<ServerSession> registerVerified(
    String email,
    String password,
    String name,
    String code,
  ) async => ServerSession.fromJson(
    await _request(
      'POST',
      'register',
      body: {
        'email': email.trim(),
        'password': password,
        'display_name': name.trim(),
        'code': code.trim(),
      },
    ),
  );

  @override
  Future<void> checkRegistrationCode(String email, String code) async {
    await _request(
      'POST',
      'register/check',
      body: {'email': email.trim(), 'code': code.trim()},
    );
  }

  @override
  Future<void> createAccountForLogin(
    String email,
    String password,
    String name,
    String code,
  ) async {
    await _request(
      'POST',
      'register/account',
      body: {
        'email': email.trim(),
        'password': password,
        'display_name': name.trim(),
        'code': code.trim(),
      },
    );
  }

  @override
  Future<void> verifyEmail(String access, String code) async {
    await _request(
      'POST',
      'email/verify',
      access: access,
      body: {'code': code.trim()},
    );
  }

  @override
  Future<void> resetPassword(String email, String code, String password) async {
    await _request(
      'POST',
      'password/reset',
      body: {'email': email.trim(), 'code': code.trim(), 'password': password},
    );
  }

  static String? browserToken;
  static Future<void>? _googleInitialization;

  /// One SDK initialization shared by sign-in and optional Drive consent.
  static Future<void> initializeGoogle() {
    const clientId = String.fromEnvironment('HDS_GOOGLE_CLIENT_ID');
    if (clientId.isEmpty) {
      return Future.error(const IdentityFailure(
        'Google Sign-In is not configured in this build.',
      ));
    }
    return _googleInitialization ??= GoogleSignIn.instance.initialize(
      clientId: kIsWeb ? clientId : null,
      serverClientId: kIsWeb ? null : clientId,
    ).onError((Object error, StackTrace stack) {
      _googleInitialization = null;
      Error.throwWithStackTrace(error, stack);
    });
  }
  Future<String> _googleToken() async {
    const clientId = String.fromEnvironment('HDS_GOOGLE_CLIENT_ID');
    if (clientId.isEmpty) {
      throw const IdentityFailure(
        'Google Sign-In is not configured in this build.',
      );
    }
    if (kIsWeb) {
      final token = browserToken;
      browserToken = null;
      if (token == null || token.isEmpty) {
        throw const IdentityFailure('Sign in with the Google button.');
      }
      return token;
    }
    final google = GoogleSignIn.instance;
    try {
      await initializeGoogle();
      await google.signOut();
      if (kDebugMode) {
        debugPrint('[HDS-GOOGLE] opening Google authentication');
      }
      final result = await google.authenticate();
      if (kDebugMode) {
        debugPrint('[HDS-GOOGLE] Google authentication returned');
      }
      final token = result.authentication.idToken;
      if (token == null || token.isEmpty) {
        throw const IdentityFailure('Google did not return an identity token.');
      }
      if (kDebugMode) {
        debugPrint('[HDS-GOOGLE] ID token present (value hidden)');
      }
      return token;
    } on IdentityFailure {
      if (kDebugMode) {
        debugPrint(
          '[HDS-GOOGLE] ID token missing or identity configuration failed',
        );
      }
      rethrow;
    } on GoogleSignInException catch (error) {
      if (kDebugMode) {
        debugPrint('[HDS-GOOGLE] Google SDK error: ${error.code.name}');
      }
      throw const IdentityFailure(
        'Google Sign-In was cancelled or unavailable.',
      );
    } catch (error) {
      if (kDebugMode) {
        debugPrint('[HDS-GOOGLE] Google SDK failure: ${error.runtimeType}');
      }
      throw const IdentityFailure(
        'Google Sign-In was cancelled or unavailable.',
      );
    }
  }

  @override
  Future<ServerSession> loginWithGoogle() async => ServerSession.fromJson(
    await _request('POST', 'google', body: {'id_token': await _googleToken()}),
  );

  @override
  Future<void> linkGoogle(String access, String password) async {
    await _request(
      'POST',
      'google/link',
      access: access,
      body: {'id_token': await _googleToken(), 'password': password},
    );
  }
}
