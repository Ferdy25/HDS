import 'package:hds/features/focus/data/focus_lock_platform.dart';

import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/habit_store_persistence.dart';
import 'package:hds/core/providers/database_providers.dart';
import 'package:hds/features/accountability/domain/accountability.dart';
import 'package:hds/features/accountability/presentation/viewmodels/accountability_viewmodel.dart';
import 'package:hds/features/auth/presentation/active_workspace_identity.dart';
import 'package:hds/features/date_context/data/date_context_store.dart';
import 'package:hds/features/focus/data/focus_session_providers.dart';
import 'package:hds/features/focus/domain/focus_session.dart';
import 'package:hds/features/habits/data/habit_store.dart';
import 'package:hds/features/home/presentation/home_screen.dart';
import 'package:hds/features/home/presentation/widgets/recommendation_section.dart';
import 'package:hds/features/home/presentation/widgets/habit_folder.dart';
import 'package:hds/features/home/presentation/widgets/liquid_fill_container.dart';
import 'package:hds/features/home/presentation/widgets/weekly_date_selector.dart';
import 'package:hds/features/journal/data/creative_repository.dart';
import 'package:hds/features/journal/domain/creative_document.dart';
import 'package:hds/features/navigation/presentation/main_navigation_screen.dart';

import 'journal_studio_test.dart' show isolated;

final tasks = <FolderHabit>[
  for (final (i, title, category, hour) in [
    (0, 'Deep work', 'Work', 15),
    (1, 'Study Japanese', 'Learning', 17),
    (2, 'Evening walk', 'Health', 18),
    (3, 'Read 10 pages', 'Personal Growth', 23),
  ])
    {
      'id': 'h$i',
      'title': title,
      'category': category,
      'startHour': hour,
      'startMinute': 0,
      'duration': i == 0 || i == 3 ? 60 : 30,
      'priority': 'Low',
      'completed': false,
    },
];

void main() {
  test('front is active or nearest, completed behind, no mutations', () {
    final day = DateTime(2026, 12, 31, 16, 30);
    final states = {
      'h2': AccountabilityStatus.inProgress,
      'h3': AccountabilityStatus.completed,
    };
    expect(orderFolders(tasks, states, day, day).map((h) => h['id']), [
      'h3',
      'h0',
      'h1',
      'h2',
    ]);
    expect(orderFolders(tasks, {}, day, day).last['id'], 'h1');
    expect(tasks.first['id'], 'h0');
    for (final status in [
      AccountabilityStatus.failed,
      AccountabilityStatus.missed,
    ]) {
      expect(folderColor(tasks.first, status), Colors.white);
    }
    expect(
      folderColor(tasks.first, AccountabilityStatus.completed),
      folderDone,
    );
  });
  testWidgets(
    'adaptive stack and shared live timer survive resizing and resume',
    (t) async {
      final shots = Platform.environment['HDS_HOME_SHOTS'];
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      {
        await t.runAsync(() async {
          final loader = FontLoader('Poppins');
          for (final face in [
            'Regular',
            'Medium',
            'SemiBold',
            'Bold',
            'ExtraBold',
          ]) {
            loader.addFont(rootBundle.load('assets/poppins/Poppins-$face.ttf'));
          }
          await loader.load();
          await (FontLoader('HdsSans')
                ..addFont(
                  rootBundle.load(
                    'assets/journal_fonts/LiberationSans-Regular.ttf',
                  ),
                )
                ..addFont(
                  rootBundle.load(
                    'assets/journal_fonts/LiberationSans-Bold.ttf',
                  ),
                ))
              .load();
          await (FontLoader('MaterialIcons')
                ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
              .load();
        });
      }
      final repo = isolated();
      final store = HabitStore(seed: false);
      final dates = DateContextStore();
      addTearDown(store.dispose);
      addTearDown(dates.dispose);
      final adapter = (await t.runAsync(
        () => HabitStorePersistence.attach(db: repo.db, store: store),
      ))!;
      addTearDown(adapter.shutdown);
      final now = DateTime.now();
      store.habitsByDate[store.dateKey(now)] = tasks
          .map((e) => Map<String, dynamic>.of(e))
          .toList();
      final sessions = FocusSession(
        target: AccountabilityTarget.fromHabit(tasks.first, now),
        startedAt: now.subtract(const Duration(minutes: 18)),
      );
      final states = StreamController<Map<String, AccountabilityStatus>>();
      final clock = StreamController<DateTime>();
      final capture = GlobalKey();
      final notes = [
        for (final (i, name, body, color) in [
          (0, 'Project ideas', 'Habit folders · Sketch the flow', 0xfff6be9c),
          (1, 'To read', 'Atomic Habits · Chapter 4', 0xffffdb69),
          (2, 'Japanese', 'Practice N5 · 10 new words', 0xffffdf79),
        ])
          CreativeDocument.create(
            note: true,
            title: name,
            color: color,
          ).withData({
            'title': name,
            'body': body,
            'color': color,
            'pinned': i == 0,
            'pages': [],
          }),
      ];
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            focusLockPlatformProvider.overrideWithValue(
              const FocusLockPlatform(),
            ),
            hdsDatabaseProvider.overrideWithValue(repo.db),
            workspaceDateProvider.overrideWithValue(dates),
            creativeRepositoryProvider.overrideWithValue(repo),
            creativeLibraryProvider.overrideWith((ref) => Stream.value(notes)),
            activeWorkspaceIdentityProvider.overrideWithValue(
              const WorkspaceIdentity.account(
                id: 'sample',
                displayName: 'Argus',
              ),
            ),
            habitStorePersistenceProvider.overrideWithValue(adapter),
            accountabilityStatusesProvider.overrideWith((ref) => states.stream),
            activeFocusSessionProvider.overrideWith(
              (ref) => Stream.value(sessions),
            ),
            habitFocusProgressProvider.overrideWith((ref) => Stream.value({})),
            focusProgressClockProvider.overrideWith((ref) => clock.stream),
          ],
          child: RepaintBoundary(
            key: capture,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              home: Scaffold(
                extendBody: true,
                body: const HomeScreen(),
                bottomNavigationBar: HomeDock(
                  indexSelected: 0,
                  onSelected: (_) {},
                  onCreate: () {},
                ),
              ),
            ),
          ),
        ),
      );
      states.add({'h0': AccountabilityStatus.inProgress});
      await t.pump();
      clock.add(now);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      Future<void> shot(String name) async {
        if (shots == null) return;
        final boundary =
            capture.currentContext!.findRenderObject() as RenderRepaintBoundary;
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          File('$shots/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      for (final size in const [
        Size(390, 844),
        Size(360, 800),
        Size(600, 960),
        Size(768, 1024),
        Size(820, 1180),
        Size(1024, 768),
        Size(1180, 820),
        Size(390, 844),
      ]) {
        t.view.physicalSize = size;
        await t.pump();
        await t.pump(const Duration(milliseconds: 800));
        await t.pump();
        expect(t.takeException(), isNull);
        expect(find.byType(WeeklyDateSelector), findsOneWidget);
        expect(
          find.byKey(const ValueKey('home-columns')),
          size.width >= 760 ? findsOneWidget : findsNothing,
        );
        expect(find.byType(HabitFolder), findsNWidgets(4));
        expect(find.text('Schedule'), findsOneWidget);
        expect(find.text('70%'), findsOneWidget);
        final ring = find.descendant(
          of: find.byKey(const ValueKey('daily-progress-ring')),
          matching: find.byType(CircularProgressIndicator),
        );
        expect(t.widget<CircularProgressIndicator>(ring).value, 0);
        final expanded = find.ancestor(
          of: find.text('App Lock'),
          matching: find.byType(HabitFolder),
        );
        expect(expanded, findsOneWidget);
        expect(
          t.getBottomLeft(expanded).dy -
              t.getBottomLeft(find.text('App Lock')).dy,
          lessThan(32),
        );
        final recommendation = find.byType(RecommendationSection);
        final firstCard = find.descendant(
          of: recommendation,
          matching: find.byKey(const ValueKey('recommendation-card-0')),
        );
        expect(firstCard, findsOneWidget);
        expect(t.getSize(firstCard).width, lessThanOrEqualTo(290));
        if (size.width >= 760) {
          final secondCard = find.byKey(
            const ValueKey('recommendation-card-1'),
          );
          expect(secondCard, findsOneWidget);
          expect(t.getTopRight(secondCard).dx, lessThanOrEqualTo(size.width));
        }
        if (size.width >= 960) {
          final thirdCard = find.byKey(const ValueKey('recommendation-card-2'));
          expect(thirdCard, findsOneWidget);
          expect(t.getTopRight(thirdCard).dx, lessThanOrEqualTo(size.width));
        }

        if (size.width == 390 || size.width == 820) {
          await shot('HDS_${size.width.toInt()}');
        }
      }
      final live = find.byWidgetPredicate(
        (w) => w is LiquidFillContainer && w.vertical && w.fraction < 1,
      );
      expect(t.widget<LiquidFillContainer>(live).track, Colors.transparent);
      await t.ensureVisible(find.text('Deep work'));
      await t.pump(const Duration(milliseconds: 600));
      await t.pump();
      await shot('HDS_stack');
      final focus = find.text('Deep work');
      await t.tap(focus);
      for (
        var i = 0;
        i < 10 && find.byTooltip('Close').evaluate().isEmpty;
        i++
      ) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await t.pump();
      }
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      expect(find.text('70%'), findsNWidgets(2));
      await shot('HDS_detail');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      clock.add(now.add(const Duration(minutes: 6)));
      await t.pump();
      await t.pump();
      expect(find.text('60%'), findsNWidgets(2));
      await t.tap(find.byTooltip('Close'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      states.add({'h0': AccountabilityStatus.completed});
      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      await t.pump();
      expect(find.byIcon(Icons.check_circle), findsWidgets);
      await t.pump(const Duration(milliseconds: 800));
      final progressRing = find.descendant(
        of: find.byKey(const ValueKey('daily-progress-ring')),
        matching: find.byType(CircularProgressIndicator),
      );
      expect(t.widget<CircularProgressIndicator>(progressRing).value, .25);

      expect(
        t.getTopLeft(find.text('Deep work')).dy,
        lessThan(t.getTopLeft(find.text('Study Japanese')).dy),
      );
      await t.ensureVisible(find.text('Read 10 pages'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 900));
      await t.pump();
      for (final (distance, action) in [
        (190.0, 'Edit'),
        (-225.0, 'Archive'),
        (-225.0, 'Delete'),
      ]) {
        await t.drag(find.text('Read 10 pages'), Offset(distance, 0));
        await t.pump();
        await t.pump(const Duration(milliseconds: 900));
        await t.pump();
        if (distance < 0) {
          expect(find.text('Archive'), findsOneWidget);
        }
        expect(find.text(action), findsOneWidget);
        for (final label in distance < 0 ? ['Archive', 'Delete'] : ['Edit']) {
          final button = find.byKey(ValueKey('home-swipe-$label'));
          expect(button, findsOneWidget);
          final size = t.getSize(button);
          expect(size.height, lessThanOrEqualTo(66));
          expect(size.width, lessThanOrEqualTo(66));
        }
        await t.tap(find.text(action));
        await t.pump();
        await t.pump(const Duration(milliseconds: 900));
        await t.pump();
        expect(find.text('Cancel'), findsOneWidget);
        await t.tap(find.text('Cancel'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 900));
        await t.pump();
        expect(store.habitsForDate(now), hasLength(4));
      }
      await t.tap(find.text('Read 10 pages'));
      for (
        var i = 0;
        i < 16 && find.byTooltip('Close').evaluate().isEmpty;
        i++
      ) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await t.pump();
      }
      await t.pump();
      await t.pump(const Duration(milliseconds: 900));
      await t.pump();
      for (final action in ['Skip', 'Play', 'Reschedule']) {
        expect(find.byTooltip(action), findsOneWidget);
      }
      await shot('HDS_actions');
      await t.tap(find.byTooltip('Skip'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 900));
      await t.pump();
      expect(find.text('Skip habit?'), findsOneWidget);
      await t.tap(find.text('Cancel'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 900));
      await t.pump();
      await t.tap(find.byTooltip('Reschedule'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 900));
      await t.pump();
      expect(find.byType(TimePickerDialog), findsOneWidget);
      await t.binding.handlePopRoute();
      await t.pump();
      await t.pump(const Duration(milliseconds: 900));
      await t.pump();
      t.view.physicalSize = const Size(1024, 768);
      await t.pump();
      await t.pump(const Duration(milliseconds: 900));
      await t.pump();
      expect(
        t.getSize(find.byType(HabitFolder).last).width,
        lessThanOrEqualTo(536),
      );
      expect(find.byTooltip('Play'), findsOneWidget);
      t.view.physicalSize = const Size(390, 844);
      await t.pump();
      await t.pump(const Duration(milliseconds: 900));
      await t.pump();
      await t.tap(find.byTooltip('Close'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 900));
      await t.pump();
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      t.view.padding = const FakeViewPadding(bottom: 28);
      await t.pump();
      await t.pump(const Duration(milliseconds: 900));
      await t.pump();
      expect(
        t.getBottomLeft(find.byIcon(Icons.add_rounded).last).dy,
        lessThan(844 - 28),
      );
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump();
      unawaited(states.close());
      unawaited(clock.close());
    },
  );
}
