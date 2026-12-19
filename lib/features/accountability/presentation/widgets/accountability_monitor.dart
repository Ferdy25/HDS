import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../viewmodels/accountability_viewmodel.dart';

class AccountabilityMonitor extends ConsumerStatefulWidget {
  final Widget child;

  const AccountabilityMonitor({super.key, required this.child});

  @override
  ConsumerState<AccountabilityMonitor> createState() =>
      _AccountabilityMonitorState();
}

class _AccountabilityMonitorState extends ConsumerState<AccountabilityMonitor>
    with WidgetsBindingObserver {
  Timer? _timer;
  Timer? _startTimer;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_tick());
    });

    _startTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(_autoStart()),
    );
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(_tick()),
    );
  }

  Future<void> _tick() async {
    if (!mounted) return;

    try {
      await ref.read(accountabilityViewModelProvider).autoStartHigh();
      if (mounted) await ref.read(accountabilityViewModelProvider).reconcile();
    } catch (error) {
      debugPrint('Accountability reconciliation failed: $error');
    }
  }

  Future<void> _autoStart() async {
    if (!mounted) return;
    try {
      await ref.read(accountabilityViewModelProvider).autoStartHigh();
    } catch (error) {
      debugPrint('Automatic focus start: $error');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_tick());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _startTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
