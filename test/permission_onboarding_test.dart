import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hds/features/auth/presentation/permission_onboarding.dart';
import 'package:hds/features/focus/data/focus_lock_platform.dart';
import 'package:hds/features/reminder/data/habit_reminder_service.dart';

class _UnusedReminders implements HabitReminderService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GrantedReminders implements HabitReminderService {
  @override
  Future<({bool notifications, bool exact})> readPermissionStatus() async =>
      (notifications: true, exact: true);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _GrantedPlatform extends FocusLockPlatform {
  const _GrantedPlatform();

  @override
  Future<bool> consented() async => true;

  @override
  Future<bool> enabled() async => true;
}

void main() {
  testWidgets('unsupported platforms bypass initial permission setup', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: PermissionOnboarding(
            workspaceKey: 'test',
            reminders: _UnusedReminders(),
            platform: const FocusLockPlatform(),
            child: const Text('Home ready'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Home ready'), findsOneWidget);
      expect(find.text('Set up permissions'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('permission groups fit a small screen and continue to Home', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    try {
      await tester.pumpWidget(
        MaterialApp(
          home: PermissionOnboarding(
            workspaceKey: 'account-test',
            reminders: _GrantedReminders(),
            platform: const _GrantedPlatform(),
            child: const Text('Home ready'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text("Let's get you ready."), findsOneWidget);
      expect(find.text('Notifications enabled'), findsOneWidget);
      expect(find.text('Exact alarms enabled'), findsOneWidget);
      expect(find.text('App Lock & prompts'), findsOneWidget);
      expect(tester.takeException(), isNull);
      final continueButton = find.text('Continue to HDS');
      await tester.ensureVisible(continueButton);
      await tester.tap(continueButton);
      await tester.pumpAndSettle();
      expect(find.text("You're all set!"), findsOneWidget);
      expect(find.text('2 of 2 permission groups enabled'), findsOneWidget);
      final homeButton = find.text('Go to Home');
      await tester.ensureVisible(homeButton);
      await tester.tap(homeButton);
      await tester.pumpAndSettle();
      expect(find.text('Home ready'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
