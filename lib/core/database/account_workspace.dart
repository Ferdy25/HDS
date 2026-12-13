import '../../features/date_context/data/date_context_store.dart';
import '../../features/accountability/data/drift_accountability_repository.dart';
import '../../features/focus/data/focus_lock_platform.dart';
import '../../features/habits/data/habit_store.dart';
import '../../features/journal/data/creative_repository.dart';
import '../../features/reminder/data/habit_reminder_service.dart';
import 'habit_store_persistence.dart';
import 'hds_database.dart';
import 'workspace_key.dart';

class AccountWorkspace {
  AccountWorkspace._(this.db, this.store, this.persistence, this.platform)
    : journal = CreativeRepository(db),
      reminders = HabitReminderService(
        persistence: persistence,
        repository: DriftAccountabilityRepository(db),
      );

  final HdsDatabase db;
  final HabitStore store;
  final dateContext = DateContextStore();
  final HabitStorePersistence persistence;
  final FocusLockPlatform platform;
  final CreativeRepository journal;
  final HabitReminderService reminders;
  String get key => db.workspaceKey;

  static Future<AccountWorkspace> open(String key, String lease) async {
    final db = HdsDatabase(workspaceKey: key);
    final store = HabitStore(seed: key == guestWorkspaceKey);
    try {
      final persistence = await HabitStorePersistence.attach(
        db: db,
        store: store,
      );
      return AccountWorkspace._(
        db,
        store,
        persistence,
        FocusLockPlatform(lease: lease),
      );
    } catch (_) {
      await db.close();
      store.dispose();
      rethrow;
    }
  }

  Future<void> close({bool wasActive = false}) async {
    // Only active workspace owns device notifications.
    try {
      if (wasActive) await reminders.shutdown();
    } finally {
      try {
        await journal.flush();
        await persistence.shutdown();
      } finally {
        await db.close();
        dateContext.dispose();
        // Old asynchronous work retains this old store, never the new one.
        // Do not dispose the ChangeNotifier while a queued action can finish.
      }
    }
  }
}
