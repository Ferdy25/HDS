import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/habit_store_persistence.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/core/providers/database_providers.dart';
import 'package:hds/features/accountability/data/drift_accountability_repository.dart';
import 'package:hds/features/accountability/domain/accountability.dart';
import 'package:hds/features/accountability/presentation/viewmodels/accountability_viewmodel.dart';
import 'package:hds/features/focus/data/focus_lock_platform.dart';
import 'package:hds/features/focus/data/focus_session_providers.dart';
import 'package:hds/features/focus/presentation/focus_session_host.dart';
import 'package:hds/features/habits/data/habit_store.dart';
import 'package:hds/features/home/presentation/widgets/today_habit_section.dart';
import 'package:hds/features/home/presentation/widgets/habit_folder.dart';

// Real Drift writes, the production ViewModels and the production focus host.
// No fake status streams: showing a Play icon is not sufficient to pass.
void main() {
  for (final recovery in [false, true]) {
    testWidgets(
      'Home ${recovery ? "Recovery" : "Play"} opens the persisted Focus Session',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(390, 844);
        addTearDown(t.view.reset);
        final now = DateTime.now();
        // At the first two minutes of a day a same-day missed 1-min habit
        // cannot always be constructed. Use a pending habit instead then.
        final missed = recovery && now.hour * 60 + now.minute >= 2;
        final start = missed ? now.subtract(const Duration(minutes: 2)) : now;
        final habit = <String, dynamic>{
          'id': 'play-real',
          'title': 'Start real focus',
          'category': 'Work',
          'startHour': start.hour,
          'startMinute': start.minute,
          'duration': missed ? 1 : 30,
          'priority': 'Low',
          'completed': false,
          'focusEnabled': true,
          'appLockEnabled': false,
        };
        final other = <String, dynamic>{
          ...habit,
          'id': 'other-real',
          'title': 'Other focus',
          'startHour': now.hour,
          'startMinute': now.minute,
          'duration': 30,
        };
        final db = HdsDatabase.forTesting(NativeDatabase.memory());
        final store = HabitStore(seed: false);
        final adapter = (await t.runAsync(
          () => HabitStorePersistence.attach(db: db, store: store),
        ))!;
        try {
          store.habitsByDate[store.dateKey(now)] = [habit, other];
          final repository = DriftAccountabilityRepository(db);
          final target = AccountabilityTarget.fromHabit(habit, now);
          final otherTarget = AccountabilityTarget.fromHabit(other, now);
          if (missed) {
            expect(
              await t.runAsync(
                () => repository.transition(
                  target,
                  AccountabilityAction.markMissed,
                ),
              ),
              isTrue,
            );
          }
          await t.pumpWidget(
            ProviderScope(
              overrides: [
                hdsDatabaseProvider.overrideWithValue(db),
                habitStorePersistenceProvider.overrideWithValue(adapter),
                focusLockPlatformProvider.overrideWithValue(
                  const FocusLockPlatform(),
                ),
              ],
              child: MaterialApp(
                home: FocusSessionHost(
                  child: Scaffold(
                    body: SingleChildScrollView(
                      padding: const EdgeInsets.only(top: 100),
                      child: TodayHabitSection(selectedDate: now),
                    ),
                  ),
                ),
              ),
            ),
          );
          Future<void> waitFor(Finder finder) async {
            for (var i = 0; i < 60; i++) {
              await t.runAsync(
                () => Future<void>.delayed(const Duration(milliseconds: 25)),
              );
              await t.pump(const Duration(milliseconds: 60));
              if (finder.evaluate().isNotEmpty) {
                await t.pump(const Duration(milliseconds: 500));
                return;
              }
            }
            expect(finder, findsWidgets);
          }

          Finder rowTitle(String id, String title) => find.descendant(
            of: find.byKey(ValueKey('folder-$id')),
            matching: find.text(title),
          );
          final targetTitle = rowTitle('play-real', 'Start real focus');
          final otherTitle = rowTitle('other-real', 'Other focus');
          final dialog = find.byWidgetPredicate(
            (w) => w is HabitFolder && w.actions != null,
            description: 'habit detail dialog',
          );
          Finder dialogAction(String name) =>
              find.descendant(of: dialog, matching: find.byTooltip(name));
          final play = dialogAction('Play');
          final reopen = dialogAction('Return to Focus Session');

          await waitFor(targetTitle);
          expect(targetTitle, findsOneWidget);
          await t.ensureVisible(targetTitle);
          await t.tap(targetTitle);
          await waitFor(play);
          final hiddenSource = find.descendant(
            of: find.byKey(const ValueKey('folder-play-real')),
            matching: find.byWidgetPredicate((w) => w is Visibility && !w.visible),
          );
          expect(hiddenSource, findsOneWidget);
          expect(t.getCenter(dialog).dx, closeTo(195, 2));
          await t.ensureVisible(play);
          await t.tap(play);
          await waitFor(find.byTooltip('Minimize session'));
          expect(find.byTooltip('Close'), findsNothing);
          expect(
            await t.runAsync(() => repository.readStatus(target)),
            missed
                ? AccountabilityStatus.recovery
                : AccountabilityStatus.inProgress,
          );
          final running = await t.runAsync(
            () => FocusSessionRepository(db).watchActive().first,
          );
          expect(running?.id, target.occurrenceId);
          await t.tap(find.byTooltip('Minimize session'));
          await t.pump(const Duration(milliseconds: 500));
          await t.ensureVisible(otherTitle);
          await t.tap(otherTitle);
          await waitFor(play);
          await t.ensureVisible(play);
          await t.tap(play);
          await waitFor(
            find.textContaining('Another focus session is active:'),
          );
          expect(
            await t.runAsync(() => repository.readStatus(otherTarget)),
            AccountabilityStatus.scheduled,
          );
          await t.tap(dialogAction('Close'));
          // The lifted folder stays hidden through the reverse animation.
          // Wait for the actual source to become visible and tappable again.
          final returnedSource = find.descendant(
            of: find.byKey(const ValueKey('folder-play-real')),
            matching: find.byWidgetPredicate((w) => w is Visibility && w.visible),
          );
          await waitFor(returnedSource);
          expect(hiddenSource, findsNothing);
          expect(targetTitle.hitTestable(), findsOneWidget);
          await t.ensureVisible(targetTitle);
          await t.tap(targetTitle);
          await waitFor(reopen);
          expect(reopen, findsOneWidget);
          await t.ensureVisible(reopen);
          await t.tap(reopen);
          await waitFor(find.byTooltip('Minimize session'));
          final reopened = await t.runAsync(
            () => FocusSessionRepository(db).watchActive().first,
          );
          expect(reopened?.id, running?.id);
          expect(reopened?.startedAt, running?.startedAt);
          expect(reopened?.endsAt, running?.endsAt);
          expect(t.takeException(), isNull);
        } finally {
          // Dispose subscriptions in the widget test's fake-time zone, then
          // drain Drift's deferred stream cleanup before closing the DB.
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump(const Duration(milliseconds: 100));
          await t.runAsync(() async {
            await adapter.shutdown();
            store.dispose();
            await db.close();
          });
        }
      },
    );
  }
}
