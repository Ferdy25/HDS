import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../domain/local_profile.dart';

class SecureProfileRepository implements LocalProfileRepository {
  const SecureProfileRepository(this.storage, {this.key = storageKey});
  final String key;

  final FlutterSecureStorage storage;
  static const storageKey = 'hds.local.profile.v1';

  @override
  Future<LocalProfile> read() async {
    final raw = await storage.read(key: key);
    if (raw == null) return LocalProfile.guest();
    return LocalProfile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
  }

  @override
  Future<void> write(LocalProfile profile) =>
      storage.write(key: key, value: jsonEncode(profile.toJson()));
}
