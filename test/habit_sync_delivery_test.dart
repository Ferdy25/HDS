import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/habit_mutation_staging.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/core/database/workspace_key.dart';
import 'package:hds/core/sync/habit_sync_delivery.dart';
import 'package:hds/core/sync/habit_sync_transport.dart';
import 'package:hds/features/auth/domain/server_identity.dart';

const session = ServerSession(
  account: ServerAccount(
    id: 'a',
    email: 'a@example.test',
    displayName: 'A',
    bio: '',
  ),
  accessToken: 'fake-access',
  refreshToken: 'fake-refresh',
);

class FakeTransport implements HabitSyncTransport {
  final requests = <String>[];
  final changes = <Map<String, dynamic>>[];
  bool loseAck = false;
  bool offline = false;
  bool conflict = false;
  bool invalidAck = false;
  bool failBeforeCommit = false;

  @override
  Future<HabitSyncResponse> pull(String access, int cursor) async {
    if (offline) {
      throw StateError('offline');
    }
    final page = changes.where((c) => (c['cursor'] as int) > cursor).toList();
    return HabitSyncResponse(200, {
      'changes': page,
      'next_cursor': page.isEmpty ? cursor : page.last['cursor'],
      'has_more': false,
    });
  }

  @override
  Future<HabitSyncResponse> push(String access, String requestJson) async {
    requests.add(requestJson);
    final m = jsonDecode(requestJson) as Map<String, dynamic>;
    if (conflict) {
      return const HabitSyncResponse(409, {
        'error': 'version_conflict',
        'server_version': 5,
      });
    }
    if (offline || failBeforeCommit) {
      throw StateError('offline');
    }
    final change = <String, dynamic>{
      'mutation_id': m['mutation_id'],
      'entity_type': m['entity_type'],
      'entity_id': m['entity_id'],
      'operation': m['operation'],
      'payload': m['payload'],
      'version': (m['base_version'] as int) + 1,
      'cursor': changes.length + 1,
    };
    changes.add(change);
    if (loseAck) {
      loseAck = false;
      throw StateError('lost response');
    }
    return HabitSyncResponse(200, {
      'mutation_id': invalidAck ? 'wrong' : change['mutation_id'],
      'version': change['version'],
      'cursor': change['cursor'],
    });
  }

  @override
  void close() {}
}

Future<void> stage(HdsDatabase db, String title) async {
  await db.transaction(
    () => HabitMutationStaging.stage(
      db,
      jsonEncode({
        'habitsByDate': {
          '2026-12-16': [
            {
              'id': 'a',
              'title': title,
              'reminderEnabled': true,
              'reminderScope': 'device',
            },
          ],
        },
      }),
    ),
  );
}

Future<int> count(HdsDatabase db, String table) async =>
    (await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle())
        .read<int>('n');

void main() {
  late HdsDatabase db;
  late FakeTransport api;
  late HabitSyncDelivery sync;
  setUp(() {
    db = HdsDatabase.forTesting(
      NativeDatabase.memory(),
      workspaceKey: accountWorkspaceKey('a'),
    );
    api = FakeTransport();
    sync = HabitSyncDelivery(db, api);
  });
  tearDown(() async {
    await sync.close();
    await db.close();
  });

  test(
    'durable ACK advances version and removes exactly one pending mutation',
    () async {
      await stage(db, 'A');
      expect(await sync.run(session, isCurrent: () => true), 'acknowledged_1');
      expect(await count(db, 'hds_habit_mutation_staging'), 0);
      expect(await count(db, 'hds_sync_receipts'), 1);
      await stage(db, 'B');
      expect(await sync.run(session, isCurrent: () => true), 'acknowledged_1');
      final request = jsonDecode(api.requests.last) as Map;
      expect(request['base_version'], 1);
      expect(
        request['payload']['record']['habit'].containsKey('reminderEnabled'),
        false,
      );
      expect(await count(db, 'hds_sync_receipts'), 2);
    },
  );

  test('lost ACK is recovered from exact durable pull echo', () async {
    await stage(db, 'A');
    api.loseAck = true;
    expect(await sync.run(session, isCurrent: () => true), 'retry_scheduled');
    expect(await count(db, 'hds_habit_mutation_staging'), 1);
    expect(await sync.run(session, isCurrent: () => true), 'idle');
    expect(api.requests, hasLength(1));
    expect(await count(db, 'hds_habit_mutation_staging'), 0);
    expect(await count(db, 'hds_sync_receipts'), 1);
  });

  test(
    'retry after restart reuses the original request and mutation ID',
    () async {
      var now = DateTime.utc(2026, 12, 16);
      await sync.close();
      sync = HabitSyncDelivery(db, api, clock: () => now);
      await stage(db, 'A');
      api.failBeforeCommit = true;
      expect(await sync.run(session, isCurrent: () => true), 'retry_scheduled');
      final original = api.requests.single;
      await sync.close();
      sync = HabitSyncDelivery(db, api, clock: () => now);
      api.failBeforeCommit = false;
      expect(await sync.run(session, isCurrent: () => true), 'retry_scheduled');
      expect(api.requests, hasLength(1));
      now = now.add(const Duration(minutes: 10));
      expect(await sync.run(session, isCurrent: () => true), 'acknowledged_1');
      expect(api.requests.last, original);
      expect(await count(db, 'hds_habit_mutation_staging'), 0);
    },
  );

  test(
    'version conflict freezes pending mutation without rebasing or overwriting',
    () async {
      await stage(db, 'A');
      api.conflict = true;
      expect(
        await sync.run(session, isCurrent: () => true),
        'mutation_blocked',
      );
      expect(
        await sync.run(session, isCurrent: () => true),
        'mutation_blocked',
      );
      expect(api.requests, hasLength(1));
      expect(await count(db, 'hds_habit_mutation_staging'), 1);
      expect(await count(db, 'hds_sync_receipts'), 0);
    },
  );

  test(
    'remote change enters durable inbox and prevents local overwrite',
    () async {
      await stage(db, 'A');
      api.changes.add({
        'mutation_id': 'other-device',
        'cursor': 1,
        'entity_id': 'other',
        'entity_type': 'habit',
        'version': 1,
        'operation': 'upsert',
        'payload': <String, dynamic>{},
      });
      expect(
        await sync.run(session, isCurrent: () => true),
        'remote_apply_pending',
      );
      expect(
        await sync.run(session, isCurrent: () => true),
        'remote_apply_pending',
      );
      expect(await count(db, 'hds_sync_inbox'), 1);
      expect(api.requests, isEmpty);
      expect(await count(db, 'hds_habit_mutation_staging'), 1);
    },
  );

  test(
    'offline and mismatched workspace cannot remove local mutations',
    () async {
      await stage(db, 'A');
      api.offline = true;
      expect(
        await sync.run(session, isCurrent: () => true),
        'transport_unavailable',
      );
      const wrong = ServerSession(
        account: ServerAccount(
          id: 'b',
          email: 'b@example.test',
          displayName: 'B',
          bio: '',
        ),
        accessToken: 'wrong',
        refreshToken: 'wrong',
      );
      expect(await sync.run(wrong, isCurrent: () => true), 'inactive');
      expect(await count(db, 'hds_habit_mutation_staging'), 1);
      expect(api.requests, isEmpty);
    },
  );

  test(
    'invalid ACK is not accepted and committed echo can recover it',
    () async {
      await stage(db, 'A');
      api.invalidAck = true;
      expect(await sync.run(session, isCurrent: () => true), 'ack_retry');
      expect(await count(db, 'hds_sync_receipts'), 0);
      expect(await count(db, 'hds_habit_mutation_staging'), 1);
      expect(await sync.run(session, isCurrent: () => true), 'idle');
      expect(await count(db, 'hds_sync_receipts'), 1);
      expect(await count(db, 'hds_habit_mutation_staging'), 0);
    },
  );
}
