import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/database_providers.dart';
import '../../../core/database/hds_database.dart';
import '../../accountability/domain/accountability.dart';
import '../../accountability/presentation/viewmodels/accountability_viewmodel.dart';
import '../data/focus_session_providers.dart';
import '../data/focus_lock_platform.dart';

class InterventionMonitor extends ConsumerStatefulWidget {
  final Widget child;
  const InterventionMonitor({super.key, required this.child});
  @override
  ConsumerState<InterventionMonitor> createState() =>
      _InterventionMonitorState();
}

class _InterventionMonitorState extends ConsumerState<InterventionMonitor>
    with WidgetsBindingObserver {
  late final FocusLockPlatform _platform;
  Timer? _timer;
  bool _busy = false;
  bool _queued = false;
  bool _nativeMissing = false;
  String? _last;
  VoidCallback? _removeStoreListener;
  @override
  void initState() {
    super.initState();
    _platform = ref.read(focusLockPlatformProvider);
    WidgetsBinding.instance.addObserver(this);
    final store = ref.read(accountabilityViewModelProvider).persistence.store;
    void changed() => Timer.run(() {
      if (mounted) unawaited(_sync());
    });
    store.addListener(changed);
    _removeStoreListener = () => store.removeListener(changed);
    _timer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_sync()),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_sync()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _last = null;
      unawaited(_sync());
    }
  }

  Future<void> _sync() async {
    if (_busy) {
      _queued = true;
      return;
    }
    if (!mounted || _nativeMissing || !FocusLockPlatform.supported) {
      return;
    }
    _busy = true;
    try {
      final active = ref.read(activeFocusSessionProvider).asData;
      if (active == null) return;
      final vm = ref.read(accountabilityViewModelProvider);
      final db = ref.read(hdsDatabaseProvider);
      final statuses = await vm.repository.watchStatuses().first;
      if (!mounted) return;
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      final store = vm.persistence.store;
      final windows = <Map<String, Object>>[];
      final autoHigh = <Map<String, Object>>[];
      for (final day in [
        today,
        DateTime(today.year, today.month, today.day + 1),
      ]) {
        for (final h in store.habitsForDate(day)) {
          if (h['isOccurrence'] == true &&
              !store.recurringHabits.any((m) => m['id'] == h['masterId'])) {
            continue;
          }
          final t = AccountabilityTarget.fromHabit(h, day);
          final status = statusFromMap(h, statuses);
          final pending = AccountabilityPolicy.isPending(status);
          // Keep the native schedule through the pending -> active handoff.
          // Terminal or cancelled occurrences must never be re-armed.
          if (!pending &&
              !(t.highPriority && status == AccountabilityStatus.inProgress)) {
            continue;
          }
          final start = t.startAt, end = t.endAt;
          if (start == null || end == null) continue;
          final window = <String, Object>{
            'id': t.occurrenceId,
            'habitId': t.habitId,
            'title': t.snapshot['title']?.toString() ?? 'Habit',
            'start': start.millisecondsSinceEpoch,
            'end': end.millisecondsSinceEpoch,
          };
          if (pending &&
              end.isAfter(now) &&
              store.executionSettingsFor(h)['antiInterventionEnabled'] ==
                  true) {
            windows.add(window);
          }
          if (t.highPriority &&
              end.isAfter(now.subtract(const Duration(seconds: 3)))) {
            autoHigh.add(window);
          }
        }
      }
      windows.sort((a, b) => (a['start'] as int).compareTo(b['start'] as int));
      final running = active.value?.endsAt.millisecondsSinceEpoch ?? 0;
      final fingerprint = jsonEncode([running, windows, autoHigh]);
      if (_last != fingerprint) {
        await _platform.syncAutoHigh(autoHigh);
        await _platform.syncIntervention(windows, running);
        _last = fingerprint;
      }
      final events = await _platform.interventionEvents();
      final acknowledged = <String>[];
      for (final e in events.whereType<Map>()) {
        final id = e['id']?.toString(), habitId = e['habitId']?.toString();
        final at = e['at'];
        if (id == null || habitId == null || at is! int) continue;
        await db
            .into(db.habitEvents)
            .insertOnConflictUpdate(
              HabitEventsCompanion.insert(
                id: id,
                habitId: habitId,
                eventType: e['type']?.toString() ?? 'habit_intervention',
                occurredAt: DateTime.fromMillisecondsSinceEpoch(at),
                payloadJson: Value(jsonEncode(e)),
              ),
            );
        acknowledged.add(id);
      }
      if (acknowledged.isNotEmpty) {
        await _platform.acknowledgeEvents(acknowledged);
      }
    } on MissingPluginException catch (e) {
      _nativeMissing = true;
      debugPrint(
        'Native intervention unavailable; full Android rebuild required: $e',
      );
    } catch (e) {
      debugPrint('Intervention sync: $e');
      _last = null;
    } finally {
      _busy = false;
      if (_queued && mounted) {
        _queued = false;
        scheduleMicrotask(_sync);
      }
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _removeStoreListener?.call();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(activeFocusSessionProvider, (_, _) => unawaited(_sync()));
    return widget.child;
  }
}
