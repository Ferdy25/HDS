part of 'creative_repository.dart';

typedef JournalRequest = Future<JournalMap> Function(JournalMap payload);

class JournalExpired implements Exception {}

class JournalChanged implements Exception {}

class JournalReplica {
  JournalReplica(
    this.repo,
    this.request,
    this.account,
    this.secret,
    this.current, {this.drive,}
  );
  final CreativeRepository repo;
  final JournalRequest request;
  final String account;
  final SecretKey secret;
  final bool Function() current;
  final PersonalDrive? drive;
  HdsDatabase get db => repo.db;
  final aes = AesGcm.with256bits();
  int recovered = 0, copies = 0, postponed = 0, received = 0, sent = 0;
  void _check() {
    if (!current()) {
      throw JournalExpired();
    }
  }

  Future<JournalMap> _api(JournalMap q) async {
    _check();
    final response = await request(q);
    _check();
    return response;
  }

  Future<void> run() async {
    _check();
    await repo.flush();
    await repo._clock();
    await repo._mediaTable();
    // Backfill existing V12.8 data and locally imported guest documents.
    await db.customStatement(
      """INSERT OR IGNORE INTO creative_clock(id,stamp,dirty,deleted)
      SELECT id,lower(hex(randomblob(16))),1,0 FROM journals
      WHERE id LIKE 'hds-note-%' OR id LIKE 'hds-book-%'""",
    );
    final remote = <String, JournalMap>{};
    var after = '';
    while (true) {
      final rows = ((await _api({'op': 'list', 'doc': after}))['heads'] as List)
          .cast<JournalMap>();
      for (final r in rows) {
        final id = r['doc'] as String;
        if (id.compareTo(after) <= 0 ||
            !RegExp(r'^hds-(book|note)-[0-9a-f]{32}$').hasMatch(id)) {
          throw const FormatException();
        }
        remote[id] = r;
        after = id;
      }
      if (rows.length < 6) {
        break;
      }
    }
    final clocks = await db.customSelect('SELECT * FROM creative_clock').get();
    final local = {for (final row in clocks) row.read<String>('id'): row.data};
    for (final id in {...remote.keys, ...local.keys}) {
      _check();
      final h = remote[id], c = local[id];
      final version = c?['version'] as int? ?? 0,
          server = h?['version'] as int? ?? 0;
      if (version > server) {
        throw JournalChanged();
      }
      final migrating = drive != null && h != null &&
          (h['refs'] as List).any((r) => r['drive'] == null);
      if (version == server && c?['dirty'] != 1 && !migrating) {
        continue;
      }
      // Sending a committed snapshot is safe while its editor is open.
      // Applying a remote version is deferred so it cannot replace a draft.
      if (repo.editing.contains(id) &&
          (server > version || !id.startsWith('hds-book-'))) {
        postponed++;
        continue;
      }
      if (h != null && server > version) {
        final merged = await _receive(id, c, h);
        if (merged != null) await _send(id, merged, h);
      } else if (c != null) {
        await _send(id, c, h);
      }
    }
  }

  Future<JournalMap> _upload(String id, Uint8List bytes) async {
    if (drive != null) {
      final n = (bytes.length + CreativeRepository._blockSize - 1) ~/
          CreativeRepository._blockSize;
      return _uploadDrive(id, n, _byteBlocks(bytes));
    }
    final blob = journalId();
    final n =
        (bytes.length + CreativeRepository._blockSize - 1) ~/
        CreativeRepository._blockSize;
    for (int i = 0; i < n; i++) {
      final start = i * CreativeRepository._blockSize;
      final end = (start + CreativeRepository._blockSize).clamp(
        0,
        bytes.length,
      );
      final box = await aes.encrypt(
        Uint8List.sublistView(bytes, start, end),
        secretKey: secret,
        aad: utf8.encode('$account/$id/$blob/$i/$n'),
      );
      await _api({
        'op': 'put',
        'doc': id,
        'blob': blob,
        'seq': i,
        'data': base64Encode(box.concatenation()),
      });
    }
    return {'blob': blob, 'n': n};
  }

  Stream<Uint8List> _byteBlocks(Uint8List bytes) async* {
    for (var start = 0; start < bytes.length; start += CreativeRepository._blockSize) {
      final end = (start + CreativeRepository._blockSize).clamp(0, bytes.length);
      yield Uint8List.sublistView(bytes, start, end);
    }
  }

  Future<JournalMap> _uploadAsset(String id, String asset) async {
    if (drive == null) return _upload(id, await repo.readAsset(id, asset));
    final row = await db.customSelect(
      'SELECT COUNT(*) AS n,MAX(seq) AS last FROM creative_assets_v1 WHERE owner=? AND asset=?',
      variables: [Variable.withString(id), Variable.withString(asset)],
    ).getSingle();
    final n = row.read<int>('n');
    if (n < 1 || row.readNullable<int>('last') != n - 1) {
      throw const FormatException('Missing local media');
    }
    return _uploadDrive(id, n, repo.assetBlocks(id, asset));
  }

  Future<JournalMap> _uploadDrive(String id, int n, Stream<Uint8List> stream) async {
    if (n < 1 || n > 16384) throw const FormatException('Invalid media size');
    final blob = journalId();
    final groups = <String>[];
    final buffer = BytesBuilder(copy: false);
    var i = 0;
    await for (final bytes in stream) {
      _check();
      if (i >= n || bytes.isEmpty || bytes.length > CreativeRepository._blockSize ||
          (i < n - 1 && bytes.length != CreativeRepository._blockSize)) {
        throw const FormatException('Invalid media block');
      }
      final box = await aes.encrypt(bytes, secretKey: secret,
        aad: utf8.encode('$account/$id/$blob/$i/$n'));
      buffer.add(box.concatenation());
      i++;
      if (i % driveGroupSize == 0 || i == n) {
        final file = await drive!.writeGroup('$blob-${groups.length}', buffer.takeBytes());
        _check();
        groups.add(file);
      }
    }
    if (i != n) throw const FormatException('Missing media block');
    return {'blob': blob, 'n': n, 'drive': groups};
  }

  Future<Uint8List> _download(String id, JournalMap ref) async {
    final blob = ref['blob'] as String, n = ref['n'] as int;
    if (n < 1 || n > 16384) {
      throw const FormatException();
    }
    final bytes = BytesBuilder(copy: false);
    final rawGroups = ref['drive'];
    if (rawGroups != null) {
      if (drive == null || rawGroups is! List ||
          rawGroups.length != (n + driveGroupSize - 1) ~/ driveGroupSize) {
        throw const FormatException('Invalid Drive references');
      }
      var i = 0;
      for (final file in rawGroups) {
        _check();
        final group = await drive!.readGroup(file as String);
        _check();
        var offset = 0;
        final count = (n - i).clamp(0, driveGroupSize);
        for (var k = 0; k < count; k++, i++) {
          final end = i == n - 1 ? group.length : offset + driveBlockSize;
          if (end > group.length || end - offset < 29 ||
              end - offset > driveBlockSize) {
            throw const FormatException('Invalid encrypted Drive block');
          }
          final box = SecretBox.fromConcatenation(
            Uint8List.sublistView(group, offset, end), nonceLength: 12, macLength: 16);
          bytes.add(await aes.decrypt(box, secretKey: secret,
            aad: utf8.encode('$account/$id/$blob/$i/$n')));
          offset = end;
        }
        if (offset != group.length) throw const FormatException('Unexpected Drive data');
      }
      if (i != n) throw const FormatException('Missing Drive data');
      return bytes.takeBytes();
    }
    for (int i = 0; i < n; i++) {
      final result = await _api({
        'op': 'get',
        'doc': id,
        'blob': blob,
        'seq': i,
      });
      final box = SecretBox.fromConcatenation(
        base64Decode(result['data']),
        nonceLength: 12,
        macLength: 16,
      );
      bytes.add(
        await aes.decrypt(
          box,
          secretKey: secret,
          aad: utf8.encode('$account/$id/$blob/$i/$n'),
        ),
      );
    }
    return bytes.takeBytes();
  }

  Future<CreativeDocument?> _read(String id) async {
    final row = await (db.select(
      db.journals,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) {
      return null;
    }
    return CreativeDocument(
      id,
      row.createdAt,
      row.updatedAt,
      await (await repo._getCipher()).open(id, row.content),
    );
  }

  Future<bool> _stable(
    String id,
    JournalMap? expected, {
    bool sending = false,
  }) async {
    final row = await db
        .customSelect(
          'SELECT stamp,version FROM creative_clock WHERE id=?',
          variables: [Variable.withString(id)],
        )
        .getSingleOrNull();
    _check();
    return ((sending && id.startsWith('hds-book-')) ||
            !repo.editing.contains(id)) &&
        row?.data['stamp'] == expected?['stamp'] &&
        row?.data['version'] == expected?['version'];
  }

  Set<String> _assets(dynamic data) {
    final ids = <String>{};
    void visit(dynamic v) {
      if (v is Map) {
        if (v['asset'] is String) {
          ids.add(v['asset'] as String);
        }
        v.values.forEach(visit);
      } else if (v is List) {
        v.forEach(visit);
      }
    }

    visit(data);
    return ids;
  }

  Future<void> _send(String id, JournalMap clock, JournalMap? previousHead) async {
    final doc = await _read(id);
    if ((doc == null) != (clock['deleted'] == 1) ||
        !await _stable(id, clock, sending: true)) {
      postponed++;
      return;
    }
    final prior = jsonDecode(clock['assets']) as JournalMap;
    final media = <String, JournalMap>{};
    for (final asset in _assets(doc?.data)) {
      final previous = prior[asset];
      media[asset] = previous is Map<String, dynamic> &&
          (drive == null || previous['drive'] != null)
          ? previous : await _uploadAsset(id, asset);
    }
    final version = clock['version'] as int;
    final wire = {
      'format': 1,
      'version': version + 1,
      'deleted': doc == null,
      'assets': media,
      if (doc != null) ...{
        'created': doc.createdAt.toUtc().toIso8601String(),
        'updated': doc.updatedAt.toUtc().toIso8601String(),
        'data': doc.data,
      },
    };
    final head = await _upload(id, utf8.encode(jsonEncode(wire)));
    if (!await _stable(id, clock, sending: true)) {
      postponed++;
      return;
    }
    // An interrupted acknowledgement is recognized by this unique encrypted blob.
    await db.customStatement(
      'UPDATE creative_clock SET last_blob=? WHERE id=? AND stamp=?',
      [head['blob'], id, clock['stamp']],
    );
    final result = await _api({
      'op': 'commit',
      'doc': id,
      'version': version,
      'refs': [head, ...media.values],
    });
    if (result['version'] != version + 1) {
      throw JournalChanged();
    }
    await db.transaction(() async {
      await _JournalBase.write(repo, id, version + 1, doc);
      await db.customStatement(
        "UPDATE creative_clock SET version=?,dirty=CASE WHEN stamp=? THEN 0 ELSE 1 END,assets=?,last_blob='' WHERE id=? AND version=?",
        [version + 1, clock['stamp'], jsonEncode(media), id, version],
      );
    });
    sent++;
    if (drive != null && previousHead != null) {
      // Only after a successful CAS acknowledgement, retire superseded Drive
      // ciphertext. Never touch the retained server copy or other user files.
      final keep = <String>{
        for (final ref in [head, ...media.values])
          ...((ref['drive'] as List?) ?? const []).cast<String>(),
      };
      for (final ref in previousHead['refs'] as List) {
        for (final file in ((ref['drive'] as List?) ?? const []).cast<String>()) {
          if (!keep.contains(file) && current()) {
            try {
              await drive!.deleteGroup(file);
            } catch (_) {
              // Cleanup is optional; failed deletion never affects sync.
            }
          }
        }
      }
    }
  }

  Future<JournalMap?> _receive(
    String id,
    JournalMap? local,
    JournalMap remote,
  ) async {
    final head = (remote['refs'] as List).first as JournalMap;
    final wire =
        jsonDecode(utf8.decode(await _download(id, head))) as JournalMap;
    final version = remote['version'] as int;
    if (wire['format'] != 1 ||
        wire['version'] != version ||
        wire['deleted'] is! bool) {
      throw const FormatException();
    }
    final media = wire['assets'] as JournalMap;
    final prior = jsonDecode(local?['assets'] ?? '{}') as JournalMap;
    final removed = wire['deleted'] == true;
    final incoming = removed
        ? null
        : CreativeDocument(
            id,
            DateTime.parse(wire['created']).toLocal(),
            DateTime.parse(wire['updated']).toLocal(),
            wire['data'],
          );
    if (incoming != null &&
        (!incoming.isNote && incoming.pages.isEmpty ||
            !media.keys.toSet().containsAll(_assets(incoming.data)))) {
      throw const FormatException();
    }
    final own = local?['last_blob'] == head['blob'];
    final fresh = <String, Uint8List>{};
    if (!own) {
      for (final key in media.keys) {
        if (prior[key]?['blob'] != media[key]['blob'] ||
            local?['deleted'] == 1) {
          fresh[key] = await _download(id, media[key]);
        }
      }
    }
    JournalMap? sendAfterMerge;
    await repo._serialize(
      () => db.transaction(() async {
        if (!await _stable(id, local)) {
          postponed++;
          return;
        }
        if (own) {
          await _JournalBase.write(repo, id, version, incoming);
          // If an additional edit arrived after sending, leave it dirty.
          final now = await _read(id);
          final matches = now == null
              ? removed
              : !removed && jsonEncode(now.data) == jsonEncode(incoming!.data);
          await db.customStatement(
            "UPDATE creative_clock SET version=?,dirty=?,assets=?,last_blob='' WHERE id=?",
            [version, matches ? 0 : 1, jsonEncode(media), id],
          );
          return;
        }
        var applied = incoming;
        if (local?['dirty'] == 1) {
          final original = await _read(id);
          if (original != null && incoming != null) {
            applied = await _reconcile(
              original,
              incoming,
              local!['version'] as int,
            );
          }
          if (original != null && applied == null) {
            applied = incoming;
            final fork =
                'hds-${original.isNote ? 'note' : 'book'}-${journalId()}';
            final copy = CreativeDocument(
              fork,
              original.createdAt,
              DateTime.now(),
              {...original.data, 'title': '${original.title} (conflict copy)'},
            );
            await repo.transferMedia(id, repo, targetOwner: fork);
            await repo._write(copy);
            await repo._dirty(fork, false);
            copies++;
          } else if (original == null && !removed) {
            copies++;
          }
        }
        if (incoming == null) {
          await repo.removeMedia(id);
          await (db.delete(db.journals)..where((r) => r.id.equals(id))).go();
        } else {
          final cipher = await repo._getCipher();
          for (final entry in fresh.entries) {
            final bytes = entry.value;
            await db.customStatement(
              'DELETE FROM creative_assets_v1 WHERE owner=? AND asset=?',
              [id, entry.key],
            );
            for (
              int start = 0;
              start < bytes.length;
              start += CreativeRepository._blockSize
            ) {
              final seq = start ~/ CreativeRepository._blockSize;
              final end = (start + CreativeRepository._blockSize).clamp(
                0,
                bytes.length,
              );
              final box = await aes.encrypt(
                Uint8List.sublistView(bytes, start, end),
                secretKey: cipher.key,
                aad: utf8.encode('$id/${entry.key}/$seq'),
              );
              await db.customStatement(
                'INSERT INTO creative_assets_v1 VALUES(?,?,?,?)',
                [id, entry.key, seq, box.concatenation()],
              );
            }
          }
          await repo._write(applied!);
        }
        _check();
        await _JournalBase.write(repo, id, version, incoming);
        final dirty = !identical(applied, incoming);
        final stamp = journalId();
        await db.customStatement(
          'INSERT OR REPLACE INTO creative_clock(id,stamp,version,dirty,deleted,assets) VALUES(?,?,?,?,?,?)',
          [
            id,
            stamp,
            version,
            dirty ? 1 : 0,
            removed ? 1 : 0,
            jsonEncode(media),
          ],
        );
        if (dirty) {
          sendAfterMerge = {
            'stamp': stamp,
            'version': version,
            'assets': jsonEncode(media),
            'deleted': 0,
          };
        }
        received++;
      }),
    );
    return sendAfterMerge;
  }
}
