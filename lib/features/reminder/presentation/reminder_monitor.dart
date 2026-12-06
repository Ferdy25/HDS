import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../accountability/domain/accountability.dart';
import '../../accountability/presentation/viewmodels/accountability_viewmodel.dart';
import '../data/habit_reminder_service.dart';

class ReminderMonitor extends ConsumerStatefulWidget {
  final Widget child;

  const ReminderMonitor({super.key, required this.child});

  @override
  ConsumerState<ReminderMonitor> createState() => _ReminderMonitorState();
}

class _ReminderMonitorState extends ConsumerState<ReminderMonitor>
    with WidgetsBindingObserver {
  late final HabitReminderService _service;

  Timer? _debounce;
  Timer? _periodic;

  StreamSubscription<Map<String, AccountabilityStatus>>? _statusSubscription;

  @override
  void initState() {
    super.initState();

    _service = ref.read(habitReminderServiceProvider);

    WidgetsBinding.instance.addObserver(this);

    _service.persistence.store.addListener(_scheduleSync);

    _statusSubscription = ref
        .read(accountabilityRepositoryProvider)
        .watchStatuses()
        .listen(
          (_) => _scheduleSync(),
          onError: (Object error) {
            debugPrint('Reminder status stream error: $error');
          },
        );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_start());
    });

    _periodic = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _scheduleSync(),
    );
  }

  Future<void> _start() async {
    try {
      await _service.initialize();
      await _service.requestPermissions();
      await _service.sync();
    } catch (error) {
      debugPrint('Reminder initialization failed: $error');
    }
  }

  void _scheduleSync() {
    if (!mounted) return;

    // Avoid inheriting a Drift transaction zone from store changes.
    Zone.root.run(() {
      _debounce?.cancel();

      _debounce = Timer(
        const Duration(milliseconds: 600),
        () => unawaited(_sync()),
      );
    });
  }

  Future<void> _sync() async {
    if (!mounted) return;

    try {
      await _service.sync();
    } catch (error) {
      debugPrint('Reminder synchronization failed: $error');
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _scheduleSync();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _periodic?.cancel();

    _statusSubscription?.cancel();

    _service.persistence.store.removeListener(_scheduleSync);

    WidgetsBinding.instance.removeObserver(this);

    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
