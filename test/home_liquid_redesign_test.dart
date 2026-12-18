import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/focus/presentation/focus_session_host.dart';
import 'package:hds/features/home/presentation/widgets/liquid_fill_container.dart';
import 'package:hds/features/home/presentation/widgets/weekly_date_selector.dart';
import 'package:hds/features/home/presentation/widgets/recommendation_section.dart';

void main() {
  testWidgets('five date cells at 320 dp and selection updates', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var selected = DateTime(2026, 12, 17);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setLocal) => WeeklyDateSelector(
              selectedDate: selected,
              onDateSelected: (value) => setLocal(() => selected = value),
            ),
          ),
        ),
      ),
    );
    for (var day = 15; day <= 19; day++) {
      expect(find.text('$day'), findsOneWidget);
    }
    await tester.tap(find.text('18'));
    await tester.pumpAndSettle();
    expect(selected, DateTime(2026, 12, 18));
    expect(tester.takeException(), isNull);
  });

  testWidgets('weekly window responds to slow swipe in both directions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var selected = DateTime(2026, 12, 17);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setLocal) => WeeklyDateSelector(
              selectedDate: selected,
              onDateSelected: (value) => setLocal(() => selected = value),
            ),
          ),
        ),
      ),
    );
    final selector = find.byType(WeeklyDateSelector);
    await tester.timedDrag(
      selector,
      const Offset(-110, 0),
      const Duration(seconds: 2),
    );
    await tester.pumpAndSettle();
    expect(selected, DateTime(2026, 12, 22));
    expect(find.text('24'), findsOneWidget);
    await tester.timedDrag(
      selector,
      const Offset(110, 0),
      const Duration(seconds: 2),
    );
    await tester.pumpAndSettle();
    expect(selected, DateTime(2026, 12, 17));
    expect(find.text('15'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'floating focus island collapses, expands and preserves page geometry',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var opened = false;
      var time = '01:03:48';
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 568),
                textScaler: TextScaler.linear(1.5),
              ),
              child: StatefulBuilder(
                builder: (context, setLocal) {
                  update = setLocal;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      const SizedBox(key: ValueKey('underlying-page')),
                      Positioned(
                        top: 20,
                        left: 10,
                        right: 10,
                        child: FocusSessionIsland(
                          title:
                              'A long habit title that cannot fit on one line',
                          time: time,
                          onBreak: false,
                          onOpen: () => opened = true,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
      final page = find.byKey(const ValueKey('underlying-page'));
      final expanded = find.byKey(const ValueKey('focus-island-expanded'));
      final collapsed = find.byKey(const ValueKey('focus-island-collapsed'));
      final before = tester.getRect(page);
      expect(tester.getSize(expanded).width, lessThan(300));
      await tester.drag(find.text(time), const Offset(0, -52));
      await tester.pumpAndSettle();
      expect(collapsed, findsOneWidget);
      expect(tester.getSize(collapsed).width, lessThan(150));
      expect(tester.getRect(page), before);
      update(() => time = '01:03:47');
      await tester.pump();
      expect(find.text(time), findsOneWidget);
      expect(collapsed, findsOneWidget);
      await tester.drag(find.text(time), const Offset(0, 60));
      await tester.pumpAndSettle();
      expect(expanded, findsOneWidget);
      expect(tester.getRect(page), before);
      await tester.tap(find.byTooltip('Return to Focus Session'));
      expect(opened, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'liquid fill endpoints and intermediate frames keep foreground stable',
    (tester) async {
      var fraction = 0.0;
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, setLocal) {
                update = setLocal;
                return SizedBox(
                  width: 300,
                  child: LiquidFillContainer(
                    fraction: fraction,
                    fill: homeOrange,
                    track: homeGlass,
                    animateWave: false,
                    child: const SizedBox(
                      height: 80,
                      child: Center(child: Text('Daily Progress')),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      final before = tester.getRect(find.text('Daily Progress'));
      for (final value in [0.25, 0.5, 0.75, 1.0, 0.0]) {
        update(() => fraction = value);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 325));
        expect(tester.getRect(find.text('Daily Progress')), before);
        await tester.pumpAndSettle();
        expect(find.byType(LinearProgressIndicator), findsNothing);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'recommendation rotates after five seconds and has no play control',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: RecommendationSection())),
      );
      expect(find.text('Recommendation'), findsOneWidget);
      expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
      expect(find.byIcon(Icons.pause_rounded), findsNothing);
      final initial = tester
          .widgetList<Text>(find.byType(Text))
          .map((w) => w.data)
          .toList();
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 300));
      final next = tester
          .widgetList<Text>(find.byType(Text))
          .map((w) => w.data)
          .toList();
      expect(next, isNot(equals(initial)));
      await tester.pumpWidget(const SizedBox());
    },
  );
}
