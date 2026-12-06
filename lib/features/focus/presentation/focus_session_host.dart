import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/focus_session_providers.dart';
import '../data/focus_lock_platform.dart';
import '../domain/focus_session.dart';

class FocusSessionHost extends ConsumerStatefulWidget {
  final Widget child;
  const FocusSessionHost({super.key, required this.child});
  @override
  ConsumerState<FocusSessionHost> createState() => _FocusSessionHostState();
}

class _FocusSessionHostState extends ConsumerState<FocusSessionHost>
    with WidgetsBindingObserver {
  static const primary = Color(0xFF7256CB);
  Timer? _timer;
  String? _sessionId;
  bool _expanded = true;
  bool _stopDialog = false;
  List<int> _breaks = [];
  DateTime? _stoppedAt;
  bool _readingNative = false;
  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => unawaited(_tick()),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_tick());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(_tick());
      unawaited(_readBreakRequest());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _readBreakRequest() async {
    if (_readingNative || !mounted || !FocusLockPlatform.supported) return;
    _readingNative = true;
    try {
      final session = ref.read(activeFocusSessionProvider).asData?.value;
      if (session == null) return;
      final request = await FocusLockPlatform().takeBreakRequest();
      if (!mounted ||
          request == null ||
          session.highPriority ||
          request['sessionId'] != session.id ||
          request['at'] is! int)
        return;
      final at = DateTime.fromMillisecondsSinceEpoch(request['at'] as int);
      if (at.isBefore(session.startedAt) ||
          at.isAfter(DateTime.now()) ||
          DateTime.now().difference(at).inMinutes >= 7)
        return;
      setState(() => _expanded = true);
      await _askStop(session, stoppedAt: at);
    } catch (e) {
      debugPrint('Break request unavailable: $e');
    } finally {
      _readingNative = false;
    }
  }

  Future<void> _tick() async {
    if (!mounted) return;
    final session = ref.read(activeFocusSessionProvider).asData?.value;
    if (session == null) return;
    setState(() {});
    if (!_stopDialog && !_busy) unawaited(_readBreakRequest());
    if (session.isExpiredAt(DateTime.now()) && !_busy) {
      final vm = ref.read(focusSessionViewModelProvider);
      await _run(() => vm.complete(session));
    }
  }

  String _format(Duration duration) {
    final seconds = (duration.inMilliseconds / 1000).ceil();
    String pad(int value) => value.toString().padLeft(2, '0');
    final h = seconds ~/ 3600;
    final m = seconds % 3600 ~/ 60;
    final s = seconds % 60;
    return h > 0 ? '${pad(h)}:${pad(m)}:${pad(s)}' : '${pad(m)}:${pad(s)}';
  }

  Future<void> _run(Future<String?> Function() action) async {
    if (_busy || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _stopDialog = false;
    });
    try {
      final message = await action();
      if (mounted && message != null) setState(() => _error = message);
    } catch (error) {
      debugPrint('Focus session update failed: $error');
      if (mounted)
        setState(() => _error = 'Unable to save session. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _askStop(FocusSession session, {DateTime? stoppedAt}) async {
    if (_busy || session.isExpiredAt(DateTime.now())) return;
    final vm = ref.read(focusSessionViewModelProvider);
    try {
      final stopped = stoppedAt ?? DateTime.now();
      final breaks = await vm.availableBreaks(session, stopped);
      if (!mounted ||
          _sessionId != session.id ||
          session.isExpiredAt(DateTime.now()))
        return;
      setState(() {
        _stoppedAt = stopped;
        _breaks = breaks;
        _stopDialog = true;
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = 'Unable to check the schedule.');
    }
  }

  Future<void> _pickReschedule(FocusSession session) async {
    setState(() => _stopDialog = false);
    final now = DateTime.now();
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(now.add(const Duration(minutes: 5))),
    );
    if (!mounted ||
        picked == null ||
        _sessionId != session.id ||
        session.isExpiredAt(DateTime.now()))
      return;
    final vm = ref.read(focusSessionViewModelProvider);
    await _run(() => vm.reschedule(session, picked.hour * 60 + picked.minute));
  }

  Widget _banner(FocusSession session, DateTime now) => Material(
    color: primary,
    child: SafeArea(
      bottom: false,
      child: InkWell(
        onTap: () => setState(() => _expanded = true),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              const Icon(Icons.timer_outlined, color: Colors.white),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  session.isOnBreakAt(now)
                      ? 'Break · ${session.title}'
                      : session.title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Text(
                _format(
                  session.isOnBreakAt(now)
                      ? session.breakRemainingAt(now)
                      : session.remainingAt(now),
                ),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 21,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 10),
              const Icon(Icons.open_in_full, color: Colors.white, size: 18),
            ],
          ),
        ),
      ),
    ),
  );
  Widget _fullScreen(FocusSession session, DateTime now) {
    final onBreak = session.isOnBreakAt(now);
    final expired = session.isExpiredAt(now);
    return Material(
      color: Colors.white,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: (constraints.maxHeight - 48)
                    .clamp(0.0, double.infinity)
                    .toDouble(),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          onBreak ? 'BREAK TIME' : 'FOCUS SESSION',
                          style: const TextStyle(
                            color: primary,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Minimize session',
                        onPressed: () => setState(() => _expanded = false),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    session.title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    expired
                        ? 'Saving completion...'
                        : onBreak
                        ? 'Rest for a moment. Focus resumes automatically.'
                        : 'One task at a time.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.grey),
                  ),
                  const SizedBox(height: 32),
                  Center(
                    child: SizedBox(
                      width: 220,
                      height: 220,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox.expand(
                            child: CircularProgressIndicator(
                              value: onBreak
                                  ? (session
                                                .breakRemainingAt(now)
                                                .inMilliseconds /
                                            session.breakDurationMs)
                                        .clamp(0.0, 1.0)
                                        .toDouble()
                                  : session.progressAt(now),
                              strokeWidth: 8,
                              color: primary,
                              backgroundColor: const Color(0xFFEDEAF5),
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _format(
                                  onBreak
                                      ? session.breakRemainingAt(now)
                                      : session.remainingAt(now),
                                ),
                                style: const TextStyle(
                                  fontSize: 40,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                onBreak ? 'Break remaining' : 'Remaining',
                                style: const TextStyle(color: Colors.grey),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (onBreak) ...[
                    const SizedBox(height: 14),
                    Text(
                      'Focus remaining: ${_format(session.remainingAt(now))}',
                      textAlign: TextAlign.center,
                    ),
                  ],
                  const SizedBox(height: 32),
                  if (_busy) const LinearProgressIndicator(),
                  if (!expired)
                    TextButton(
                      onPressed: _busy ? null : () => _askStop(session),
                      child: const Text(
                        'Stop Session',
                        style: TextStyle(color: Colors.red),
                      ),
                    ),
                  if (_error != null)
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.red),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(activeFocusSessionProvider).asData?.value;
    if (session?.id != _sessionId) {
      _sessionId = session?.id;
      _expanded = true;
      _stopDialog = false;
      _error = null;
    }
    final now = DateTime.now();
    return Stack(
      fit: StackFit.expand,
      children: [
        Column(
          children: [
            if (session != null && !_expanded) _banner(session, now),
            Expanded(child: widget.child),
          ],
        ),
        if (session != null && _expanded)
          Positioned.fill(child: _fullScreen(session, now)),
        if (session != null && _stopDialog && !session.isExpiredAt(now)) ...[
          Positioned.fill(
            child: ModalBarrier(
              dismissible: true,
              onDismiss: () => setState(() => _stopDialog = false),
              color: Colors.black54,
            ),
          ),
          Center(
            child: AlertDialog(
              title: const Text('Stop focus session?'),
              content: Text(
                session.highPriority
                    ? 'High priority cannot take breaks or reschedule. Ending now will mark this habit as failed.'
                    : _breaks.isNotEmpty
                    ? 'Choose a break that fits before your next habit. The remaining focus time will resume automatically.'
                    : 'No break fits. Reschedule or mark this habit as failed.',
              ),
              actions: [
                TextButton(
                  onPressed: () => setState(() => _stopDialog = false),
                  child: const Text('Cancel'),
                ),
                if (!session.highPriority) ...[
                  for (final minutes in [1, 5, 7])
                    if (_breaks.isNotEmpty)
                      FilledButton.tonal(
                        onPressed:
                            _breaks.contains(minutes) &&
                                _stoppedAt != null &&
                                _stoppedAt!
                                    .add(Duration(minutes: minutes))
                                    .isAfter(now)
                            ? () {
                                final vm = ref.read(
                                  focusSessionViewModelProvider,
                                );
                                unawaited(
                                  _run(
                                    () => vm.pause(
                                      session,
                                      minutes: minutes,
                                      stoppedAt: _stoppedAt,
                                    ),
                                  ),
                                );
                              }
                            : null,
                        child: Text('$minutes min'),
                      ),
                  if (!_breaks.any(
                    (m) =>
                        _stoppedAt != null &&
                        _stoppedAt!.add(Duration(minutes: m)).isAfter(now),
                  ))
                    FilledButton(
                      onPressed: () => _pickReschedule(session),
                      child: const Text('Reschedule'),
                    ),
                ],
                TextButton(
                  onPressed: () {
                    final vm = ref.read(focusSessionViewModelProvider);
                    unawaited(_run(() => vm.stop(session)));
                  },
                  child: const Text(
                    'Fail Habit',
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
