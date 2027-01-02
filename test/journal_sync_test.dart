import 'dart:typed_data';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/core/sync/habit_sync_transport.dart';
import 'package:hds/core/sync/personal_drive.dart';
import 'package:hds/features/journal/data/creative_repository.dart';
import 'package:hds/features/journal/domain/creative_document.dart';

class _Feed {
  final heads = <String, JournalMap>{}, blocks = <String, String>{};
  Future<JournalMap> send(JournalMap q) async {
    final id = q['doc'] as String;
    final chunk = '$id/${q['blob']}/${q['seq']}';
    switch (q['op']) {
      case 'list':
        final ids = heads.keys.where((v) => v.compareTo(id) > 0).toList()
          ..sort();
        return {
          'heads': [for (final key in ids.take(6)) heads[key]],
        };
      case 'put':
        blocks[chunk] = q['data'];
        return {'ok': true};
      case 'get':
        return {'data': blocks[chunk]};
      case 'commit':
        if ((heads[id]?['version'] ?? 0) != q['version']) {
          throw JournalChanged();
        }
        return heads[id] = {
          'doc': id,
          'version': q['version'] + 1,
          'refs': q['refs'],
        };
    }
    throw StateError('unexpected op');
  }
}

class _DriveMemory extends PersonalDrive {
  final files = <String, Uint8List>{};
  bool failWrite = false;
  int next = 0;
  @override
  Future<String> writeGroup(String name, Uint8List ciphertext) async {
    if (failWrite) throw const DriveUnavailable('Simulated Drive interruption');
    final id = 'mock-drive-file-${next++}';
    files[id] = Uint8List.fromList(ciphertext);
    return id;
  }

  @override
  Future<Uint8List> readGroup(String id) async {
    final file = files[id];
    if (file == null) throw const DriveUnavailable('Missing file');
    return Uint8List.fromList(file);
  }

  @override
  Future<void> deleteGroup(String id) async {
    files.remove(id);
  }
}

CreativeRepository device() {
  final db = HdsDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  return CreativeRepository(
    db,
    keyLoader: () => AesGcm.with256bits().newSecretKey(),
  );
}

void main() {
  test('Drive migration preserves legacy snapshots and syncs encrypted attachments', () async {
    final a = device(), b = device(), feed = _Feed(), drive = _DriveMemory();
    addTearDown(drive.close);
    final key = await AesGcm.with256bits().newSecretKey();
    final book = CreativeDocument.create(note: false, title: 'private-book', color: 1);
    final bytes = Uint8List.fromList(List.generate(5200000, (i) => i % 251));
    final asset = await a.putAsset(book.id, bytes);
    book.pages.first['elements'].add({'type': 'image', 'asset': asset});
    await a.save(book);
    await JournalReplica(a, feed.send, 'owner', key, () => true).run();
    final legacyBlocks = Map<String, String>.of(feed.blocks);
    final oldVersion = feed.heads[book.id]!['version'];
    JournalReplica replica(CreativeRepository repo) =>
        JournalReplica(repo, feed.send, 'owner', key, () => true, drive: drive);
    drive.failWrite = true;
    await expectLater(replica(a).run(), throwsA(isA<DriveUnavailable>()));
    expect(feed.heads[book.id]!['version'], oldVersion);
    expect(feed.blocks, legacyBlocks);
    drive.failWrite = false;
    await replica(a).run();
    final head = feed.heads[book.id]!;
    expect(head['version'], oldVersion + 1);
    expect((head['refs'] as List).every((ref) => ref['drive'] is List), isTrue);
    expect(feed.blocks, legacyBlocks); // No new ciphertext through the HDS API.
    for (final group in drive.files.values) {
      expect(group.length, lessThanOrEqualTo(driveGroupLimit));
      expect(utf8.decode(group, allowMalformed: true), isNot(contains('private-book')));
    }
    await replica(b).run();
    expect((await b.watch().first).single.title, book.title);
    expect(await b.readAsset(book.id, asset), bytes);
    final changed = (await b.watch().first).single;
    changed.pages.first['paper'] = 'Lined';
    await b.save(changed);
    await replica(b).run();
    await replica(a).run();
    expect((await a.watch().first).single.pages.first['paper'], 'Lined');
    expect(await a.readAsset(book.id, asset), bytes);
    final idle = replica(a);
    await idle.run();
    expect(idle.sent + idle.received, 0);
    expect(feed.blocks, legacyBlocks);
  });

  test(
    'An open notebook sends Book mode but incoming edits wait for the draft',
    () async {
      final a = device(), b = device(), feed = _Feed();
      final key = await AesGcm.with256bits().newSecretKey();
      JournalReplica sync(CreativeRepository x) =>
          JournalReplica(x, feed.send, 'owner', key, () => true);
      final book = CreativeDocument.create(
        note: false,
        title: 'Open',
        color: 1,
      );
      await a.save(book);
      await sync(a).run();
      await sync(b).run();
      a.editing.add(book.id);
      await a.save(book.withData({...book.data, 'layout': 'Book'}));
      await sync(a).run();
      await sync(b).run();
      final other = (await b.watch().first).single;
      expect(other.data['layout'], 'Book');
      await b.save(other.withData({...other.data, 'layout': 'Vertical'}));
      await sync(b).run();
      final check = sync(a);
      await check.run();
      expect(check.postponed, 1);
      expect((await a.watch().first).single.data['layout'], 'Book');
      a.editing.clear();
      await sync(a).run();
      expect((await a.watch().first).single.data['layout'], 'Vertical');
    },
  );
  for (final situation in [
    'same edit',
    'different pages',
    'same page',
    'mode only',
    'old client',
  ]) {
    test('One notebook across two devices / $situation', () async {
      final a = device(), b = device(), feed = _Feed();
      final key = await AesGcm.with256bits().newSecretKey();
      JournalReplica sync(CreativeRepository local) =>
          JournalReplica(local, feed.send, 'owner', key, () => true);
      final original = CreativeDocument.create(
        note: false,
        title: '88',
        color: 1,
      );
      original.data['layout'] = 'Vertical';
      original.pages.add(newJournalPage());
      await a.save(original);
      await sync(a).run();
      await sync(b).run();
      if (situation == 'old client') {
        await b.db.customStatement('DELETE FROM creative_base');
      }
      final first = (await a.watch().first).single;
      final second = (await b.watch().first).single;
      first.data['layout'] = 'Book';
      first.pages.first['paper'] = 'Lined';
      if (situation == 'same edit') {
        second.data['layout'] = 'Book';
        second.pages.first['paper'] = 'Lined';
      } else if (situation == 'same page') {
        second.pages.first['paper'] = 'Square';
      } else if (situation != 'mode only') {
        second.pages.last['paper'] = 'Plain';
      }
      await a.save(first);
      await b.save(second);
      await sync(a).run();
      final pull = sync(b);
      await pull.run();
      expect(pull.copies, 0);
      await sync(a).run();
      for (final db in [a, b]) {
        final doc = (await db.watch().first).single;
        expect(doc.title, '88');
        expect(doc.data['layout'], 'Book');
        expect(doc.pages.first['paper'], 'Lined');
        if (situation == 'different pages' || situation == 'old client') {
          expect(doc.pages.last['paper'], 'Plain');
        }
        if (situation == 'same page') {
          expect(doc.revisions.last['snapshot']['pages'][0]['paper'], 'Square');
        } else {
          expect(doc.revisions, isEmpty);
        }
      }
      final idle = sync(b);
      await idle.run();
      expect(idle.sent + idle.received, 0);
      expect(feed.heads.length, 1);
    });
  }

  const integration = bool.fromEnvironment('HDS_JOURNAL_LOCAL_INTEGRATION');
  test('Two independent devices exchange a notebook, attachments, edits, notes, conflict and delete', () async {
    final a = device(), b = device();
    final key = await AesGcm.with256bits().newSecretKey();
    final fake = _Feed();
    JournalRequest send = fake.send;
    if (integration) {
      final client = HttpHabitSyncTransport(baseUrl: 'http://127.0.0.1:8080');
      addTearDown(client.close);
      send = (q) async {
        final response = await client.journal('1', q);
        if (response.status == 409) {
          throw JournalChanged();
        }
        expect(response.status, 200, reason: response.body.toString());
        return response.body;
      };
      await send({'op': 'init', 'proof': 'a' * 64});
      expect((await client.journal('2', {'op': 'status'})).body['proof'], '');
      expect((await client.journal('wrong', {'op': 'status'})).status, 401);
    }
    JournalReplica replica(CreativeRepository repo) =>
        JournalReplica(repo, send, 'account1', key, () => true);
    final note = CreativeDocument.create(
      note: true,
      title: 'Private',
      color: 1,
    );
    final book = CreativeDocument.create(note: false, title: 'Trip', color: 2);
    final bytes = Uint8List.fromList(List.generate(524295, (i) => i % 251));
    final asset = await a.putAsset(book.id, bytes);
    (book.pages.first['elements'] as List).add({
      'asset': asset,
      'type': 'image',
    });
    await a.save(book);
    await a.save(note);
    await replica(a).run();
    if (integration) {
      expect((await clientList('2'))['heads'], isEmpty);
      await expectLater(
        send({
          'op': 'commit',
          'doc': book.id,
          'version': 0,
          'refs': [
            {'blob': 'a' * 32, 'n': 1},
          ],
        }),
        throwsA(isA<JournalChanged>()),
      );
    }
    expect(jsonEncode(fake.blocks), isNot(contains('Private')));
    await replica(b).run();
    expect(await b.readAsset(book.id, asset), orderedEquals(bytes));
    expect(await b.watch().first, hasLength(2));
    final bNote = (await b.watch().first).firstWhere((d) => d.isNote);
    await b.save(bNote.withData({...bNote.data, 'body': 'hello'}));
    await replica(b).run();
    a.editing.add(note.id);
    await replica(a).run();
    expect((await a.watch().first).firstWhere((d) => d.isNote).body, '');
    a.editing.clear();
    await replica(a).run();
    expect((await a.watch().first).firstWhere((d) => d.isNote).body, 'hello');
    await a.save(note.withData({...note.data, 'body': 'mobile'}));
    await b.save(note.withData({...note.data, 'body': 'browser'}));
    await replica(a).run();
    await replica(b).run();
    await replica(b).run();
    await replica(a).run();
    expect(
      (await a.watch().first).map((d) => d.body),
      containsAll(['mobile', 'browser']),
    );
    await a.delete(book.id);
    await replica(a).run();
    await replica(b).run();
    expect((await b.watch().first).every((d) => d.isNote), true);
    await expectLater(b.readAsset(book.id, asset), throwsStateError);
  });
  test(
    'Wrong key refuses import, existing local notes stay untouched',
    () async {
      final remote = _Feed(), a = device(), b = device();
      final doc = CreativeDocument.create(
        note: true,
        title: 'Only local',
        color: 1,
      );
      await a.save(doc);
      final k = await AesGcm.with256bits().newSecretKey();
      await JournalReplica(a, remote.send, 'account1', k, () => true).run();
      await expectLater(
        JournalReplica(
          b,
          remote.send,
          'account1',
          await AesGcm.with256bits().newSecretKey(),
          () => true,
        ).run(),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      expect(await b.watch().first, isEmpty);
    },
  );
}

Future<JournalMap> clientList(String id) async {
  final http = HttpHabitSyncTransport(baseUrl: 'http://127.0.0.1:8080');
  try {
    return (await http.journal(id, {'op': 'list', 'doc': ''})).body;
  } finally {
    http.close();
  }
}
