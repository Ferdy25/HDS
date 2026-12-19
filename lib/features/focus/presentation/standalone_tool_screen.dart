import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../home/presentation/widgets/hds_dark_theme.dart';
import '../../auth/presentation/feature_permissions.dart';
import '../../habits/presentation/widgets/habit_time_panel.dart';
import '../data/focus_lock_platform.dart';
import '../data/standalone_session_repository.dart';
import '../domain/standalone_session.dart';
import 'focus_lock_settings.dart';

class StandaloneToolScreen extends ConsumerStatefulWidget {
  const StandaloneToolScreen({super.key, required this.appLock});
  final bool appLock;
  @override
  ConsumerState<StandaloneToolScreen> createState() =>
      _StandaloneToolScreenState();
}

class _StandaloneToolScreenState extends ConsumerState<StandaloneToolScreen>
    with WidgetsBindingObserver {
  late final FocusLockPlatform _platform = ref.read(focusLockPlatformProvider);
  late int _start = TimeOfDay.now().hour * 60 + TimeOfDay.now().minute;
  late int _end = (_start + 60) % 1440;
  bool _scheduled = true;
  bool _busy = false;
  bool _loading = true;
  StandaloneSession? _lock;
  String? _error;
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.appLock) unawaited(_loadLock());
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted &&
          (widget.appLock
              ? _lock != null
              : ref.read(standaloneFocusProvider).asData?.value != null)) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.appLock) {
      unawaited(_loadLock());
    }
  }

  Future<void> _loadLock() async {
    try {
      final values = await _platform.standaloneLock();
      if (!mounted) return;
      setState(() {
        _lock = StandaloneSession.fromEpoch(
          (values['start'] as int?) ?? 0,
          (values['end'] as int?) ?? 0,
        );
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Unable to read App Lock.';
        });
      }
    }
  }

  Future<void> _pick() async {
    final picked = await showLinkedTime(
      context,
      _start,
      (_end - _start) % 1440,
      overnight: true,
    );
    if (!mounted || picked == null) {
      return;
    }
    setState(() {
      _start = picked.$1;
      _end = (_start + picked.$2) % 1440;
    });
  }

  Future<void> _save(StandaloneSession? session) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (widget.appLock) {
        if (session != null) {
          final ready = await requestAppLockAccess(context, _platform);
          if (!mounted) return;
          final problem = await _platform.readinessProblem();
          if (!ready || problem != null) {
            if (mounted) {
              setState(
                () => _error = problem ?? 'Enable App Lock permission first.',
              );
            }
            return;
          }
        }
        await _platform.saveStandaloneLock(
          session?.start.millisecondsSinceEpoch ?? 0,
          session?.end?.millisecondsSinceEpoch ?? 0,
        );
        if (mounted) setState(() => _lock = session);
      } else {
        await ref.read(standaloneFocusRepositoryProvider).save(session);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Unable to save session. Check permissions and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _begin() async {
    try {
      final now = DateTime.now();
      await _save(
        _scheduled
            ? StandaloneSession.scheduled(now, _start, _end)
            : StandaloneSession(now, null),
      );
    } on ArgumentError {
      setState(() => _error = 'Choose different start and end times.');
    }
  }

  String _hour(int m) =>
      '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final value = widget.appLock ? null : ref.watch(standaloneFocusProvider);
    final session = widget.appLock ? _lock : value?.asData?.value;
    final now = DateTime.now();
    final loading = widget.appLock ? _loading : value?.isLoading == true;
    final title = widget.appLock ? 'App Lock' : 'Focus Timer';
    final motion = homeReducedMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 220);
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(22),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [hdsSelected, homeGlass],
                      ),
                    ),
                    child: Column(
                      children: [
                        Icon(
                          widget.appLock
                              ? Icons.lock_outline
                              : Icons.timer_outlined,
                          color: homeHighlight,
                          size: 40,
                        ),
                        const SizedBox(height: 12),
                        if (session != null && !session.finishedAt(now)) ...[
                          Text(
                            session.pendingAt(now)
                                ? 'Starts in'
                                : session.end == null
                                ? 'Elapsed time'
                                : 'Time remaining',
                            style: const TextStyle(color: hdsMuted),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              StandaloneSession.format(session.displayAt(now)),
                              style: const TextStyle(
                                fontSize: 48,
                                fontWeight: FontWeight.w800,
                                color: homeHighlight,
                              ),
                            ),
                          ),
                          Text(
                            session.end == null
                                ? 'Until manually stopped'
                                : '${session.start.day}/${session.start.month} · ${_hour(session.start.hour * 60 + session.start.minute)} – ${_hour(session.end!.hour * 60 + session.end!.minute)}',
                            textAlign: TextAlign.center,
                          ),
                        ] else ...[
                          Text(
                            title,
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          Text(
                            session?.finishedAt(now) == true
                                ? 'Session ended'
                                : 'Choose how this session runs.',
                            style: const TextStyle(color: hdsMuted),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  if (loading)
                    const Center(child: CircularProgressIndicator())
                  else if (value?.hasError == true)
                    const Text('Unable to load the local timer.')
                  else if (session != null && !session.finishedAt(now))
                    FilledButton.icon(
                      onPressed: _busy ? null : () => _save(null),
                      icon: const Icon(Icons.stop_rounded),
                      label: Text(
                        session.pendingAt(now)
                            ? 'Cancel schedule'
                            : 'Stop session',
                      ),
                    )
                  else ...[
                    for (final choice in [true, false])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: _busy
                                ? null
                                : () => setState(() => _scheduled = choice),
                            child: AnimatedContainer(
                              duration: motion,
                              curve: Curves.easeInOutCubic,
                              padding: const EdgeInsets.all(15),
                              decoration: BoxDecoration(
                                color: _scheduled == choice
                                    ? hdsSelected
                                    : homeGlass,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: _scheduled == choice
                                      ? homeOrange
                                      : hdsLine,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    choice
                                        ? Icons.schedule
                                        : Icons.all_inclusive,
                                    color: homeHighlight,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          choice
                                              ? 'Scheduled'
                                              : 'Until manually stopped',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        Text(
                                          choice
                                              ? 'Set start and end time'
                                              : 'No fixed end time',
                                          style: const TextStyle(
                                            color: hdsMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Icon(
                                    _scheduled == choice
                                        ? Icons.check_circle
                                        : Icons.radio_button_unchecked,
                                    color: homeHighlight,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (_scheduled) ...[
                      Card(
                        color: homeGlass,
                        child: ListTile(
                          onTap: _pick,
                          title: Text(
                            '${_hour(_start)} – ${_hour(_end)}',
                            style: const TextStyle(
                              color: hdsInk,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          subtitle: Text(
                            '${(_end - _start) % 1440} min${_end <= _start ? " · next day" : ""}',
                          ),
                          trailing: const Icon(
                            Icons.schedule,
                            color: homeHighlight,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'One-time schedule. A passed start time is scheduled for tomorrow.',
                        style: TextStyle(color: hdsMuted),
                      ),
                    ],
                    const SizedBox(height: 16),
                    if (widget.appLock) ...[
                      OutlinedButton.icon(
                        onPressed: _busy
                            ? null
                            : () => showFocusLockSettings(context),
                        icon: const Icon(Icons.apps),
                        label: const Text('Choose apps & permissions'),
                      ),
                      const SizedBox(height: 8),
                    ],
                    FilledButton(
                      onPressed: _busy || (_scheduled && _start == _end)
                          ? null
                          : _begin,
                      child: Text(
                        _scheduled ? 'Save Schedule' : 'Start Session',
                      ),
                    ),
                  ],
                  if (_busy) const LinearProgressIndicator(),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
