import 'intervention_monitor.dart';

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/focus_lock_platform.dart';
import '../data/focus_session_providers.dart';
import '../domain/focus_session.dart';
import '../domain/focus_lock_window.dart';

/// The existing Focus Session stream remains the source of truth.
class AppLockMonitor extends ConsumerStatefulWidget {
  final Widget child;
  const AppLockMonitor({super.key, required this.child});
  @override
  ConsumerState<AppLockMonitor> createState() => _AppLockMonitorState();
}

class _AppLockMonitorState extends ConsumerState<AppLockMonitor>
    with WidgetsBindingObserver {
  late final FocusLockPlatform _platform;
  Future<void> _queue = Future<void>.value();
  Timer? _retry;
  String? _sent;

  @override
  void initState() {
    super.initState();
    _platform = ref.read(focusLockPlatformProvider);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _refresh();
    });
    _retry = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) _refresh();
    });
  }

  void _refresh({bool force = false}) {
    if (!mounted || !FocusLockPlatform.supported) return;
    final data = ref.read(activeFocusSessionProvider).asData;
    if (data != null) _send(data.value, force: force);
  }

  void _send(FocusSession? session, {bool force = false}) {
    if (!FocusLockPlatform.supported) return;
    final window = FocusLockWindow.fromSession(session, DateTime.now());
    final key = window == null
        ? 'off'
        : '${window.sessionId}:${window.deadline.millisecondsSinceEpoch}:${window.breakUntil?.millisecondsSinceEpoch ?? 0}';
    if (!force && _sent == key) return;
    _sent = key;
    _queue = _queue.then((_) async {
      if (!mounted) return;
      try {
        await _platform.sync(window);
      } catch (error) {
        debugPrint('App Lock synchronization failed: $error');
        if (_sent == key) _sent = null;
      }
    });
    unawaited(_queue);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh(force: true);
  }

  @override
  void dispose() {
    _retry?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(activeFocusSessionProvider, (previous, next) {
      final data = next.asData;
      if (data != null) _send(data.value);
    });
    return InterventionMonitor(child: widget.child);
  }
}
