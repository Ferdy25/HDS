import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../focus/data/focus_lock_platform.dart';
import '../../reminder/data/habit_reminder_service.dart';

const _background = Color(0xFFFAFAF8);
const _orange = Color(0xFFFF8700);
const _ink = Color(0xFF252525);
const _muted = Color(0xFF626262);
const _card = Color(0xFFEDEDEA);
const _green = Color(0xFF226747);
final _permissionLogo = base64Decode(
  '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'
  'Znhg5/8C9SBdYkUWse0AAAAASUVORK5CYII=',
);

Widget hdsPermissionEntryLogo({double size = 72}) => ClipRRect(
  borderRadius: BorderRadius.circular(20),
  child: Image.memory(
    _permissionLogo,
    width: size,
    height: size,
    fit: BoxFit.cover,
    gaplessPlayback: true,
  ),
);

/// Android permissions remain device-wide; disclosure and completion are
/// scoped to the active workspace. No permission is mandatory for entry.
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
  bool _success = false;
  bool _busy = false;
  bool _notifications = false;
  bool _exact = false;
  bool _consent = false;
  bool _accessibility = false;
  bool _known = false;
  int _initialStage = 0;
  String? _message;
  String get _key => 'hds.permission_setup.v1.${widget.workspaceKey}';
  bool get _foreground =>
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  bool get _lockReady => _consent && _accessibility;
  int get _enabledCount =>
      (_notifications && _exact ? 1 : 0) + (_lockReady ? 1 : 0);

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
        _queueInitial();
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
      _known = true;
    });
  }

  Future<void> _action(Future<void> Function() action) async {
    if (_busy || _loading || _done || _success) {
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
        setState(() {
          _known = false;
          _message =
              'Unable to update permissions. Retry or continue without them.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _queueInitial() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          _foreground &&
          _known &&
          !_done &&
          !_success &&
          !_loading &&
          !_busy) {
        unawaited(_advanceInitial());
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _advanceInitial() async {
    if (_initialStage == 0) {
      _initialStage = 1;
      if (!_notifications) {
        await _action(() async {
          await widget.reminders.requestPermissions();
        });
      }
      if (mounted && _foreground) {
        _queueInitial();
      }
      return;
    }
    if (_initialStage == 1) {
      _initialStage = 2;
      if (_notifications && !_exact) {
        await _action(_requestExact);
      }
      if (mounted && _foreground) {
        _queueInitial();
      }
      return;
    }
    if (_initialStage == 2) {
      _initialStage = 3;
      if (!_consent) {
        await _action(_requestLock);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_done &&
        !_loading &&
        !_busy &&
        !_success) {
      unawaited(_resume());
    }
  }

  Future<void> _resume() async {
    await _action(() async {});
    if (mounted) {
      _queueInitial();
    }
  }

  Future<bool> _prompt({
    required IconData icon,
    required String title,
    required String subtitle,
    required List<Widget> details,
    required String action,
  }) async {
    return await showGeneralDialog<bool>(
          context: context,
          barrierDismissible: false,
          barrierColor: Colors.black38,
          transitionDuration: const Duration(milliseconds: 275),
          pageBuilder: (dialogContext, animation, secondaryAnimation) =>
              SafeArea(
                child: Dialog(
                  backgroundColor: _background,
                  surfaceTintColor: Colors.transparent,
                  elevation: 0,
                  insetPadding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 24,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 390),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _icon(icon, _orange, _ink, size: 52),
                          const SizedBox(height: 12),
                          _text(title, size: 22, bold: true, center: true),
                          const SizedBox(height: 6),
                          _text(
                            subtitle,
                            size: 13,
                            color: _muted,
                            center: true,
                          ),
                          const SizedBox(height: 16),
                          ...details,
                          const SizedBox(height: 18),
                          _primary(
                            action,
                            () => Navigator.of(dialogContext).pop(true),
                          ),
                          const SizedBox(height: 6),
                          _link(
                            'Not now',
                            () => Navigator.of(dialogContext).pop(false),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          transitionBuilder: (context, animation, secondaryAnimation, child) {
            final curve = animation.drive(
              CurveTween(curve: Curves.easeOutCubic),
            );
            return FadeTransition(
              opacity: curve,
              child: ScaleTransition(
                scale: Tween<double>(begin: 0.96, end: 1).animate(curve),
                child: child,
              ),
            );
          },
        ) ==
        true;
  }

  Future<void> _requestExact() async {
    if (!_notifications || _exact || !mounted) {
      return;
    }
    final agreed = await _prompt(
      icon: Icons.alarm_rounded,
      title: 'Precise reminders',
      subtitle: 'Let HDS deliver scheduled reminders at the time you choose.',
      details: [
        _text(
          'Without this, reminders may be delayed.',
          size: 12,
          color: _muted,
          center: true,
        ),
      ],
      action: 'Open permission settings',
    );
    if (!mounted || !agreed) {
      return;
    }
    await widget.reminders.requestPermissions(exact: true);
  }

  Future<void> _requestNotifications() async {
    await _refresh();
    if (!mounted) {
      return;
    }
    if (!_notifications) {
      await widget.reminders.requestPermissions();
      if (!mounted) {
        return;
      }
      await _refresh();
      if (!mounted) {
        return;
      }
      if (!_notifications) {
        final agreed = await _prompt(
          icon: Icons.notifications_none_rounded,
          title: 'Enable notifications?',
          subtitle: 'Stay on track with habit reminders.',
          details: [
            _text(
              'You can allow notifications in Android Settings or continue without them.',
              size: 13,
              color: _muted,
              center: true,
            ),
          ],
          action: 'Open settings',
        );
        if (agreed && mounted) {
          await widget.platform.openNotificationSettings();
        }
        return;
      }
    }
    await _requestExact();
  }

  Future<void> _requestLock() async {
    await _refresh();
    if (!mounted) {
      return;
    }
    if (!_consent) {
      final agreed = await _prompt(
        icon: Icons.verified_user_outlined,
        title: 'Enable App Lock & Focus?',
        subtitle: 'Stay focused on what matters.',
        details: [
          _disclosure(
            'Detect active apps',
            'Uses Accessibility to identify the open app.',
          ),
          _disclosure(
            'Block distractions',
            'Shows a lock screen over selected apps.',
          ),
          _disclosure(
            'Support your habits',
            'Shows prompts when intervention is enabled.',
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _card,
              borderRadius: BorderRadius.circular(12),
            ),
            child: _text(
              'Does not read messages, passwords or screen content. App selection and focus deadlines stay on device. No app activity is uploaded. You can disable the service in Android Settings.',
              size: 12,
              color: _muted,
            ),
          ),
        ],
        action: 'Agree & continue',
      );
      if (!agreed || !mounted) {
        return;
      }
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
  }

  Future<void> _continue() async {
    if (_busy || _loading || _done || _success) {
      return;
    }
    _initialStage = 3;
    setState(() => _busy = true);
    try {
      await _refresh();
    } catch (_) {
      if (mounted) {
        setState(() => _known = false);
      }
    } finally {
      if (mounted) {
        setState(() {
          _success = true;
          _busy = false;
        });
      }
    }
  }

  Future<void> _finish() async {
    if (_busy || _done) {
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.storage.write(key: _key, value: 'true');
    } catch (_) {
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

  static Widget _text(
    String text, {
    double size = 14,
    bool bold = false,
    Color color = _ink,
    bool center = false,
  }) => Text(
    text,
    textAlign: center ? TextAlign.center : TextAlign.start,
    style: TextStyle(
      fontSize: size,
      height: 1.3,
      color: color,
      fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
    ),
  );

  static Widget _icon(IconData icon, Color bg, Color fg, {double size = 44}) =>
      Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Icon(icon, color: fg, size: size * 0.55),
      );

  static Widget _primary(String label, VoidCallback? onPressed) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: _orange,
        foregroundColor: _ink,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
      ),
      child: _text(label, size: 15, bold: true, center: true),
    ),
  );

  static Widget _link(String label, VoidCallback? onPressed) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(foregroundColor: _muted),
    child: _text(label, size: 13, bold: true, color: _muted, center: true),
  );

  static Widget _disclosure(String heading, String body) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const CircleAvatar(
          radius: 11,
          backgroundColor: Color(0xFFFFE3B8),
          child: Icon(Icons.check_rounded, size: 14, color: Color(0xFF995400)),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _text(heading, bold: true, size: 13),
              _text(body, size: 12, color: _muted),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _status(String label, bool enabled) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: _known && enabled ? const Color(0xFFDCEFE1) : Colors.white,
      borderRadius: BorderRadius.circular(7),
    ),
    child: _text(
      _known
          ? '$label${enabled ? ' enabled' : ' not enabled'}'
          : '$label unknown',
      size: 11,
      bold: true,
      color: _known && enabled ? _green : _muted,
    ),
  );

  Widget _permissionCard({
    required IconData icon,
    required Color iconBg,
    required Color iconFg,
    required String title,
    required String description,
    required List<Widget> statuses,
    required bool ready,
    required VoidCallback enable,
  }) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: _card,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _icon(icon, iconBg, iconFg),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _text(title, size: 15, bold: true),
              const SizedBox(height: 4),
              _text(description, size: 12, color: _muted),
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 6, children: statuses),
              if (!_known || !ready) ...[
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: _busy ? null : enable,
                    style: FilledButton.styleFrom(
                      backgroundColor: _orange,
                      foregroundColor: _ink,
                      elevation: 0,
                      minimumSize: const Size(80, 36),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(9),
                      ),
                    ),
                    child: _text('Enable', size: 12, bold: true, center: true),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (_done) {
      return widget.child;
    }
    if (_loading) {
      return const Scaffold(
        backgroundColor: _background,
        body: Center(child: CircularProgressIndicator(color: _orange)),
      );
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: _background,
        systemNavigationBarColor: _background,
      ),
      child: Scaffold(
        backgroundColor: _background,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final compact = constraints.maxHeight < 680;
              final padding = constraints.maxWidth < 350 ? 16.0 : 24.0;
              return SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: padding,
                  vertical: 20,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 430,
                      minHeight: (constraints.maxHeight - 40)
                          .clamp(0.0, double.infinity)
                          .toDouble(),
                    ),
                    child: IntrinsicHeight(
                      child: Column(
                        children: [
                          if (_success) ...[
                            const Spacer(flex: 2),
                            const CircleAvatar(
                              radius: 46,
                              backgroundColor: Color(0xFFDCEFE1),
                              child: Icon(
                                Icons.check_rounded,
                                size: 58,
                                color: _green,
                              ),
                            ),
                            const SizedBox(height: 18),
                            _text(
                              "You're all set!",
                              size: 28,
                              bold: true,
                              center: true,
                            ),
                            const SizedBox(height: 10),
                            _text(
                              "Let's build better habits together.",
                              size: 14,
                              color: _muted,
                              center: true,
                            ),
                            const SizedBox(height: 26),
                            _text(
                              _known
                                  ? '$_enabledCount of 2 permission groups enabled'
                                  : 'Permission status unavailable',
                              size: 13,
                              color: _muted,
                              center: true,
                            ),
                            const SizedBox(height: 8),
                            _text(
                              'You can enable the others anytime.',
                              size: 13,
                              color: _muted,
                              center: true,
                            ),
                            const Spacer(flex: 3),
                            _primary('Go to Home', _busy ? null : _finish),
                            const SizedBox(height: 32),
                          ] else ...[
                            SizedBox(height: compact ? 12 : 44),
                            hdsPermissionEntryLogo(),
                            const SizedBox(height: 16),
                            _text(
                              "Let's get you ready.",
                              size: 27,
                              bold: true,
                              center: true,
                            ),
                            const SizedBox(height: 8),
                            _text(
                              "A few permissions for a better experience.\nYou're always in control.",
                              size: 13,
                              color: _muted,
                              center: true,
                            ),
                            SizedBox(height: compact ? 22 : 34),
                            _permissionCard(
                              icon: Icons.notifications_none_rounded,
                              iconBg: const Color(0xFFFFE3B8),
                              iconFg: const Color(0xFF995400),
                              title: 'Notifications',
                              description: 'Stay on track with habit reminders at the right time.',
                              statuses: [
                                _status('Notifications', _notifications),
                                _status('Exact alarms', _exact),
                              ],
                              ready: _notifications && _exact,
                              enable: () {
                                unawaited(_action(_requestNotifications));
                              },
                            ),
                            const SizedBox(height: 12),
                            _permissionCard(
                              icon: Icons.verified_user_outlined,
                              iconBg: const Color(0xFFDCEFE1),
                              iconFg: _green,
                              title: 'App Lock & Focus',
                              description:
                                  'Reduce distractions during your habits.',
                              statuses: [_status('Access', _lockReady)],
                              ready: _lockReady,
                              enable: () {
                                unawaited(_action(_requestLock));
                              },
                            ),
                            if (_message != null) ...[
                              const SizedBox(height: 10),
                              _text(
                                _message!,
                                size: 12,
                                color: _muted,
                                center: true,
                              ),
                            ],
                            if (_busy)
                              const Padding(
                                padding: EdgeInsets.only(top: 10),
                                child: LinearProgressIndicator(color: _orange),
                              ),
                            const Spacer(),
                            const SizedBox(height: 22),
                            _text(
                              'All permissions are optional.\nYou can change them later in Profile.',
                              size: 13,
                              color: _muted,
                              center: true,
                            ),
                            const SizedBox(height: 24),
                            _primary(
                              'Continue to HDS',
                              _busy ? null : _continue,
                            ),
                            _link('Set up later', _busy ? null : _continue),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
