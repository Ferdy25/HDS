import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/navigation/presentation/screen_time_panel.dart';

void main() {
  const channel = MethodChannel('com.hds.app.hds/screen_time');
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  testWidgets('Screen time reads only on request and shows permission and app bars', (t) async {
    var allowed = false;
    var reads = 0;
    var settings = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'allowed': return allowed;
        case 'settings': settings++; return null;
        case 'read':
          reads++;
          final day = (call.arguments as Map)['daysAgo'];
          return {'hasEvents': true, 'apps': [
            {'packageName': 'sample.mail', 'label': 'Mail sample', 'millis': 3600000},
            if (day == 0)
              {'packageName': 'sample.reader', 'label': 'Reader sample', 'millis': 1800000},
          ]};
        default: fail('Unexpected method');
      }
    });
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: ScreenTimePanel()))));
    expect(reads, 0);
    await t.tap(find.text('Show screen time'));
    await t.pumpAndSettle();
    expect(find.text('Open Usage Access'), findsOneWidget);
    expect(reads, 0);
    await t.tap(find.text('Open Usage Access'));
    await t.pumpAndSettle();
    expect(settings, 1);
    allowed = true;
    await t.tap(find.text('Check permission'));
    await t.pumpAndSettle();
    expect(reads, 1);
    expect(find.text('1h 30m'), findsOneWidget);
    expect(find.byKey(const ValueKey('usage-sample.reader')), findsOneWidget);
    await t.tap(find.text('Yesterday'));
    await t.pumpAndSettle();
    expect(reads, 2);
    expect(find.byKey(const ValueKey('usage-sample.reader')), findsNothing);
    expect(find.byKey(const ValueKey('usage-sample.mail')), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
