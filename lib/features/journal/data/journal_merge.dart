part of 'creative_repository.dart';

// Keep only compact fingerprints of the last acknowledged fields and pages.
// The local journal key also protects these from offline content guessing.
class _JournalBase {
  static const transient = {'revisions', 'lastEditPage', 'lastEditElement'};
  static Future<JournalMap> fingerprint(CreativeDocument d) async {
    final sha = Sha256();
    Future<String> digest(dynamic value) async =>
        base64Encode((await sha.hash(utf8.encode(jsonEncode(value)))).bytes);
    final out = <String, dynamic>{};
    for (final field in d.data.entries) {
      if (transient.contains(field.key) || field.key == 'pages') continue;
      out[field.key] = await digest(field.value);
    }
    out['pages'] = [for (final page in d.pages) page['id']];
    out['pageHashes'] = {
      for (final page in d.pages) '${page['id']}': await digest(page),
    };
    return out;
  }

  static Future<void> write(
    CreativeRepository repo,
    String id,
    int version,
    CreativeDocument? doc,
  ) async {
    final db = repo.db;
    if (doc == null) {
      await db.customStatement('DELETE FROM creative_base WHERE id=?', [id]);
      return;
    }
    final cipher = await repo._getCipher();
    final body = await cipher.seal('sync/$id/$version', await fingerprint(doc));
    await db.customStatement(
      'INSERT OR REPLACE INTO creative_base(id,version,payload) VALUES(?,?,?)',
      [id, version, body],
    );
  }

  static Future<JournalMap?> read(
    CreativeRepository repo,
    String id,
    int version,
  ) async {
    final row = await repo.db
        .customSelect(
          'SELECT payload FROM creative_base WHERE id=? AND version=?',
          variables: [Variable.withString(id), Variable.withInt(version)],
        )
        .getSingleOrNull();
    if (row == null) return null;
    return (await repo._getCipher()).open(
      'sync/$id/$version',
      row.read<String>('payload'),
    );
  }
}

extension _JournalMerge on JournalReplica {
  /// Return null only for incompatible Quick Note edits. Notebook alternatives
  /// live in the restorable history of the same book, retaining local assets.
  Future<CreativeDocument?> _reconcile(
    CreativeDocument local,
    CreativeDocument remote,
    int version,
  ) async {
    final l = await _JournalBase.fingerprint(local);
    final r = await _JournalBase.fingerprint(remote);
    final base = await _JournalBase.read(repo, local.id, version);
    final next = copyJournalMap(remote.data);
    bool conflict = false, changed = false;
    bool takeLocal(dynamic a, dynamic b, dynamic old) {
      if (a == b || (base != null && a == old)) return false;
      if (base != null && b == old) return true;
      conflict = true;
      return false;
    }

    for (final field in {
      ...l.keys,
      ...r.keys,
    }..removeAll({'pages', 'pageHashes'})) {
      if (l[field] == r[field]) continue;
      if (field == 'layout' && base == null) {
        // An old device has no common checkpoint. Preserve explicit Book mode.
        if (local.data[field] == 'Book') {
          next[field] = 'Book';
          changed = true;
        }
        continue;
      }
      if (takeLocal(l[field], r[field], base?[field])) {
        if (local.data.containsKey(field)) {
          next[field] = local.data[field];
        } else {
          next.remove(field);
        }
        changed = true;
      }
    }
    if (!local.isNote) {
      final left = {for (final p in local.pages) p['id']: p};
      final right = {for (final p in remote.pages) p['id']: p};
      final ids = [...(r['pages'] as List)];
      final oldIds = base?['pages'] as List? ?? const [];
      final oldPages = base?['pageHashes'] as Map? ?? const {};
      final pages = <JournalMap>[];
      if (left.length != local.pages.length ||
          right.length != remote.pages.length ||
          left.containsKey(null) ||
          right.containsKey(null)) {
        conflict = true;
      } else {
        final localOrder = jsonEncode(l['pages']),
            remoteOrder = jsonEncode(ids);
        if (localOrder != remoteOrder) {
          if (base != null && remoteOrder == jsonEncode(oldIds)) {
            ids
              ..clear()
              ..addAll(l['pages']);
          } else if (base == null || localOrder != jsonEncode(oldIds)) {
            // Preserve new pages from both devices. Concurrent moves or
            // deletions retain a recoverable local snapshot.
            if (oldIds.any(
                  (id) => !left.containsKey(id) || !right.containsKey(id),
                ) ||
                jsonEncode(left.keys.where(oldIds.contains).toList()) !=
                    jsonEncode(right.keys.where(oldIds.contains).toList())) {
              conflict = true;
            }
            for (final id in left.keys) {
              if (!right.containsKey(id) && !oldIds.contains(id)) ids.add(id);
            }
          }
        }
        for (final id in {...ids, ...left.keys, ...right.keys}) {
          final useLocal = takeLocal(
            l['pageHashes'][id],
            r['pageHashes'][id],
            oldPages[id],
          );
          final page = useLocal ? left[id] : right[id];
          if (page != null) pages.add(page);
        }
        if (pages.isNotEmpty && jsonEncode(pages) != jsonEncode(remote.pages)) {
          next['pages'] = pages;
          changed = true;
          if (pages.any((p) => p['id'] == local.data['lastEditPage'])) {
            next['lastEditPage'] = local.data['lastEditPage'];
            next['lastEditElement'] = local.data['lastEditElement'];
          }
        }
      }
    }
    if (conflict && local.isNote) return null;
    if (!changed && !conflict) return remote;
    final history = [...remote.revisions];
    if (conflict) {
      history.add({
        'at': DateTime.now().toUtc().toIso8601String(),
        'recovered': true,
        'snapshot': local.snapshot(),
      });
      recovered++;
    }
    if (history.length > 20) history.removeRange(0, history.length - 20);
    next['revisions'] = history;
    return remote.withData(next);
  }
}
