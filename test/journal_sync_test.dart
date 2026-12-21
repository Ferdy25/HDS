import 'dart:typed_data';
import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/core/sync/habit_sync_transport.dart';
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

CreativeRepository device() {
  final db = HdsDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  return CreativeRepository(
    db,
    keyLoader: () => AesGcm.with256bits().newSecretKey(),
  );
}

void main() {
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
