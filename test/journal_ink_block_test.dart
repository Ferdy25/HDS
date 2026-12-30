import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'journal_garden_test.dart' show openDevice;
import 'journal_ink_test.dart' show closeJournal, ink, openJournal, press;

void main() {
  testWidgets('A failed model download keeps handwriting through Retry model', (t) async {
    const channel = MethodChannel('hds/journal/ink');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var preparations = 0;
    var reads = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.arguments['language'], 'id');
      if (call.method == 'prepare') {
        preparations++;
        if (preparations == 1) throw PlatformException(code: 'download', details: 13);
        return true;
      }
      expect(call.method, 'read');
      expect(call.arguments['lines'], hasLength(1));
      reads++;
      return ['belajar'];
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final get = await openDevice(t);
    await press(t, 'Handwriting');
    await press(t, 'Autocorrect');
    expect(find.textContaining('Model download failed (13)'), findsOneWidget);
    await t.dragFrom(const Offset(80, 380), const Offset(80, 20));
    await t.pump(const Duration(seconds: 1));
    expect(ink(get), hasLength(1));
    expect(reads, 0);
    await press(t, 'Retry model');
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(preparations, 2);
    expect(reads, 1);
    expect(ink(get), isEmpty);
    expect(get().pages.last['elements'].single['text'], 'belajar');
    await press(t, 'Undo');
    expect(ink(get), isEmpty);
    expect(get().pages.last['elements'], isEmpty);
    await press(t, 'Redo');
    expect(ink(get), isEmpty);
    expect(get().pages.last['elements'].single['text'], 'belajar');
    await closeJournal(t);
  });

  for (final cached in [true, false]) {
    testWidgets('Manager error with cached model = $cached', (t) async {
      const channel = MethodChannel('hds/journal/ink');
      final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var setup = 0;
      var reads = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.arguments['language'], 'id');
        if (call.method == 'prepare') {
          if (++setup == 1) {
            throw PlatformException(code: 'manager', message: 'IllegalStateException');
          }
          return true;
        }
        expect(call.method, 'read');
        expect(call.arguments['lines'], hasLength(1));
        reads++;
        if (!cached && setup == 1) throw PlatformException(code: 'read');
        return ['aku'];
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final get = await openDevice(t);
      await press(t, 'Handwriting');
      await press(t, 'Autocorrect');
      await t.dragFrom(const Offset(80, 380), const Offset(80, 20));
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(reads, 1);
      if (!cached) {
        expect(ink(get), hasLength(1));
        expect(find.textContaining('IllegalStateException'), findsOneWidget);
        await press(t, 'Retry model');
        await t.pumpAndSettle();
        await t.pump(const Duration(seconds: 1));
        await t.pumpAndSettle();
        expect(reads, 2);
      }
      expect(ink(get), isEmpty);
      expect(get().pages.last['elements'].single['text'], 'aku');
      await press(t, 'Undo');
      expect(ink(get), isEmpty);
      expect(get().pages.last['elements'], isEmpty);
      await press(t, 'Redo');
      expect(ink(get), isEmpty);
      expect(get().pages.last['elements'].single['text'], 'aku');
      await closeJournal(t);
    });
  }

  for (final layout in ['Book', 'Infinite']) {
    testWidgets('Move and layer an ink block in $layout without editing its samples', (t) async {
      final get = await openJournal(t, layout: layout);
      await press(t, 'Draw');
      final middle = t.getCenter(find.byType(PageView));
      for (final y in [-20.0, 20.0, 115.0]) {
        await t.dragFrom(middle + Offset(-40, y), const Offset(80, 0));
        await t.pump();
      }
      await t.pumpAndSettle();
      expect(ink(get), hasLength(3));
      final raw = ink(get).first['points'];
      expect(find.byTooltip('Select ink'), findsNothing);
      await t.tapAt(middle - const Offset(0, 20));
      await t.pumpAndSettle();
      expect(ink(get), hasLength(3));
      expect(find.byTooltip('Front'), findsOneWidget);
      expect(find.byKey(const ValueKey('journal-toolbar')), findsOneWidget);
      final center = t.getCenter(find.byType(PageView));
      await t.longPressAt(center + const Offset(0, 20));
      await t.pumpAndSettle();
      await press(t, 'Group');
      final id = ink(get).first['inkGroup'];
      expect(id, isNotNull);
      expect(ink(get)[1]['inkGroup'], id);
      expect(ink(get).last['inkGroup'], isNull);
      await t.dragFrom(center, const Offset(47, 27));
      await t.pumpAndSettle();
      expect(ink(get).first['inkX'], greaterThan(0));
      expect(ink(get)[1]['inkX'], ink(get).first['inkX']);
      expect(ink(get)[1]['inkY'], ink(get).first['inkY']);
      expect(ink(get).last['inkX'], isNull);
      expect(ink(get).first['points'], equals(raw));
      await press(t, 'Back');
      expect(ink(get).first['inkZ'], lessThan(0));
      expect(ink(get)[1]['inkZ'], lessThan(0));
      expect(find.byKey(const ValueKey('journal-ink-back')), findsOneWidget);
      await press(t, 'Front');
      expect(ink(get).first['inkZ'], greaterThan(0));
      expect(find.byKey(const ValueKey('journal-ink-back')), findsNothing);
      await press(t, 'Undo');
      expect(ink(get).first['inkZ'], lessThan(0));
      await press(t, 'Undo');
      await press(t, 'Undo');
      expect(ink(get).first['inkX'], isNull);
      expect(ink(get)[1]['inkX'], isNull);
      expect(ink(get).first['inkGroup'], id);
      await press(t, 'Redo');
      expect(ink(get).first['inkX'], greaterThan(0));
      expect(get().pages.first['strokes'], isEmpty);
      await closeJournal(t);
    });
  }

  testWidgets('Crossing lines draw, blank tap clears, long drag selects a block', (t) async {
    final get = await openDevice(t);
    await press(t, 'Draw');
    final center = t.getCenter(find.byType(PageView));
    await t.dragFrom(center - const Offset(50, 0), const Offset(100, 0));
    await t.pump();
    await t.dragFrom(center, const Offset(0, 55));
    await t.pumpAndSettle();
    expect(ink(get), hasLength(2));
    await t.tapAt(center);
    await t.pumpAndSettle();
    expect(find.byTooltip('Front'), findsOneWidget);
    await t.tapAt(center - const Offset(100, 100));
    await t.pumpAndSettle();
    expect(find.byTooltip('Front'), findsNothing);
    final finger = await t.startGesture(center - const Offset(80, 40));
    await t.pump(const Duration(milliseconds: 600));
    await finger.moveTo(center + const Offset(80, 85));
    await t.pump();
    await finger.up();
    await t.pumpAndSettle();
    await press(t, 'Group');
    expect(ink(get).first['inkGroup'], isNotNull);
    expect(ink(get).first['inkGroup'], ink(get).last['inkGroup']);
    await closeJournal(t);
  });

  testWidgets('Partial eraser tracks the moved stroke on a Device page', (t) async {
    final get = await openDevice(t);
    await press(t, 'Draw');
    final center = t.getCenter(find.byType(PageView));
    await t.dragFrom(center - const Offset(70, 0), const Offset(140, 0));
    await t.pumpAndSettle();
    await press(t, 'Object');
    await t.tapAt(t.getCenter(find.byType(PageView)));
    await t.pumpAndSettle();
    expect(find.byTooltip('Front'), findsOneWidget);
    await t.dragFrom(center, const Offset(0, 100));
    await t.pumpAndSettle();
    expect(ink(get).single['inkY'], greaterThan(0));
    await press(t, 'Eraser');
    await t.dragFrom(center - const Offset(0, 20), const Offset(0, 40));
    await t.pumpAndSettle();
    expect(ink(get).single['cuts'], isNull);
    await t.dragFrom(center + const Offset(0, 65), const Offset(0, 70));
    await t.pumpAndSettle();
    expect(ink(get).single['cuts'], isNotEmpty);
    await press(t, 'Undo');
    expect(ink(get).single['cuts'], isNull);
    expect(ink(get).single['inkY'], greaterThan(0));
    await closeJournal(t);
  });
}
