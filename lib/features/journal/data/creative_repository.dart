import '../../../core/database/workspace_key.dart';

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/database/hds_database.dart';
import '../../../core/providers/database_providers.dart';
import '../domain/creative_document.dart';

final creativeRepositoryProvider = Provider<CreativeRepository>((ref) {
  return CreativeRepository(ref.watch(hdsDatabaseProvider));
}, dependencies: [hdsDatabaseProvider]);

final creativeLibraryProvider = StreamProvider<List<CreativeDocument>>((ref) {
  return ref.watch(creativeRepositoryProvider).watch();
}, dependencies: [creativeRepositoryProvider]);

bool isCreativeId(String id) =>
    id.startsWith('hds-book-') || id.startsWith('hds-note-');

class JournalCipher {
  JournalCipher(this.key);
  final SecretKey key;
  final AesGcm _algorithm = AesGcm.with256bits();

  Future<String> seal(String id, JournalMap data) async {
    final box = await _algorithm.encrypt(
      utf8.encode(jsonEncode(data)),
      secretKey: key,
      aad: utf8.encode(id),
    );
    return jsonEncode({
      'format': 'hds-journal-aesgcm-v1',
      'nonce': base64Encode(box.nonce),
      'cipher': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    });
  }

  Future<JournalMap> open(String id, String encoded) async {
    final envelope = jsonDecode(encoded) as Map;
    if (envelope['format'] != 'hds-journal-aesgcm-v1') {
      throw const FormatException('Unsupported journal format');
    }
    final bytes = await _algorithm.decrypt(
      SecretBox(
        base64Decode(envelope['cipher'] as String),
        nonce: base64Decode(envelope['nonce'] as String),
        mac: Mac(base64Decode(envelope['mac'] as String)),
      ),
      secretKey: key,
      aad: utf8.encode(id),
    );
    return (jsonDecode(utf8.decode(bytes)) as Map).cast<String, dynamic>();
  }
}

class CreativeRepository {
  CreativeRepository(this.db, {this._keyLoader});
  final HdsDatabase db;
  final Future<SecretKey> Function()? _keyLoader;
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false),
  );
  String get _keyName => db.workspaceKey == guestWorkspaceKey
      ? 'hds.creative.journal.key.v1'
      : 'hds.creative.journal.key.v1.${db.workspaceKey}';
  Future<JournalCipher>? _cipher;
  Future<void> _queue = Future<void>.value();

  Future<JournalCipher> _loadCipher() async {
    if (_keyLoader != null) {
      return JournalCipher(await _keyLoader());
    }
    final stored = await _storage.read(key: _keyName);
    if (stored != null) {
      final bytes = base64Decode(stored);
      if (bytes.length != 32) {
        throw StateError('Invalid journal encryption key');
      }
      return JournalCipher(SecretKey(bytes));
    }
    final rows = await db.select(db.journals).get();
    if (rows.any((row) => isCreativeId(row.id))) {
      throw StateError(
        'Journal key unavailable. Existing entries were not changed.',
      );
    }
    final key = await AesGcm.with256bits().newSecretKey();
    await _storage.write(
      key: _keyName,
      value: base64Encode(await key.extractBytes()),
    );
    return JournalCipher(key);
  }

  Future<void> flush() => _queue;
  Future<JournalCipher> cipherForTransfer() => _getCipher();

  Future<JournalCipher> _getCipher() async {
    final pending = _cipher ??= _loadCipher();
    try {
      return await pending;
    } catch (_) {
      if (identical(pending, _cipher)) {
        _cipher = null;
      }
      rethrow;
    }
  }

  Stream<List<CreativeDocument>> watch() =>
      db.select(db.journals).watch().asyncMap((rows) async {
        final matching = rows.where((row) => isCreativeId(row.id)).toList();
        if (matching.isEmpty) {
          return <CreativeDocument>[];
        }
        final cipher = await _getCipher();
        final result = <CreativeDocument>[];
        for (final row in matching) {
          result.add(
            CreativeDocument(
              row.id,
              row.createdAt,
              row.updatedAt,
              await cipher.open(row.id, row.content),
            ),
          );
        }
        result.sort((a, b) {
          if (a.pinned != b.pinned) {
            return a.pinned ? -1 : 1;
          }
          return b.updatedAt.compareTo(a.updatedAt);
        });
        return result;
      });

  Future<void> _serialize(Future<void> Function() work) {
    final task = _queue.then((_) => work());
    _queue = task.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return task;
  }

  Future<void> save(CreativeDocument document) => _serialize(() async {
    final cipher = await _getCipher();
    final content = await cipher.seal(document.id, document.data);
    await db
        .into(db.journals)
        .insertOnConflictUpdate(
          JournalsCompanion.insert(
            id: document.id,
            journalDate: DateTime(
              document.createdAt.year,
              document.createdAt.month,
              document.createdAt.day,
            ),
            content: content,
            createdAt: document.createdAt,
            updatedAt: document.updatedAt,
          ),
        );
  });

  Future<void> delete(String id) => _serialize(() async {
    if (!isCreativeId(id)) {
      throw ArgumentError('Not a Creative Journal record');
    }
    await (db.delete(db.journals)..where((row) => row.id.equals(id))).go();
  });
}
