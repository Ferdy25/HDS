import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'journal_garden_test.dart' show openDevice;
import 'journal_ink_test.dart' show closeJournal, ink, press;

void main() {
  testWidgets('Handwriting stroke thickness is independent of Draw and accepts decimals', (t) async {
    const channel = MethodChannel('hds/journal/ink');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    // Keep the raw ink so the test can inspect the captured stroke widths.
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'prepare') return false;
      fail('Unexpected recognition while model is unavailable');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final get = await openDevice(t, lined: false);
    await press(t, 'Handwriting');
    await t.dragFrom(const Offset(80, 380), const Offset(80, 20));
    await t.pumpAndSettle();
    expect(ink(get).last['tool'], 'Handwriting');
    expect(ink(get).last['width'], 2.0);
    await press(t, 'Handwriting thickness');
    final field = find.byKey(const ValueKey('number-Thickness'));
    await t.ensureVisible(field);
    await t.enterText(field, '1,25');
    await t.pumpAndSettle();
    await press(t, 'Close settings');
    await t.dragFrom(const Offset(80, 440), const Offset(80, 20));
    await t.pumpAndSettle();
    expect(ink(get).last['width'], 1.25);
    expect(ink(get).first['width'], 2.0);
    await press(t, 'Fountain Pen');
    await t.dragFrom(const Offset(80, 500), const Offset(80, 20));
    await t.pumpAndSettle();
    expect(ink(get).last['tool'], 'Fountain Pen');
    expect(ink(get).last['width'], 5.0);
    await closeJournal(t);
  });
}
