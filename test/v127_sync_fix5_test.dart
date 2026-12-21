import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/habit_mutation_staging.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/core/database/workspace_key.dart';
import 'package:hds/core/sync/habit_remote_apply.dart';
import 'package:hds/core/sync/habit_sync_delivery.dart';
import 'package:hds/core/sync/habit_sync_status.dart';
import 'package:hds/core/sync/habit_sync_transport.dart';
import 'package:hds/features/accountability/domain/accountability.dart';
import 'package:hds/features/accountability/presentation/viewmodels/accountability_viewmodel.dart';
import 'package:hds/features/auth/domain/server_identity.dart';
import 'package:hds/features/habits/data/habit_store.dart';

const _session = ServerSession(
  account: ServerAccount(
    id: 'a',
    email: 'a@example.test',
    displayName: 'A',
    bio: '',
  ),
  accessToken: 'test-access',
  refreshToken: 'test-refresh',
);

class _Feed implements HabitSyncTransport {
  final changes = <Map<String, dynamic>>[];
  final pulls = <int>[];
  int pushes = 0;
  @override
  Future<HabitSyncResponse> pull(String access, int cursor) async {
    pulls.add(cursor);
    final page = changes.skip(cursor).take(20).toList();
    return HabitSyncResponse(200, {
      'changes': page,
      'next_cursor': cursor + page.length,
      'has_more': cursor + page.length < changes.length,
    });
  }

  @override
  Future<HabitSyncResponse> push(String access, String requestJson) async {
    pushes++;
    throw StateError('Unexpected echo');
  }

  @override
  void close() {}
  Future<void> add(String id, int version, {bool high = false}) async {
    final cursor = changes.length + 1;
    changes.add({
      'cursor': cursor,
      'mutation_id': 'remote-$cursor',
      'entity_type': 'habit',
      'entity_id': await HabitSyncDelivery.entityId(
        jsonEncode(['habitsByDate', id]),
      ),
      'operation': 'upsert',
      'version': version,
      'payload': {
        'section': 'habitsByDate',
        'record_id': id,
        'record': {
          'date': '2026-12-19',
          'habit': {
            'id': id,
            'title': id,
            'duration': 3,
            'startHour': high ? 8 : 9,
            'startMinute': 15,
            'priority': high ? 'High' : 'Low',
            'completed': high,
            'focusScope': 'all',
            'focusEnabled': true,
          },
        },
      },
    });
  }
}

void main() {
  test('Revision 27 loads two habits without approving auto-start or echoing changes', () async {
    final db = HdsDatabase.forTesting(
      NativeDatabase.memory(),
      workspaceKey: accountWorkspaceKey('a'),
    );
    addTearDown(db.close);
    final feed = _Feed();
    for (var v = 1; v <= 26; v++) {
      await feed.add('testing', v, high: true);
    }
    await feed.add('tt', 1);
    final delivery = HabitSyncDelivery(db, feed);
    addTearDown(delivery.close);
    Future<String> sync() => delivery.run(_session, isCurrent: () => true);
    Future<int> inbox() async =>
        (await db.customSelect('SELECT * FROM hds_sync_inbox').get()).length;
    expect(await sync(), 'remote_apply_pending');
    expect(feed.pulls, [0, 20]);
    expect(
      await HabitRemoteApply.apply(db, isCurrent: () => true),
      'remote_review_required',
    );
    expect(await inbox(), 27);
    expect(
      await HabitRemoteApply.apply(
        db,
        isCurrent: () => true,
        webDataOnly: true,
      ),
      'applied_27',
    );
    expect(await inbox(), 0);
    expect(await HabitRemoteApply.pendingWebFocus(db), {'testing'});
    final row = await db.select(db.habitStoreSnapshots).getSingle();
    final store = HabitStore(seed: false);
    addTearDown(store.dispose);
    store.restorePersistenceSnapshot(
      jsonDecode(row.payloadJson) as Map<String, dynamic>,
    );
    final habits = store.habitsForDate(DateTime(2026, 12, 19));
    expect(habits.map((h) => h['title']), unorderedEquals(['testing', 'tt']));
    final done = habits.singleWhere((h) => h['id'] == 'testing');
    expect(
      statusFromMap(done, {'testing': AccountabilityStatus.missed}),
      AccountabilityStatus.completed,
    );
    expect(
      statusFromMap(done, {'testing': AccountabilityStatus.inProgress}),
      AccountabilityStatus.inProgress,
    );
    await db.transaction(() => HabitMutationStaging.stage(db, row.payloadJson));
    expect(await sync(), 'idle');
    expect(feed.pushes, 0);
    expect(
      await HabitRemoteApply.apply(
        db,
        isCurrent: () => true,
        webDataOnly: true,
        approvedWebIds: {'testing'},
      ),
      'idle',
    );
    expect(await HabitRemoteApply.pendingWebFocus(db), isEmpty);
    await feed.add('new', 1, high: true);
    await feed.add('tt', 3);
    expect(await sync(), 'remote_apply_pending');
    expect(
      await HabitRemoteApply.apply(
        db,
        isCurrent: () => true,
        webDataOnly: true,
      ),
      'version_conflict_pending',
    );
    expect(await inbox(), 2);
    expect(await HabitRemoteApply.pendingWebFocus(db), isEmpty);
    expect(
      (await db.select(db.habitStoreSnapshots).getSingle()).payloadJson,
      row.payloadJson,
    );
  });

  testWidgets(
    'Review has one clear action on a narrow screen and needs confirmation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 540));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      var approved = false;
      final state = ValueNotifier('remote_review_required');
      final counts = ValueNotifier<HabitSyncDetails?>(
        const HabitSyncDetails(
          account: 'abcd1234',
          revision: 27,
          outgoing: 0,
          incoming: 27,
          pulled: '10:51:27',
        ),
      );
      addTearDown(state.dispose);
      addTearDown(counts.dispose);
      final sync = HabitSyncStatus(
        state,
        () async {},
        () => fail('Must not apply without approval'),
        approveSharedExecution: () {
          approved = true;
        },
        syncDetails: counts,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showDialog<void>(
                  context: context,
                  builder: (_) => HabitSyncDialog(control: sync),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('27'), findsNWidgets(2));
      expect(find.text('Apply & reopen'), findsNothing);
      expect(find.text('Sync now'), findsNothing);
      await tester.ensureVisible(find.text('Review settings'));
      await tester.tap(find.text('Review settings'));
      await tester.pumpAndSettle();
      expect(approved, isFalse);
      await tester.ensureVisible(find.text('Approve & apply'));
      await tester.tap(find.text('Approve & apply'));
      await tester.pumpAndSettle();
      expect(approved, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
