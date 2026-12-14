import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../focus/data/focus_lock_platform.dart';
import '../../reminder/data/habit_reminder_service.dart';
import 'feature_permissions.dart';

/// Initial permission setup for the active workspace. Android grants are
/// device-wide; App Lock disclosure consent belongs to the current workspace.
class PermissionOnboarding extends StatefulWidget {
  const PermissionOnboarding({
    super.key,
    required this.workspaceKey,
    required this.reminders,
    required this.platform,
    required this.child,
    this.storage = const FlutterSecureStorage(
      aOptions: AndroidOptions(resetOnError: false),
    ),
  });

  final String workspaceKey;
  final HabitReminderService reminders;
  final FocusLockPlatform platform;
  final Widget child;
  final FlutterSecureStorage storage;

  @override
  State<PermissionOnboarding> createState() => _PermissionOnboardingState();
}

class _PermissionOnboardingState extends State<PermissionOnboarding>
    with WidgetsBindingObserver {
  bool _loading = true;
  bool _done = false;
  bool _busy = false;
  bool _notifications = false;
  bool _exact = false;
  bool _consent = false;
  bool _accessibility = false;
  String? _message;

  String get _key => 'hds.permission_setup.v1.${widget.workspaceKey}';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  Future<void> _load() async {
    if (!FocusLockPlatform.supported) {
      if (mounted) {
        setState(() {
          _done = true;
          _loading = false;
        });
      }
      return;
    }
    try {
      final seen = await widget.storage.read(key: _key) == 'true';
      if (!mounted) {
        return;
      }
      if (seen) {
        setState(() {
          _done = true;
          _loading = false;
        });
        return;
      }
      await _refresh();
    } catch (_) {
      if (mounted) {
        setState(
          () => _message =
              'Could not check permissions. You can retry or continue.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _refresh() async {
    final status = await widget.reminders.readPermissionStatus();
    if (!mounted) {
      return;
    }
    final consent = await widget.platform.consented();
    if (!mounted) {
      return;
    }
    final accessibility = await widget.platform.enabled();
    if (!mounted) {
      return;
    }
    setState(() {
      _notifications = status.notifications;
      _exact = status.exact;
      _consent = consent;
      _accessibility = accessibility;
    });
  }

  Future<void> _action(Future<void> Function() action) async {
    if (_busy || _loading || _done) {
      return;
    }
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await action();
      if (mounted) {
        await _refresh();
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message =
              'Unable to update permissions. Retry or continue without them.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_done && !_loading && !_busy) {
      unawaited(_action(() async {}));
    }
  }

  Future<void> _continue() async {
    if (_busy || _loading || _done) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.storage.write(key: _key, value: 'true');
    } catch (_) {
      // A failed preference write must not lock users out of offline features.
      // The screen may appear again on next startup.
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Setup could not be saved. It may appear again next time.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _done = true;
          _busy = false;
        });
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_done) {
      return widget.child;
    }
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Set up permissions')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              'Get HDS ready',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            const Text(
              'These permissions are optional. You can change them later in Settings.',
            ),
            const SizedBox(height: 24),
            Text(
              'Notifications',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Text('Receive reminders for scheduled habits.'),
            Text(_notifications ? 'Allowed' : 'Not allowed'),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: _busy || _notifications
                    ? null
                    : () => _action(() async {
                        await requestReminderAccess(
                          context,
                          widget.reminders,
                          widget.platform,
                        );
                      }),
                child: const Text('Allow notifications'),
              ),
            ),
            const Divider(height: 32),
            Text('Exact alarms', style: Theme.of(context).textTheme.titleLarge),
            const Text(
              'Optional: deliver scheduled habit reminders more precisely. Without this, Android may delay reminders.',
            ),
            Text(_exact ? 'Available' : 'Not allowed'),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: _busy || _exact || !_notifications
                    ? null
                    : () => _action(() async {
                        final message = await widget.reminders
                            .requestPermissions(exact: true);
                        if (mounted) {
                          setState(() => _message = message);
                        }
                      }),
                child: const Text('Allow exact alarms'),
              ),
            ),
            const Divider(height: 32),
            Text(
              'App Lock & Anti-Intervention',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const Text(
              'HDS uses Android Accessibility to detect the foreground app package and show a blocking screen over apps you choose during focus or prompt you about pending habits when you enable Anti-Intervention. It does not read screen contents, messages, or passwords. App selection and the focus deadline are stored locally; no app activity is uploaded. You can disable the service anytime in Android Settings.',
            ),
            const SizedBox(height: 8),
            Text(
              _consent && _accessibility
                  ? 'Allowed'
                  : 'Not allowed for this workspace',
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                onPressed: _busy || (_consent && _accessibility)
                    ? null
                    : () => _action(() async {
                        if (!_consent) {
                          await widget.platform.consent();
                        }
                        if (!mounted) {
                          return;
                        }
                        if (!await widget.platform.enabled()) {
                          if (!mounted) {
                            return;
                          }
                          await widget.platform.openSettings();
                        }
                      }),
                child: Text(
                  _consent ? 'Open Accessibility Settings' : 'Agree & continue',
                ),
              ),
            ),
            const Text('Choose which apps to lock later in App Lock settings.'),
            if (_message != null) ...[
              const SizedBox(height: 16),
              Text(
                _message!,
                style: TextStyle(color: Theme.of(context).colorScheme.primary),
              ),
            ],
            if (_busy) const LinearProgressIndicator(),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _busy ? null : _continue,
              child: const Text('Continue to HDS'),
            ),
          ],
        ),
      ),
    );
  }
}
