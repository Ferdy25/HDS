import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/habit_store_persistence.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/core/database/workspace_import.dart';
import 'package:hds/core/database/workspace_key.dart';
import 'package:hds/core/providers/database_providers.dart';
import 'package:hds/features/accountability/presentation/viewmodels/accountability_viewmodel.dart';
import 'package:hds/features/habits/data/habit_store.dart';
import 'package:hds/features/journal/data/creative_repository.dart';
import 'package:hds/features/journal/domain/creative_document.dart';

HdsDatabase _memory(String key) =>
    HdsDatabase.forTesting(NativeDatabase.memory(), workspaceKey: key);

Future<void> _habit(HdsDatabase db, String id, String title) async {
  final now = DateTime(2026, 12, 14);
  await db
      .into(db.habits)
      .insert(
        HabitsCompanion.insert(
          id: id,
          title: title,
          durationMinutes: 15,
          habitType: 'once',
          createdAt: now,
          updatedAt: now,
        ),
      );
}

void main() {
  test(
    'import reloads an already attached account HabitStore before activation',
    () async {
      final guest = _memory(guestWorkspaceKey);
      final account = _memory(accountWorkspaceKey('a'));
      addTearDown(guest.close);
      addTearDown(account.close);
      final source = HabitStore(seed: false);
      final destination = HabitStore(seed: false);
      final sourcePersistence = await HabitStorePersistence.attach(
        db: guest,
        store: source,
      );
      addTearDown(() async {
        await sourcePersistence.shutdown();
        source.dispose();
      });
      final destinationPersistence = await HabitStorePersistence.attach(
        db: account,
        store: destination,
      );
      addTearDown(() async {
        await destinationPersistence.shutdown();
        destination.dispose();
      });
      final key = await AesGcm.with256bits().newSecretKey();
      source.restorePersistenceSnapshot({
        'habitsByDate': {
          '2026-12-14': [
            {'id': 'guest-test', 'title': 'Imported habit'},
          ],
        },
      });
      await sourcePersistence.flush();
      expect(destination.habitsByDate, isEmpty);
      await WorkspaceImport.copyGuest(
        guest: guest,
        target: account,
        guestJournal: CreativeRepository(guest, keyLoader: () async => key),
        accountJournal: CreativeRepository(account, keyLoader: () async => key),
        guestStore: source,
      );
      expect(destination.habitsByDate, isEmpty);
      await destinationPersistence.reloadAfterImport();
      expect(
        destination.habitsByDate['2026-12-14']?.single['title'],
        'Imported habit',
      );
      expect(
        source.habitsByDate['2026-12-14']?.single['title'],
        'Imported habit',
      );
      expect(await WorkspaceImport.decision(account), WorkspaceImport.imported);
    },
  );

  test('canonical account IDs map to distinct safe workspace names', () {
    expect(
      accountWorkspaceKey('account-a'),
      isNot(accountWorkspaceKey('account-b')),
    );
    expect(
      accountWorkspaceKey('account-a'),
      isNot(accountWorkspaceKey('ACCOUNT-A')),
    );
    expect(accountWorkspaceKey('../guest'), isNot(guestWorkspaceKey));
    expect(
      accountWorkspaceKey('../guest'),
      matches(RegExp(r'^account_[0-9a-f]+$')),
    );
    expect(() => accountWorkspaceKey(' '), throwsFormatException);
  });

  test(
    'Guest and two account databases remain isolated after reopening',
    () async {
      final directory = await Directory.systemTemp.createTemp('hds-workspace-');
      addTearDown(() => directory.delete(recursive: true));
      HdsDatabase open(String key) => HdsDatabase.forTesting(
        NativeDatabase(File('${directory.path}/$key.sqlite')),
        workspaceKey: key,
      );
      final keys = [
        guestWorkspaceKey,
        accountWorkspaceKey('a'),
        accountWorkspaceKey('b'),
      ];
      for (var i = 0; i < keys.length; i++) {
        final db = open(keys[i]);
        try {
          expect(await db.select(db.habits).get(), isEmpty);
          await _habit(db, 'same-id', 'Workspace $i');
        } finally {
          await db.close();
        }
      }
      for (var i = keys.length - 1; i >= 0; i--) {
        final db = open(keys[i]);
        try {
          expect(
            (await db.select(db.habits).get()).single.title,
            'Workspace $i',
          );
        } finally {
          await db.close();
        }
      }
    },
  );

  test(
    'Keep My Progress copies records and re-encrypts notes; retry is safe',
    () async {
      final guest = _memory(guestWorkspaceKey);
      final account = _memory(accountWorkspaceKey('a'));
      final other = _memory(accountWorkspaceKey('b'));
      addTearDown(guest.close);
      addTearDown(account.close);
      addTearDown(other.close);
      final guestKey = await AesGcm.with256bits().newSecretKey();
      final accountKey = await AesGcm.with256bits().newSecretKey();
      final g = CreativeRepository(guest, keyLoader: () async => guestKey);
      final a = CreativeRepository(account, keyLoader: () async => accountKey);
      final note = CreativeDocument.create(
        note: true,
        title: 'Guest secret',
        color: 0xFFFFE070,
      );
      await g.save(note);
      await _habit(guest, 'guest-habit', 'Guest habit');
      final store = HabitStore(seed: false);
      addTearDown(store.dispose);
      Future<void> copy() => WorkspaceImport.copyGuest(
        guest: guest,
        target: account,
        guestJournal: g,
        accountJournal: a,
        guestStore: store,
      );
      await copy();
      await copy();
      expect(await WorkspaceImport.decision(account), WorkspaceImport.imported);
      expect(
        (await account.select(account.habits).get()).single.title,
        'Guest habit',
      );
      expect(
        (await guest.select(guest.habits).get()).single.title,
        'Guest habit',
      );
      expect(await other.select(other.habits).get(), isEmpty);
      final before = (await guest.select(guest.journals).get()).single;
      final after = (await account.select(account.journals).get()).single;
      expect(after.content, isNot(before.content));
      expect((await a.watch().first).single.title, 'Guest secret');
      await expectLater(
        JournalCipher(guestKey).open(after.id, after.content),
        throwsA(anything),
      );
    },
  );

  test(
    'Start Fresh and nonempty account never overwrite existing account data',
    () async {
      final guest = _memory(guestWorkspaceKey);
      final account = _memory(accountWorkspaceKey('a'));
      addTearDown(guest.close);
      addTearDown(account.close);
      final key = await AesGcm.with256bits().newSecretKey();
      final store = HabitStore(seed: false);
      addTearDown(store.dispose);
      await _habit(guest, 'same', 'Guest');
      await _habit(account, 'same', 'Account');
      expect(await WorkspaceImport.hasData(account), isTrue);
      await WorkspaceImport.mark(account, WorkspaceImport.fresh);
      await expectLater(
        WorkspaceImport.copyGuest(
          guest: guest,
          target: account,
          guestJournal: CreativeRepository(guest, keyLoader: () async => key),
          accountJournal: CreativeRepository(
            account,
            keyLoader: () async => key,
          ),
          guestStore: store,
        ),
        throwsStateError,
      );
      expect(
        (await account.select(account.habits).get()).single.title,
        'Account',
      );
      expect((await guest.select(guest.habits).get()).single.title, 'Guest');
    },
  );

  test('HabitStore projection is independent in each workspace', () async {
    final first = _memory(accountWorkspaceKey('a'));
    final second = _memory(accountWorkspaceKey('b'));
    addTearDown(first.close);
    addTearDown(second.close);
    final a = HabitStore(seed: false);
    final b = HabitStore(seed: false);
    final pa = await HabitStorePersistence.attach(db: first, store: a);
    final pb = await HabitStorePersistence.attach(db: second, store: b);
    addTearDown(() async {
      await pa.shutdown();
      a.dispose();
    });
    addTearDown(() async {
      await pb.shutdown();
      b.dispose();
    });
    a.restorePersistenceSnapshot({
      'habitsByDate': {
        '2026-12-14': [
          {'id': 'a', 'title': 'Only A'},
        ],
      },
    });
    await pa.flush();
    expect(b.habitsByDate, isEmpty);
    expect(await second.select(second.habitStoreSnapshots).get(), isEmpty);
    expect(
      (await first.select(first.habitStoreSnapshots).get()).single.payloadJson,
      contains('Only A'),
    );
  });

  testWidgets('scoped repositories resolve to the selected database', (
    tester,
  ) async {
    final a = _memory(accountWorkspaceKey('a'));
    final b = _memory(accountWorkspaceKey('b'));
    addTearDown(a.close);
    addTearDown(b.close);
    Widget app(HdsDatabase db) => ProviderScope(
      child: ProviderScope(
        key: ValueKey(db.workspaceKey),
        overrides: [hdsDatabaseProvider.overrideWithValue(db)],
        child: Consumer(
          builder: (context, ref, child) {
            final repository = ref.watch(creativeRepositoryProvider);
            final accountability = ref.watch(accountabilityRepositoryProvider);
            // Force both provider dependencies to resolve in the child scope.
            return MaterialApp(
              home: Text(
                '${repository.db.workspaceKey}:${accountability.runtimeType}',
              ),
            );
          },
        ),
      ),
    );
    await tester.pumpWidget(app(a));
    await tester.pumpAndSettle();
    expect(find.textContaining(a.workspaceKey), findsOneWidget);
    await tester.pumpWidget(app(b));
    await tester.pumpAndSettle();
    expect(find.textContaining(a.workspaceKey), findsNothing);
    expect(find.textContaining(b.workspaceKey), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
