import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/navigation/presentation/main_navigation_screen.dart';
import 'package:hds/features/home/presentation/widgets/recommendation_section.dart';

void main() {
  testWidgets('Ivory dock keeps all five navigation actions', (t) async {
    int selected = 0;
    int createCount = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: StatefulBuilder(
            builder: (_, update) => HomeDock(
              indexSelected: selected,
              onSelected: (value) => update(() => selected = value),
              onCreate: () => createCount++,
            ),
          ),
        ),
      ),
    );
    for (final (name, i) in [
      ('Analytics', 1),
      ('Library', 2),
      ('Profile', 3),
      ('Home', 0),
    ]) {
      await t.tap(find.text(name));
      await t.pumpAndSettle();
      expect(selected, i);
      expect(t.widget<Text>(find.text(name)).style?.color, Colors.white);
    }
    await t.tap(find.byIcon(Icons.add_rounded));
    expect(createCount, 1);
    expect(t.takeException(), isNull);
  });

  testWidgets('Wide recommendations are fixed width with local photo assets', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1200, 800);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      const MaterialApp(home: Scaffold(body: RecommendationSection())),
    );
    final assets = await t.runAsync(() async {
      for (int i = 0; i < 12; i++) {
        final bytes = await rootBundle.load('assets/recommendations/$i.jpg');
        expect(bytes.lengthInBytes, lessThan(40000));
      }
      return true;
    });
    expect(assets, isTrue);
    for (int i = 0; i < 3; i++) {
      final card = find.byKey(ValueKey('recommendation-card-$i'));
      expect(t.getSize(card).width, 290);
      expect(
        find.descendant(of: card, matching: find.byType(Image)),
        findsOneWidget,
      );
    }
    expect(find.byKey(const ValueKey('recommendation-card-3')), findsNothing);
    await t.pumpWidget(const SizedBox());
    expect(t.takeException(), isNull);
  });
}
