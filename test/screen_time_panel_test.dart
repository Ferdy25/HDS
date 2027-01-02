import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hds/features/navigation/presentation/screen_time_panel.dart';

void main() {
  const channel = MethodChannel('com.hds.app.hds/screen_time');
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  testWidgets(
    'Automatic permission check, seven real day reads, hour filtering and detail',
    (t) async {
      var allowed = false, reads = 0, settings = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'allowed':
            return allowed;
          case 'settings':
            settings++;
            return null;
          case 'read':
            reads++;
            final day = (call.arguments as Map)['daysAgo'];
            return {
              'hasEvents': day == 0 || day == 1,
              'apps': [
                if (day == 0 || day == 1)
                  {
                    'packageName': 'sample.mail',
                    'label': 'Mail sample',
                    'millis': 3600000,
                    'category': 'Productivity',
                    'hours': List.generate(24, (i) => i == 13 ? 3600000 : 0),
                  },
                if (day == 0)
                  {
                    'packageName': 'sample.reader',
                    'label': 'Reader sample',
                    'millis': 1800000,
                    'category': 'Other',
                    'hours': List.generate(24, (i) => i == 14 ? 1800000 : 0),
                  },
              ],
            };
          default:
            fail('Unexpected method');
        }
      });
      await t.binding.setSurfaceSize(const Size(390, 1000));
      addTearDown(() => t.binding.setSurfaceSize(null));
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: ScreenTimePanel())),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Open Usage Access'), findsOneWidget);
      expect(reads, 0);
      await t.tap(find.text('Open Usage Access'));
      await t.pumpAndSettle();
      expect(settings, 1);
      allowed = true;
      await t.tap(find.text('Check permission'));
      await t.pumpAndSettle();
      expect(reads, 7);
      expect(find.text('1h 30m'), findsOneWidget);
      expect(find.byKey(const ValueKey('usage-sample.reader')), findsOneWidget);
      final hour = find.byKey(const ValueKey('usage-bar-day-13'));
      await t.tap(hour);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('usage-sample.reader')), findsNothing);
      await t.tap(hour);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('usage-sample.reader')), findsOneWidget);
      await t.tap(find.text('Week'));
      await t.pumpAndSettle();
      expect(find.text('2h 30m'), findsOneWidget);
      expect(find.textContaining('2/7 days available'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('usage-sample.mail')));
      await t.pumpAndSettle();
      expect(find.text('Mail sample'), findsWidgets);
      await t.tap(find.byIcon(Icons.close));
      await t.pumpAndSettle();
      await t.tap(find.text('Day'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Yesterday'));
      await t.tap(find.text('Yesterday'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('usage-sample.reader')), findsNothing);
      allowed = false;
      await t.tap(find.byTooltip('Refresh screen time'));
      await t.pumpAndSettle();
      expect(find.text('Open Usage Access'), findsOneWidget);
      expect(find.byKey(const ValueKey('usage-sample.mail')), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
}
