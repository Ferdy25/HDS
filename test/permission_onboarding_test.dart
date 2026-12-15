import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:hds/features/auth/presentation/permission_onboarding.dart';
import 'package:hds/features/focus/data/focus_lock_platform.dart';
import 'package:hds/features/reminder/data/habit_reminder_service.dart';

class _UnusedReminders implements HabitReminderService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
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
}
