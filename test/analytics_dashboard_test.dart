import 'dart:convert';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/core/database/hds_database.dart';
import 'package:hds/features/navigation/presentation/analytics_data.dart';
import 'package:hds/features/navigation/presentation/analytics_dashboard.dart';

HabitOccurrence sample(
  int age, {
  String cat = 'Work',
  String status = 'completed',
  int? minutes = 20,
}) {
  final now = DateTime.now();
  final date = DateTime(now.year, now.month, now.day - age);
  return HabitOccurrence(
    id: '$age-$cat',
    habitId: cat,
    occurrenceDate: date,
    status: status,
    snapshotJson: jsonEncode({
      'category': cat,
      'duration': 30,
      'actualDurationMinutes': minutes,
    }),
    createdAt: now,
    updatedAt: now,
  );
}

void main() {
  test('Streak counts unique calendar days, cools on a missed day, ignores future sessions', () {
    final now = DateTime.now();
    final past = [
      sample(1),
      sample(1, cat: 'Health'),
      sample(2),
      sample(-1),
      sample(4),
    ];
    expect(ActivityReport(past, now).current, 2);
    for (final status in ['missed', 'skipped', 'failed']) {
      final r = ActivityReport([
        ...past,
        sample(0, status: status, minutes: 0),
      ], now);
      expect(r.current, 0);
      expect(r.best, 2);
    }
    expect(ActivityReport([sample(0), ...past], now).current, 3);
    expect(ActivityReport([sample(2), sample(3)], now).current, 0);
  });
  test('Period edges, skipped time and untimed manual completions', () {
    final r = ActivityReport([
      sample(0, minutes: null),
      sample(6, cat: 'Health'),
      sample(7),
      sample(29),
      sample(30),
      sample(89),
      sample(90),
      sample(1, status: 'skipped', minutes: 0),
      sample(1, status: 'pending'),
    ], DateTime.now());
    expect(ActivityPeriod(r, 7, null).selected.count, 3);
    expect(ActivityPeriod(r, 30, null).selected.count, 5);
    expect(ActivityPeriod(r, 90, null).selected.count, 7);
    final p = ActivityPeriod(r, 7, 'Work');
    expect(p.selected.count, 2);
    expect(p.selected.unmeasured, 1);
    expect(p.selected.measurable, 30);
    expect(p.categories['Health']!.minutes, 20);
  });
  for (final width in [320, 390, 900, 1200]) {
    testWidgets('Touch chart, period, filter and category popup at $width', (
      t,
    ) async {
      await t.binding.setSurfaceSize(Size(width.toDouble(), 1180));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final rows = [sample(0), sample(2, cat: 'Health'), sample(9), sample(40)];
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AnalyticsDashboard(rows: rows)),
        ),
      );
      await t.pump();
      expect(find.byKey(const ValueKey('Current streak-on')), findsOneWidget);
      expect(find.text('Category Details'), findsNothing);
      await t.tap(find.text('7D'));
      await t.pump(const Duration(milliseconds: 250));
      await t.tap(find.text('Minutes'));
      await t.pump();
      expect(find.text('min recorded'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('trend-plot')));
      await t.pump();
      expect(find.textContaining('0/0 done'), findsOneWidget);
      final ring = find.byKey(const ValueKey('category-ring'));
      await t.ensureVisible(ring);
      await t.pump();
      await t.tapAt(t.getCenter(ring) + Offset(t.getSize(ring).width * .36, 0));
      await t.pump();
      expect(find.textContaining('20 min timed'), findsOneWidget);
      await t.tapAt(t.getCenter(ring));
      await t.pump();
      expect(find.textContaining('20 min timed'), findsNothing);
      final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(
        t.getCenter(ring) + Offset(-t.getSize(ring).width * .36, 0),
      );
      await t.pump();
      expect(find.textContaining('20 min timed'), findsOneWidget);
      await mouse.removePointer();
      await t.pump();
      t
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position
          .jumpTo(0);
      await t.pump();
      await t.tap(find.text('All Categories'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      await t.tap(find.text('Health').last);
      await t.pump();
      await t.pump(const Duration(milliseconds: 400));
      expect(find.text('min recorded'), findsOneWidget);
      expect(find.text('20'), findsWidgets);
      await t.drag(find.byType(ListView).first, const Offset(0, -1150));
      await t.pump();
      expect(find.text('Consistency heatmap'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('A missed day switches off live glow but retains the record', (
    t,
  ) async {
    Future<void> render(List<HabitOccurrence> rows) async {
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: AnalyticsDashboard(rows: rows)),
        ),
      );
      await t.pump(const Duration(milliseconds: 200));
    }

    await render([sample(1), sample(2)]);
    expect(find.byKey(const ValueKey('Current streak-on')), findsOneWidget);
    await render([
      sample(1),
      sample(2),
      sample(0, status: 'missed', minutes: 0),
    ]);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('Current streak-off')), findsOneWidget);
    expect(find.byKey(const ValueKey('Best streak-off')), findsOneWidget);
    expect(find.text('2 days'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('Empty days do not animate or show pretend data', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AnalyticsDashboard(rows: [])),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('Current streak-off')), findsOneWidget);
    expect(find.textContaining('No recorded outcomes'), findsWidgets);
    await t.pumpWidget(const SizedBox());
  });
}
