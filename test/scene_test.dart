import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/focus/presentation/focus_garden.dart';
import 'package:hds/features/focus/data/standalone_session_repository.dart';
import 'package:hds/features/focus/domain/standalone_session.dart';
import 'package:hds/features/focus/presentation/standalone_tool_screen.dart';
import 'package:hds/features/home/presentation/widgets/hds_dark_theme.dart';

void main() {
  for (final size in [
    const Size(320, 568),
    const Size(880, 390),
    const Size(744, 1024),
  ]) {
    testWidgets(
      'Scheduled timer shares dial, full-screen art and controls at $size',
      (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final now = DateTime.now();
        final session = StandaloneSession(
          now.subtract(const Duration(minutes: 7)),
          now.add(const Duration(minutes: 3)),
        );
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              standaloneFocusProvider.overrideWith(
                (ref) => Stream.value(session),
              ),
            ],
            child: MaterialApp(
              home: Builder(
                builder: (c) => Theme(
                  data: hdsDarkTheme(c),
                  child: const StandaloneToolScreen(appLock: false),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(find.byType(FocusDial), findsOneWidget);
        for (final name in ['Ship', 'Flowers']) {
          await t.ensureVisible(find.text(name));
          await t.pump();
          await t.tap(find.text(name));
          await t.pump();
          await t.pump(const Duration(milliseconds: 301));
          expect(t.getSize(find.byType(FocusGarden)), size);
          expect(
            t.widget<FocusGarden>(find.byType(FocusGarden)).ship,
            name == 'Ship',
          );
          expect(find.text('Stop session').hitTestable(), findsOneWidget);
          expect(t.takeException(), isNull);
        }
        expect(find.text('Timer').hitTestable(), findsOneWidget);
        await t.tap(find.text('Timer'));
        await t.pumpAndSettle();
        expect(find.byType(FocusDial), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  for (final mode in [FocusLook.ship, FocusLook.flowers]) {
    testWidgets('Completion animation fires once in $mode', (t) async {
      int finished = 0;
      await t.pumpWidget(
        MaterialApp(
          home: FocusFinale(look: mode, onDone: () => finished++),
        ),
      );
      await t.pump(const Duration(seconds: 2));
      expect(finished, 0);
      expect(find.text('Session complete'), findsOneWidget);
      await t.pump(const Duration(seconds: 3));
      expect(finished, 1);
      await t.pumpWidget(const SizedBox());
    });
  }
}
