import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../focus/data/focus_lock_platform.dart';
import '../../reminder/data/habit_reminder_service.dart';

const appLockDisclosure =
    'HDS uses Android Accessibility to detect the foreground app package and show a blocking screen over apps you choose during focus or prompt you about pending habits when you enable Anti-Intervention. It does not read screen contents, messages, or passwords. App selection and the focus deadline are stored locally; no app activity is uploaded. You can disable the service anytime in Android Settings.';

/// Call only from an explicit user action, never from a background monitor.
Future<bool> requestAppLockAccess(
  BuildContext context,
  FocusLockPlatform platform,
) async {
  if (!FocusLockPlatform.supported) {
    return true;
  }
  try {
    if (!await platform.consented()) {
      if (!context.mounted) {
        return false;
      }
      final agreed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: const Color(0xFFFAFAF8),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          titleTextStyle: const TextStyle(
            color: Color(0xFF252525),
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
          contentTextStyle: const TextStyle(
            color: Color(0xFF626262),
            fontSize: 14,
          ),
          title: const Text('App Lock permission'),
          content: const SingleChildScrollView(child: Text(appLockDisclosure)),
          actions: [
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF995400),
              ),
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Not now'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF8700),
                foregroundColor: const Color(0xFF252525),
                elevation: 0,
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Agree & continue'),
            ),
          ],
        ),
      );
      if (agreed != true || !context.mounted) {
        return false;
      }
      await platform.consent();
    }
    if (!context.mounted) {
      return false;
    }
    if (await platform.enabled()) {
      return true;
    }
    if (!context.mounted) {
      return false;
    }
    // Android requires the user to enable Accessibility in its own Settings.
    await platform.openSettings();
    return false;
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to request App Lock permission.')),
      );
    }
    return false;
  }
}

/// Notification requests may be suppressed by Android after repeated denials.
/// Offer the system notification settings in that case, without retry loops.
Future<void> requestReminderAccess(
  BuildContext context,
  HabitReminderService reminders,
  FocusLockPlatform platform, {
  bool exact = true,
}) async {
  if (!FocusLockPlatform.supported) {
    return;
  }
  try {
    final status = await reminders.readPermissionStatus();
    if (!context.mounted) {
      return;
    }
    if (status.notifications && (!exact || status.exact)) {
      return;
    }
    final message = await reminders.requestPermissions(exact: exact);
    if (!context.mounted) {
      return;
    }
    final after = await reminders.readPermissionStatus();
    if (!context.mounted) {
      return;
    }
    if (!after.notifications) {
      final open = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          backgroundColor: const Color(0xFFFAFAF8),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
          ),
          titleTextStyle: const TextStyle(
            color: Color(0xFF252525),
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
          contentTextStyle: const TextStyle(
            color: Color(0xFF626262),
            fontSize: 14,
          ),
          title: const Text('Notification permission'),
          content: const Text(
            'Reminders need notification access. You can allow notifications in Android Settings or continue without them.',
          ),
          actions: [
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF995400),
              ),
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Not now'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFFF8700),
                foregroundColor: const Color(0xFF252525),
                elevation: 0,
                minimumSize: const Size(0, 48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Open settings'),
            ),
          ],
        ),
      );
      if (open == true && context.mounted) {
        await platform.openNotificationSettings();
      }
    } else if (message != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Unable to request notification permission.'),
        ),
      );
    }
  }
}

Future<void> requestHabitFeaturePermissions(
  BuildContext context,
  Map<String, dynamic> settings,
) async {
  if (!FocusLockPlatform.supported || !context.mounted) {
    return;
  }
  if (settings['appLockEnabled'] != true &&
      settings['antiInterventionEnabled'] != true &&
      settings['reminderEnabled'] != true) {
    return;
  }
  final container = ProviderScope.containerOf(context, listen: false);
  final platform = container.read(focusLockPlatformProvider);
  final reminders = container.read(habitReminderServiceProvider);
  if (settings['appLockEnabled'] == true ||
      settings['antiInterventionEnabled'] == true) {
    final ready = await requestAppLockAccess(context, platform);
    // Avoid stacking a notification prompt over Android Accessibility Settings.
    if (!ready || !context.mounted) {
      return;
    }
  }
  if (settings['reminderEnabled'] == true && context.mounted) {
    await requestReminderAccess(context, reminders, platform);
  }
}
