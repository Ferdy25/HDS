import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb, listEquals;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import '../../features/auth/data/server_identity_repository.dart';

/// Only HDS's own hidden application data, never the user's unrelated Drive.
const personalDriveScopes = ['https://www.googleapis.com/auth/drive.appdata'];
const driveGroupSize = 8;
const driveBlockSize = 512 * 1024 + 28;
const driveGroupLimit = driveGroupSize * driveBlockSize;

class DriveUnavailable implements Exception {
  const DriveUnavailable(this.message);
  final String message;
}

class DriveIdentity {
  const DriveIdentity(this.id, this.email, this.used, this.limit);
  final String id, email;
  final int used;
  final int? limit;
}

/// Never display a provider's raw error message, account IDs, or response body.
String describeDriveHttpFailure(int status, List<int> body, {required String stage}) {
  final reasons = <String>{};
  try {
    final decoded = jsonDecode(utf8.decode(body));
    if (decoded is Map && decoded['error'] is Map) {
      final error = decoded['error'] as Map;
      for (final field in ['details', 'errors']) {
        final list = error[field];
        if (list is List) {
          for (final entry in list) {
            if (entry is Map && entry['reason'] is String) {
              reasons.add(entry['reason'] as String);
            }
          }
        }
      }
    }
  } catch (_) {
    // Non-JSON responses still get an HTTP-specific message.
  }
  bool has(String reason) => reasons.contains(reason);
  String message;
  String? code;
  if (status == 403) {
    if (has('SERVICE_DISABLED') || has('accessNotConfigured')) {
      code = 'SERVICE_DISABLED';
      message = 'Enable Google Drive API in the Google Cloud project used by HDS.';
    } else if (has('ACCESS_TOKEN_SCOPE_INSUFFICIENT') || has('insufficientPermissions')) {
      code = 'SCOPE_INSUFFICIENT';
      message = 'Grant the Drive app-data permission when reconnecting in Profile.';
    } else if (has('storageQuotaExceeded')) {
      code = 'STORAGE_QUOTA';
      message = 'Your Google account storage is full.';
    } else if (has('domainPolicy') || has('appNotAuthorizedToFile')) {
      code = 'ACCESS_POLICY';
      message = 'Google account or file access policy blocks this request.';
    } else if (has('rateLimitExceeded') || has('userRateLimitExceeded') || has('dailyLimitExceeded') || has('QUOTA_EXCEEDED') || has('RATE_LIMIT_EXCEEDED')) {
      code = 'API_LIMIT';
      message = 'Google Drive API usage limit reached. Try again later.';
    } else {
      code = 'FORBIDDEN';
      message = 'Google refused access. Check Drive API, permissions and account policy.';
    }
  } else {
    message = switch (status) {
      401 => 'Drive authorization expired. Reconnect in Profile.',
      404 => 'A Drive file is missing or inaccessible.',
      429 => 'Google Drive API usage limit reached. Try again later.',
      _ => 'Google Drive is unavailable. Try again later.',
    };
  }
  final suffix = code == null ? '' : '/$code';
  return '$message (Drive $stage · HTTP $status$suffix)';
}

/// Device-to-Drive transport. Credentials stay in the SDK/memory on this
/// device. Files are already encrypted by JournalReplica before they arrive.
class PersonalDrive {
  PersonalDrive({http.Client? client}) : _http = client ?? http.Client();
  final http.Client _http;
  DriveIdentity? identity;
  String? _token;
  DateTime? _expires;
  bool _closed = false;
  static final _fileId = RegExp(r'^[A-Za-z0-9_-]{10,180}$');
  static final _driveId = RegExp(r'^[A-Za-z0-9_-]{1,180}$');

  Future<void> prepare() => ServerIdentityRepository.initializeGoogle();

  Future<DriveIdentity> authorize({bool interactive = false}) async {
    if (_closed) throw const DriveUnavailable('Workspace is closed.');
    // Interactive code must be invoked directly by the user's button press.
    final client = GoogleSignIn.instance.authorizationClient;
    final grant = interactive
        ? await client.authorizeScopes(personalDriveScopes)
        : await client.authorizationForScopes(personalDriveScopes);
    if (grant == null) {
      throw const DriveUnavailable('Connect your Google Drive in Profile.');
    }
    return _accept(grant.accessToken);
  }

  Future<DriveIdentity> _accept(String token) async {
    if (_closed) throw const DriveUnavailable('Workspace is closed.');
    _token = token;
    _expires = DateTime.now().add(const Duration(minutes: 50));
    try {
      final result = await _request('GET', Uri.https('www.googleapis.com',
        '/drive/v3/about', {'fields': 'user(permissionId,emailAddress),storageQuota(limit,usage)'}),
        maxBytes: 64 * 1024);
      final map = jsonDecode(utf8.decode(result)) as Map;
      final user = map['user'] as Map;
      final id = user['permissionId'] as String;
      if (!_driveId.hasMatch(id)) throw const FormatException('Invalid Drive identity');
      final quota = map['storageQuota'] as Map? ?? const {};
      final next = DriveIdentity(id, user['emailAddress'] as String? ?? '',
        int.tryParse('${quota['usage']}') ?? 0, int.tryParse('${quota['limit']}'));
      if (_closed) throw const DriveUnavailable('Workspace is closed.');
      return identity = next;
    } catch (_) {
      pause();
      rethrow;
    }
  }

  /// Restore an already granted scope only. Never open consent in the background.
  Future<void> ensure(String expected) async {
    if (_closed) throw const DriveUnavailable('Workspace is closed.');
    final current = identity;
    if (current != null && current.id == expected && _token != null &&
        _expires?.isAfter(DateTime.now()) == true) {
      return;
    }
    await prepare();
    final connected = await authorize();
    if (connected.id != expected) {
      pause();
      throw const DriveUnavailable('Reconnect the same Google Drive account.');
    }
  }

  void pause() {
    _token = null;
    _expires = null;
    identity = null;
  }

  void close() {
    _closed = true;
    pause();
    _http.close();
  }

  Future<Uint8List> _request(String method, Uri uri, {
    Uint8List? body, String? contentType, required int maxBytes,
  }) async {
    final token = _token;
    if (_closed || token == null || uri.scheme != 'https' ||
        uri.host != 'www.googleapis.com') {
      throw const DriveUnavailable('Connect your Google Drive in Profile.');
    }
    final req = http.Request(method, uri);
    if (!kIsWeb) req.followRedirects = false;
    req.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      req.headers['Content-Type'] = contentType!;
      req.bodyBytes = body;
    }
    final response = await _http.send(req).timeout(const Duration(seconds: 60));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      // Read a bounded JSON error for known reason codes only.
      final errorBytes = BytesBuilder(copy: false);
      try {
        await for (final part in response.stream.timeout(const Duration(seconds: 10))) {
          if (errorBytes.length + part.length > 16 * 1024) {
            break;
          }
          errorBytes.add(part);
        }
      } catch (_) {
        // Keep the status even if the error stream is unavailable.
      }
      if (response.statusCode == 401) pause();
      final stage = uri.path == '/drive/v3/about'
          ? 'account'
          : method == 'POST'
          ? 'upload'
          : method == 'DELETE'
          ? 'cleanup'
          : 'download';
      throw DriveUnavailable(describeDriveHttpFailure(
        response.statusCode, errorBytes.takeBytes(), stage: stage,
      ));
    }
    final bytes = BytesBuilder(copy: false);
    await for (final part in response.stream.timeout(const Duration(seconds: 60))) {
      if (_closed) throw const DriveUnavailable('Workspace is closed.');
      if (bytes.length + part.length > maxBytes) {
        throw const FormatException('Drive response exceeds expected size');
      }
      bytes.add(part);
    }
    return bytes.takeBytes();
  }

  Future<Uint8List> readGroup(String id) {
    if (!_fileId.hasMatch(id)) throw const FormatException('Invalid Drive file');
    return _request('GET', Uri.https('www.googleapis.com',
      '/drive/v3/files/$id', {'alt': 'media'}), maxBytes: driveGroupLimit);
  }

  /// Upload a bounded ciphertext group using multipart/related, then verify
  /// the bytes by downloading before the server can publish its reference.
  Future<String> writeGroup(String name, Uint8List ciphertext) async {
    if (ciphertext.isEmpty || ciphertext.length > driveGroupLimit) {
      throw const FormatException('Invalid Drive group');
    }
    final random = Random.secure();
    final boundary = 'hds-${List.generate(24, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
    final metadata = jsonEncode({
      'name': 'hds-$name.bin',
      'parents': ['appDataFolder'],
      'mimeType': 'application/octet-stream',
    });
    final body = BytesBuilder(copy: false)
      ..add(utf8.encode('--$boundary\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n$metadata\r\n--$boundary\r\nContent-Type: application/octet-stream\r\n\r\n'))
      ..add(ciphertext)
      ..add(utf8.encode('\r\n--$boundary--\r\n'));
    final response = await _request('POST',
      Uri.https('www.googleapis.com', '/upload/drive/v3/files',
        {'uploadType': 'multipart', 'fields': 'id'}),
      body: body.takeBytes(), contentType: 'multipart/related; boundary=$boundary',
      maxBytes: 64 * 1024);
    final id = (jsonDecode(utf8.decode(response)) as Map)['id'] as String;
    final verified = await readGroup(id);
    if (!listEquals(ciphertext, verified)) {
      throw const DriveUnavailable('Drive verification failed. Local data is safe.');
    }
    return id;
  }

  Future<void> deleteGroup(String id) async {
    if (!_fileId.hasMatch(id)) return;
    await _request('DELETE', Uri.https('www.googleapis.com',
      '/drive/v3/files/$id'), maxBytes: 4096);
  }
}
