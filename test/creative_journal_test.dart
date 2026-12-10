import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/features/journal/data/creative_repository.dart';
import 'package:hds/features/journal/domain/creative_document.dart';

void main() {
  test('Notebook stores independent pages and object geometry', () {
    final doc = CreativeDocument.create(
      note: false,
      title: 'My book',
      color: 0xFF8B5CF6,
    );
    final data = copyJournalMap(doc.data);
    final pages = (data['pages'] as List).cast<JournalMap>();
    pages.add(newJournalPage());
    (pages[0]['elements'] as List).add({
      'type': 'text',
      'x': 24,
      'y': 50,
      'rotation': .2,
    });
    final next = doc.withData(data);
    expect(doc.pages.length, 1);
    expect(next.pages.length, 2);
    expect(next.pages[1]['elements'], isEmpty);
    expect((next.pages[0]['elements'] as List).first['x'], 24);
  });

  test(
    'Cipher round trips content and binds it to document identity',
    () async {
      final cipher = JournalCipher(await AesGcm.with256bits().newSecretKey());
      final raw = await cipher.seal('id-a', {'title': 'private sentence'});
      expect(raw, isNot(contains('private sentence')));
      expect((await cipher.open('id-a', raw))['title'], 'private sentence');
      await expectLater(cipher.open('id-b', raw), throwsA(anything));
    },
  );

  test(
    'Repository saves encrypted notes and notebooks independently',
    () async {
      final db = HdsDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final key = await AesGcm.with256bits().newSecretKey();
      final repo = CreativeRepository(db, keyLoader: () async => key);
      final book = CreativeDocument.create(
        note: false,
        title: 'Secret title',
        color: 0xFF8B5CF6,
      );
      final note = CreativeDocument.create(
        note: true,
        title: 'Private note',
        color: 0xFFFFE070,
      );
      await repo.save(book);
      await repo.save(
        note.withData(copyJournalMap(note.data)..['body'] = 'Private body'),
      );
      final rows = await db.select(db.journals).get();
      expect(rows.length, 2);
      expect(
        rows.every(
          (row) =>
              !row.content.contains('Private') &&
              !row.content.contains('Secret'),
        ),
        isTrue,
      );
      final docs = await repo.watch().first;
      expect(docs.firstWhere((doc) => doc.isNote).body, 'Private body');
      await repo.delete(note.id);
      expect((await repo.watch().first).single.id, book.id);
    },
  );
}
