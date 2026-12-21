import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/core/sync/habit_sync_transport.dart';
import 'package:hds/core/sync/habit_live.dart';
import 'package:hds/features/accountability/data/drift_accountability_repository.dart';
import 'package:hds/features/accountability/domain/accountability.dart';
import 'package:hds/features/focus/data/focus_session_providers.dart';

class _LiveFake extends HttpHabitSyncTransport {
  LiveData? head;
  int version = 0;
  @override
  Future<HabitSyncResponse> live(String access, LiveData payload) async {
    final changes = payload['changes'] as List;
    if (changes.isNotEmpty) {
      head = changes.first;
      version++;
    }
    return HabitSyncResponse(200, {
      'after': version,
      'ack': changes,
      'updates': [if (version > payload['after']) head],
    });
  }
}

void main() {
  test('Play is visible without launching a second native timer. Done updates both databases.', () async {
    const real = bool.fromEnvironment('HDS_JOURNAL_LOCAL_INTEGRATION');
    final fake = _LiveFake();
    final a = HdsDatabase.forTesting(NativeDatabase.memory()),
        b = HdsDatabase.forTesting(NativeDatabase.memory());
    addTearDown(a.close);
    addTearDown(b.close);
    HabitLive service(HdsDatabase db) => HabitLive(
      db,
      () async => '1',
      client: real
          ? HttpHabitSyncTransport(baseUrl: 'http://127.0.0.1:8080')
          : fake,
    );
    final sa = service(a), sb = service(b);
    addTearDown(sa.close);
    addTearDown(sb.close);
    final now = DateTime.now().subtract(const Duration(minutes: 2));
    final date = DateTime(now.year, now.month, now.day);
    final target = AccountabilityTarget(
      occurrenceId: 'habit-live-1',
      habitId: 'habit-live-1',
      date: date,
      snapshot: {
        'title': 'Run',
        'category': 'Health',
        'duration': 1,
        'priority': 'Low',
        'focusEnabled': true,
        'startHour': now.hour,
        'startMinute': now.minute,
      },
    );
    var clock = now;
    final source = DriftAccountabilityRepository(a, clock: () => clock);
    final dest = DriftAccountabilityRepository(b);
    Future<void> exchange() async {
      await sa.sync();
      expect(sa.lastError, isNull);
      await sb.sync();
      expect(sb.lastError, isNull);
    }

    expect(await source.transition(target, AccountabilityAction.start), isTrue);
    await exchange();
    expect(await dest.readStatus(target), AccountabilityStatus.inProgress);
    expect(await FocusSessionRepository(b).watchActive().first, isNull);
    expect(await FocusSessionRepository(a).watchActive().first, isNotNull);
    clock = clock.add(const Duration(minutes: 1, seconds: 1));
    expect(
      await source.transition(target, AccountabilityAction.complete),
      isTrue,
    );
    await exchange();
    expect(await dest.readStatus(target), AccountabilityStatus.completed);
    expect(await b.select(b.habitCompletions).get(), hasLength(1));
  });
}
