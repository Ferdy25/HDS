import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/core/sync/habit_sync_transport.dart';
import 'package:hds/features/journal/data/creative_repository.dart';
import 'package:hds/features/journal/data/journal_cloud.dart';

class MemoryDevice extends CreativeRepository {
  MemoryDevice(super.db)
    : super(keyLoader: () => AesGcm.with256bits().newSecretKey());
  String? stored;
  @override
  Future<String?> readSyncKey() async => stored;
  @override
  Future<void> saveSyncKey(String code) async => stored = code;
}

class AccountVault {
  String proof = '';
  List<int>? key;
}

Future<String> proofFor(String account, List<int> key) async =>
    (await Sha256().hash([...utf8.encode('hds-journal-v1/$account/'), ...key]))
        .bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();

class MemoryTransport extends HttpHabitSyncTransport {
  MemoryTransport(this.vault, this.account);
  final AccountVault vault;
  final String account;
  @override
  Future<HabitSyncResponse> journal(
    String access,
    Map<String, dynamic> payload,
  ) async {
    if (access != account) return const HabitSyncResponse(401, {});
    if (payload['op'] == 'drive_status') {
      // Legacy servers do not know the optional Drive protocol.
      return const HabitSyncResponse(400, {});
    }
    if (payload['op'] == 'recover') {
      final proposed = payload['key'] == null
          ? null
          : base64Decode(payload['key'] as String);
      if (vault.key == null && proposed != null) {
        final proof = await proofFor(account, proposed);
        if (vault.proof.isEmpty || vault.proof == proof) {
          vault.proof = proof;
          vault.key = proposed;
        }
      }
      return HabitSyncResponse(200, {
        'proof': vault.proof,
        'key': vault.key == null ? null : base64Encode(vault.key!),
      });
    }
    if (payload['op'] == 'list') {
      return const HabitSyncResponse(200, {'heads': []});
    }
    throw StateError('Unexpected request: ${payload['op']}');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('One click migrates existing vault, fresh device then connects automatically', () async {
    const account = 'account_123';
    final bytes = List<int>.generate(32, (i) => i);
    final vault = AccountVault()..proof = await proofFor(account, bytes);
    MemoryDevice create() {
      final db = HdsDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      return MemoryDevice(db);
    }

    final first = create()..stored = base64UrlEncode(bytes), second = create();
    final a = JournalCloud(
      first,
      account,
      () async => account,
      transport: MemoryTransport(vault, account),
    );
    final b = JournalCloud(
      second,
      account,
      () async => account,
      transport: MemoryTransport(vault, account),
    );
    addTearDown(a.close);
    addTearDown(b.close);
    await b.sync();
    expect(b.paired, isFalse);
    await a.sync();
    expect(vault.key, isNull);
    expect(a.paired, isTrue);
    expect(a.needsConnection, isTrue);
    await a.sync(connect: true);
    expect(a.paired, isTrue);
    expect(vault.key, bytes);
    await b.sync();
    expect(b.paired, isTrue);
    expect(second.stored, first.stored);
    expect(b.message, contains('Up to date'));
  });
}
