import '../../../core/database/compact_payload.dart';
import '../../../core/sync/personal_drive.dart';

import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;

import 'package:drift/drift.dart' show Variable;

import '../../../core/database/workspace_key.dart';

import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../../core/database/hds_database.dart';
import '../../../core/providers/database_providers.dart';
import '../domain/creative_document.dart';

part 'journal_replication.dart';
part 'journal_merge.dart';

final creativeRepositoryProvider = Provider<CreativeRepository>((ref) {
  return CreativeRepository(ref.watch(hdsDatabaseProvider));
}, dependencies: [hdsDatabaseProvider]);

final creativeLibraryProvider = StreamProvider<List<CreativeDocument>>((ref) {
  return ref.watch(creativeRepositoryProvider).watch();
}, dependencies: [creativeRepositoryProvider]);

bool isCreativeId(String id) =>
    id.startsWith('hds-book-') || id.startsWith('hds-note-');

// Old erasers stored identical paths on every touched stroke. Reuse exact
// equal point sequences after decoding. On-disk content and history fingerprints
// stay unchanged. No page or account references are retained after decoding.
JournalMap _decodeDocument(List<int> bytes) {
  final doc = jsonDecode(utf8.decode(expandJsonBytes(bytes))) as JournalMap;

  final buckets = <int, List<List>>{};
  void share(dynamic record) {
    if (record is! Map || record['points'] is! List) return;
    final path = record['points'] as List;
    if (path.length < 20) return;
    final code = Object.hash(
      path.length,
      path.first.toString(),
      path[path.length ~/ 2].toString(),
      path.last.toString(),
    );
    final bucket = buckets.putIfAbsent(code, () => []);
    for (final prior in bucket) {
      if (prior.length != path.length) continue;
      var same = true;
      for (var i = 0; i < prior.length && same; i++) {
        final a = prior[i], b = path[i];
        if (a is! List || b is! List || a.length != b.length) {
          same = false;
          break;
        }
        for (var j = 0; j < a.length; j++) {
          if (a[j] != b[j] || a[j].runtimeType != b[j].runtimeType) {
            same = false;
            break;
          }
        }
      }
      if (same) {
        record['points'] = prior;
        return;
      }
    }
    if (bucket.length < 4) bucket.add(path);
  }

  void visit(dynamic snapshot) {
    if (snapshot is! Map || snapshot['pages'] is! List) return;
    for (final page in snapshot['pages']) {
      if (page is! Map || page['strokes'] is! List) continue;
      for (final stroke in page['strokes']) {
        share(stroke);
        if (stroke is Map && stroke['cuts'] is List) {
          for (final mask in stroke['cuts']) {
            share(mask);
          }
        }
      }
    }
  }

  visit(doc);
  if (doc['revisions'] is List) {
    for (final entry in doc['revisions']) {
      if (entry is Map) visit(entry['snapshot']);
    }
  }
  return doc;
}

class JournalCipher {
  JournalCipher(this.key);
  final SecretKey key;
  final AesGcm _algorithm = AesGcm.with256bits();

  Future<String> seal(String id, JournalMap data) async {
    final box = await _algorithm.encrypt(
      await compactDocument(utf8.encode(jsonEncode(data))),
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
    final compressed =
        bytes.length >= 18 &&
        bytes[0] == 31 &&
        bytes[1] == 139 &&
        bytes[2] == 8;
    final n = bytes.length;
    final expanded = compressed
        ? bytes[n - 4] +
              bytes[n - 3] * 256 +
              bytes[n - 2] * 65536 +
              bytes[n - 1] * 16777216
        : n;
    if (expanded > 256 * 1024) return compute(_decodeDocument, bytes);
    return _decodeDocument(bytes);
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

  Future<void> _mediaTable() => db.customStatement(
    'CREATE TABLE IF NOT EXISTS creative_assets_v1 (owner TEXT NOT NULL, asset TEXT NOT NULL, seq INTEGER NOT NULL, payload BLOB NOT NULL, PRIMARY KEY(owner,asset,seq))',
  );
  static const _blockSize = 512 * 1024;

  Future<String> putAsset(String owner, Uint8List bytes) async {
    if (!isCreativeId(owner) || bytes.isEmpty) {
      throw const FormatException('Invalid media');
    }
    final id = journalId();
    final cipher = await _getCipher();
    await _mediaTable();
    await db.transaction(() async {
      for (int start = 0; start < bytes.length; start += _blockSize) {
        final seq = start ~/ _blockSize;
        final end = start + _blockSize < bytes.length
            ? start + _blockSize
            : bytes.length;
        final box = await cipher._algorithm.encrypt(
          Uint8List.sublistView(bytes, start, end),
          secretKey: cipher.key,
          aad: utf8.encode('$owner/$id/$seq'),
        );
        await db.customStatement(
          'INSERT INTO creative_assets_v1 VALUES(?,?,?,?)',
          [owner, id, seq, box.concatenation()],
        );
      }
    });
    return id;
  }

  // Only call for freshly allocated IDs that never reached a document or history.
  Future<void> discardUnpublishedAssets(String owner, List<String> ids) async {
    if (!isCreativeId(owner) || ids.isEmpty) return;
    await db.transaction(() async {
      for (final id in ids) {
        await db.customStatement(
          'DELETE FROM creative_assets_v1 WHERE owner=? AND asset=?',
          [owner, id],
        );
      }
    });
  }

  final _reads = <(String, String), Future<Uint8List>>{};
  Future<Uint8List> readAsset(String owner, String id) {
    final key = (owner, id);
    return _reads.putIfAbsent(
      key,
      () => _readAsset(owner, id).whenComplete(() {
        _reads.remove(key);
      }),
    );
  }

  Future<Uint8List> _readAsset(String owner, String id) async {
    final bytes = BytesBuilder(copy: false);
    await for (final block in assetBlocks(owner, id)) {
      bytes.add(block);
    }
    return bytes.takeBytes();
  }

  // Decrypt one small batch at a time. Video playback streams to a private
  // temporary file instead of allocating a second copy of the complete movie.
  Stream<Uint8List> assetBlocks(String owner, String id) async* {
    await _mediaTable();
    final cipher = await _getCipher();
    var seq = 0;
    while (true) {
      final rows = await db
          .customSelect(
            'SELECT seq,payload FROM creative_assets_v1 WHERE owner=? AND asset=? AND seq>=? ORDER BY seq LIMIT 2',
            variables: [
              Variable.withString(owner),
              Variable.withString(id),
              Variable.withInt(seq),
            ],
          )
          .get();
      if (rows.isEmpty && seq == 0) throw StateError('Media is unavailable');
      for (final row in rows) {
        if (row.read<int>('seq') != seq) {
          throw StateError('Missing media block');
        }
        final box = SecretBox.fromConcatenation(
          row.read<Uint8List>('payload'),
          nonceLength: 12,
          macLength: 16,
        );
        final plain = await cipher._algorithm.decrypt(
          box,
          secretKey: cipher.key,
          aad: utf8.encode('$owner/$id/$seq'),
        );
        yield plain is Uint8List ? plain : Uint8List.fromList(plain);
        seq++;
      }
      if (rows.length < 2) break;
    }
  }

  Future<void> transferMedia(
    String owner,
    CreativeRepository destination, {
    String? targetOwner,
  }) async {
    final copyOwner = targetOwner ?? owner;
    await _mediaTable();
    final ids = await db
        .customSelect(
          'SELECT DISTINCT asset FROM creative_assets_v1 WHERE owner=?',
          variables: [Variable.withString(owner)],
        )
        .get();
    for (final row in ids) {
      final id = row.read<String>('asset');
      final bytes = await readAsset(owner, id);
      final other = await destination._getCipher();
      await destination._mediaTable();
      for (int start = 0; start < bytes.length; start += _blockSize) {
        final seq = start ~/ _blockSize;
        final end = start + _blockSize < bytes.length
            ? start + _blockSize
            : bytes.length;
        final box = await other._algorithm.encrypt(
          Uint8List.sublistView(bytes, start, end),
          secretKey: other.key,
          aad: utf8.encode('$copyOwner/$id/$seq'),
        );
        await destination.db.customStatement(
          'INSERT INTO creative_assets_v1 VALUES(?,?,?,?)',
          [copyOwner, id, seq, box.concatenation()],
        );
      }
    }
  }

  Future<void> removeMedia(String owner) async {
    await _historyTable();
    await db.customStatement('DELETE FROM creative_history WHERE id=?', [
      owner,
    ]);
    await _mediaTable();
    await db.customStatement('DELETE FROM creative_assets_v1 WHERE owner=?', [
      owner,
    ]);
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

  // A stream owns only its current rows. Never share decrypted state between
  // accounts or reuse a changed row merely because timestamps match.
  Stream<List<CreativeDocument>> watch() {
    final cache = <String, (String, CreativeDocument)>{};
    return db.select(db.journals).watch().asyncMap((rows) async {
      final matching = rows.where((row) => isCreativeId(row.id)).toList();
      final current = matching.map((row) => row.id).toSet();
      cache.removeWhere((id, _) => !current.contains(id));
      if (matching.isEmpty) {
        return <CreativeDocument>[];
      }
      final cipher = await _getCipher();
      final result = <CreativeDocument>[];
      for (final row in matching) {
        final cached = cache[row.id];
        if (cached != null &&
            cached.$1 == row.content &&
            cached.$2.createdAt == row.createdAt &&
            cached.$2.updatedAt == row.updatedAt) {
          result.add(cached.$2);
          continue;
        }
        final doc = CreativeDocument.owned(
          row.id,
          row.createdAt,
          row.updatedAt,
          await cipher.open(row.id, row.content),
        );
        cache[row.id] = (row.content, doc);
        result.add(doc);
      }
      result.sort((a, b) {
        if (a.pinned != b.pinned) {
          return a.pinned ? -1 : 1;
        }
        return b.updatedAt.compareTo(a.updatedAt);
      });
      return result;
    });
  }

  Future<void> _serialize(Future<void> Function() work) {
    final task = _queue.then((_) => work());
    _queue = task.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    return task;
  }

  final editing = <String>{};
  Future<String?> readSyncKey() =>
      _storage.read(key: 'hds.journal.vault.v1.${db.workspaceKey}');
  Future<void> saveSyncKey(String code) => _storage.write(
    key: 'hds.journal.vault.v1.${db.workspaceKey}',
    value: code,
  );
  Future<void> _clock() async {
    await db.customStatement(
      "CREATE TABLE IF NOT EXISTS creative_base(id TEXT PRIMARY KEY, version INTEGER NOT NULL, payload TEXT NOT NULL)",
    );
    await db.customStatement(
      "CREATE TABLE IF NOT EXISTS creative_clock (id TEXT PRIMARY KEY, version INTEGER NOT NULL DEFAULT 0, stamp TEXT NOT NULL, dirty INTEGER NOT NULL, deleted INTEGER NOT NULL, assets TEXT NOT NULL DEFAULT '{}', last_blob TEXT NOT NULL DEFAULT '')",
    );
  }

  Future<void> _dirty(String id, bool deleted) async {
    await _clock();
    await db.customStatement(
      'INSERT INTO creative_clock(id,stamp,dirty,deleted) VALUES(?,?,1,?) ON CONFLICT(id) DO UPDATE SET dirty=1, stamp=excluded.stamp,deleted=excluded.deleted',
      [id, journalId(), deleted ? 1 : 0],
    );
  }

  Future<void> _historyTable() => db.customStatement(
    'CREATE TABLE IF NOT EXISTS creative_history(id TEXT PRIMARY KEY, payload TEXT NOT NULL)',
  );
  Future<String> _fingerprint(CreativeDocument d) async => base64Encode(
    (await Sha256().hash(
      utf8.encode(jsonEncode({...d.data}..remove('revisions'))),
    )).bytes,
  );

  Future<JournalMap?> loadHistory(CreativeDocument document) async {
    await flush();
    await _historyTable();
    final row = await db
        .customSelect(
          'SELECT payload FROM creative_history WHERE id=?',
          variables: [Variable.withString(document.id)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    final data = await (await _getCipher()).open(
      'history/${document.id}',
      row.read<String>('payload'),
    );
    // A replacement from sync or a duplicate must never inherit stale edits.
    return data['base'] == await _fingerprint(document) ? data : null;
  }

  Future<void> save(CreativeDocument document, {JournalMap? history}) =>
      _serialize(() => db.transaction(() => _saveDocument(document, history: history)));

  Future<void> _saveDocument(CreativeDocument document, {JournalMap? history}) async {
          // Lazily capture the last clean version on the first edit after upgrading.
          await _clock();
          final clean = await db
              .customSelect(
                'SELECT c.version,j.content FROM creative_clock c JOIN journals j ON j.id=c.id LEFT JOIN creative_base b ON b.id=c.id AND b.version=c.version WHERE c.id=? AND c.dirty=0 AND b.id IS NULL',
                variables: [Variable.withString(document.id)],
              )
              .getSingleOrNull();
          if (clean != null) {
            final data = await (await _getCipher()).open(
              document.id,
              clean.read<String>('content'),
            );
            await _JournalBase.write(
              this,
              document.id,
              clean.read<int>('version'),
              document.withData(data),
            );
          }
          if (history != null && !document.isNote) {
            await _historyTable();
            final payload = await (await _getCipher()).seal(
              'history/${document.id}',
              {...history, 'base': await _fingerprint(document)},
            );
            await db.customStatement(
              'INSERT OR REPLACE INTO creative_history(id,payload) VALUES(?,?)',
              [document.id, payload],
            );
          }
          await _write(document);
          await _dirty(document.id, false);
  }

  /// Remove only the grouping metadata, using the latest stored documents and
  /// the existing encrypted save/sync path. No notebook or asset is deleted.
  Future<void> removeFolder(String folder) {
    if (folder.trim().isEmpty) {
      throw ArgumentError('Cannot remove All');
    }
    return _serialize(() => db.transaction(() async {
      final rows = await db.select(db.journals).get();
      final books = rows.where((row) => row.id.startsWith('hds-book-'));
      if (books.isEmpty) return;
      final cipher = await _getCipher();
      await _historyTable();
      for (final row in books) {
        final doc = CreativeDocument.owned(
          row.id, row.createdAt, row.updatedAt,
          await cipher.open(row.id, row.content),
        );
        if (doc.data['folder'] != folder) continue;
        if (editing.contains(doc.id)) {
          throw StateError('Close the notebook before removing its folder.');
        }
        final historyRow = await db.customSelect(
          'SELECT payload FROM creative_history WHERE id=?',
          variables: [Variable.withString(doc.id)],
        ).getSingleOrNull();
        JournalMap? history;
        if (historyRow != null) {
          final data = await cipher.open('history/${doc.id}', historyRow.read<String>('payload'));
          if (data['base'] == await _fingerprint(doc)) history = data;
        }
        await _saveDocument(doc.withData({...doc.data, 'folder': ''}), history: history);
      }
    }));
  }

  Future<void> _write(CreativeDocument document) async {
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
  }

  Future<void> delete(String id) => _serialize(() async {
    if (!isCreativeId(id)) {
      throw ArgumentError('Not a Creative Journal record');
    }
    await db.transaction(() async {
      await _dirty(id, true);
      await removeMedia(id);
      await (db.delete(db.journals)..where((row) => row.id.equals(id))).go();
    });
  });
}
