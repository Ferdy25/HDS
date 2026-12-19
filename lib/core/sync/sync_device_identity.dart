import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Random installation identity, not a hardware ID or an auth credential.
abstract final class SyncDeviceIdentity {
  static const _key = 'hds.sync.installation.v1';
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );
  static final _valid = RegExp(r'^[0-9a-f]{32}$');
  static Future<String>? _loading;

  static Future<String> read() => _loading ??= _read().whenComplete(() {
    _loading = null;
  });

  static Future<String> _read() async {
    final existing = await _storage.read(key: _key);
    if (existing != null) {
      if (!_valid.hasMatch(existing)) {
        throw const FormatException('Invalid installation identity');
      }
      return existing;
    }
    final random = Random.secure();
    final id = List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await _storage.write(key: _key, value: id);
    return id;
  }
}
