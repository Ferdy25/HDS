import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/features/journal/data/creative_repository.dart';
import 'package:hds/features/journal/domain/creative_document.dart';

void main() {
  test('Untitled sticky notes persist separately from books and keep Home visibility', () async {
    final db = HdsDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final key = await AesGcm.with256bits().newSecretKey();
    final repo = CreativeRepository(db, keyLoader: () async => key);
    final note = CreativeDocument.create(
      note: true,
      title: '',
      color: 0xFFFFE070,
    );
    final book = CreativeDocument.create(
      note: false,
      title: 'My notebook',
      color: 0xFF8B5CF6,
    );
    await repo.save(
      note.withData(
        copyJournalMap(note.data)
          ..['body'] = 'A note without a title'
          ..['showOnHome'] = false,
      ),
    );
    await repo.save(book);
    final all = await repo.watch().first;
    final saved = all.singleWhere((doc) => doc.isNote);
    expect(saved.title, isEmpty);
    expect(saved.body, 'A note without a title');
    expect(saved.data['showOnHome'], false);
    expect(all.singleWhere((doc) => !doc.isNote).id, book.id);
    await repo.save(
      saved.withData(copyJournalMap(saved.data)..['showOnHome'] = true),
    );
    final updated = await repo.watch().first;
    expect(updated.singleWhere((doc) => doc.isNote).data['showOnHome'], true);
    expect(updated.singleWhere((doc) => !doc.isNote).pages.length, 1);
  });
}
