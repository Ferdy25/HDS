import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/focus_session_providers.dart';
import '../data/focus_lock_platform.dart';
import '../domain/focus_session.dart';
import '../../accountability/domain/accountability.dart';

class FocusSessionHost extends ConsumerStatefulWidget {
  final Widget child;
  const FocusSessionHost({super.key, required this.child});
  @override
  ConsumerState<FocusSessionHost> createState() => _FocusSessionHostState();
}

class _FocusSessionHostState extends ConsumerState<FocusSessionHost>
    with WidgetsBindingObserver {
  static const primary = Color(0xFFF68B13);
  String _audioMode = 'None';
  String? _audioKey;
  bool _muted = false;
  Timer? _timer;
  String? _sessionId;
  bool _expanded = true;
  bool _stopDialog = false;
  List<int> _breaks = [];
  DateTime? _stoppedAt;
  bool _readingNative = false;
  bool _busy = false;
  String? _error;
  String? _bannerKey;
  bool _nativeAudioMissing = false;
  bool _nativeBannerMissing = false;
  AccountabilityTarget? _pendingSmallStep;
  bool _offeringNext = false;
  bool _foreground = true;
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
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground && mounted) {
      unawaited(_tick());
      unawaited(_readBreakRequest());
      unawaited(_offerNext());
      unawaited(_readBannerOpen());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_syncAudio(null));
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
    unawaited(_syncBanner(session));
    if (session == null) {
      await _syncAudio(null);
      if (_foreground) unawaited(_offerNext());
      return;
    }
    unawaited(_syncAudio(session));
    setState(() {});
    if (!_stopDialog && !_busy) unawaited(_readBreakRequest());
    if (session.isExpiredAt(DateTime.now()) && !_busy) {
      final vm = ref.read(focusSessionViewModelProvider);
      await _run(() async {
        final result = await vm.complete(session);
        if (result == null &&
            !session.highPriority &&
            (session.target.snapshot['smallStepMinutes'] != null ||
                (session.target.snapshot['creditedMinutes'] as int? ?? 0) >
                    0)) {
          _pendingSmallStep = session.target;
        }
        return result;
      });
      if (_foreground) unawaited(_offerNext());
    }
  }

  Future<void> _readBannerOpen() async {
    try {
      if (await FocusLockPlatform().takeBannerOpen() && mounted)
        setState(() => _expanded = true);
    } catch (_) {}
  }

  Future<void> _syncBanner(FocusSession? session) async {
    if (!FocusLockPlatform.supported || _nativeBannerMissing) return;
    final active = session != null && !session.isExpiredAt(DateTime.now())
        ? session
        : null;
    final deadline = active?.endsAt.millisecondsSinceEpoch ?? 0;
    final breakUntil = active?.breakUntil?.millisecondsSinceEpoch ?? 0;
    final key = '${active?.id}:$deadline:$breakUntil';
    if (_bannerKey == key) return;
    _bannerKey = key;
    try {
      await FocusLockPlatform().syncBanner(
        active?.title ?? '',
        deadline,
        breakUntil,
      );
    } on MissingPluginException catch (e) {
      _nativeBannerMissing = true;
      debugPrint(
        'Native banner unavailable; full Android rebuild required: $e',
      );
    } catch (_) {
      _bannerKey = null;
    }
  }

  Future<void> _offerNext() async {
    final target = _pendingSmallStep;
    if (target == null || !_foreground || !mounted || _offeringNext || _busy)
      return;
    _offeringNext = true;
    try {
      final vm = ref.read(focusSessionViewModelProvider);
      final progress = await vm.readProgress(target.occurrenceId);
      final actual = progress['actualDurationMinutes'] as int? ?? 0;
      final original = progress['originalDurationMinutes'] as int? ?? 0;
      final remaining = original - actual;
      if (!mounted || !_foreground) return;
      _pendingSmallStep = null;
      if (remaining <= 0 || actual <= 0) return;
      final canContinue = AccountabilityPolicy.sameDay(
        target.date,
        DateTime.now(),
      );
      final choice = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Small step completed!'),
          content: Text(
            '$actual of $original minutes done. Your habit is Done. Continue if you want to complete the original target.',
          ),
          actions: [
            if (canContinue)
              FilledButton(
                onPressed: () => Navigator.pop(c, 'full'),
                child: Text('Continue $remaining minutes'),
              ),
            if (canContinue && remaining >= 5)
              OutlinedButton(
                onPressed: () => Navigator.pop(c, 'five'),
                child: const Text('Add 5 minutes'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(c, 'done'),
              child: const Text('Done for now'),
            ),
          ],
        ),
      );
      if (!mounted || choice == null || choice == 'done') return;
      final result = choice == 'full'
          ? await vm.continueRemaining(target)
          : await vm.startSmallStep(target, 5);
      if (!mounted) return;
      if (result != null)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(result)));
      else
        setState(() => _expanded = true);
    } catch (e) {
      debugPrint('Small Step continuation: $e');
    } finally {
      _offeringNext = false;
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

  Future<void> _audioSelect(FocusSession session) async {
    if (_nativeAudioMissing) {
      setState(
        () => _error = 'Native audio is unavailable. Rebuild the Android app.',
      );
      return;
    }
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const ListTile(
              title: Text(
                'Focus sounds',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text('Offline audio • no streaming'),
            ),
            for (final mode in ['None', 'Rain', 'Brown Noise', 'Focus Ambient'])
              ListTile(
                leading: Icon(
                  mode == 'None' ? Icons.music_off : Icons.music_note,
                ),
                title: Text(mode),
                trailing: _audioMode == mode
                    ? const Icon(Icons.check, color: primary)
                    : null,
                onTap: () => Navigator.pop(c, mode),
              ),
          ],
        ),
      ),
    );
    if (!mounted || picked == null || _sessionId != session.id) return;
    setState(() {
      _audioMode = picked;
      _muted = false;
    });
    await _syncAudio(session);
  }

  Future<void> _syncAudio(FocusSession? session) async {
    if (_nativeAudioMissing || !FocusLockPlatform.supported) return;
    final mode =
        session == null || _muted || session.isExpiredAt(DateTime.now())
        ? 'None'
        : _audioMode;
    final deadline = session?.endsAt.millisecondsSinceEpoch ?? 0;
    final key = '$mode:$deadline';
    if (_audioKey == key) return;
    _audioKey = key;
    try {
      await FocusLockPlatform().audio(mode, deadline: deadline);
    } on MissingPluginException catch (e) {
      _nativeAudioMissing = true;
      debugPrint('Native audio unavailable; full Android rebuild required: $e');
    } catch (e) {
      _audioKey = null;
      debugPrint('Audio: $e');
    }
  }

  Future<void> _toggleAudio(FocusSession session) async {
    setState(() => _muted = !_muted);
    await _syncAudio(session);
  }

  Future<void> _showLockedApps(FocusSession session) async {
    try {
      final platform = FocusLockPlatform();
      final selected = await platform.selected();
      final apps = await platform.apps();
      if (!mounted || _sessionId != session.id) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(c).height * .75,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: StreamBuilder<int>(
                    stream: Stream.periodic(
                      const Duration(seconds: 1),
                      (i) => i,
                    ),
                    builder: (_, __) => _banner(
                      session,
                      DateTime.now(),
                      onTap: () => Navigator.pop(c),
                    ),
                  ),
                ),
                const Text(
                  'App Lock',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text(
                    'Selected apps are locked until the focus timer ends.',
                  ),
                ),
                Expanded(
                  child: GridView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: apps.length,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 4,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 8,
                          childAspectRatio: .8,
                        ),
                    itemBuilder: (c, i) {
                      final app = apps[i];
                      final locked =
                          selected.contains(app.packageName) &&
                          !session.isOnBreakAt(DateTime.now()) &&
                          !session.isExpiredAt(DateTime.now());
                      return Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Opacity(
                                opacity: locked ? 0.55 : 1.0,
                                child: app.icon == null
                                    ? const Icon(Icons.apps, size: 44)
                                    : Image.memory(
                                        app.icon!,
                                        width: 44,
                                        height: 44,
                                      ),
                              ),
                              if (locked)
                                const Positioned(
                                  right: -5,
                                  bottom: -5,
                                  child: CircleAvatar(
                                    radius: 11,
                                    backgroundColor: primary,
                                    child: Icon(
                                      Icons.lock,
                                      size: 12,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            app.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Return to focus'),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = 'Unable to load installed apps.');
    }
  }

  Widget _banner(
    FocusSession session,
    DateTime now, {
    VoidCallback? onTap,
  }) => Material(
    color: Colors.transparent,
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap ?? () => setState(() => _expanded = true),
          child: Ink(
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFFFFAA45), Color(0xFFF47708)],
              ),
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: primary.withValues(alpha: .23),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              children: [
                const Icon(Icons.timer_outlined, color: Colors.white, size: 26),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session.isOnBreakAt(now)
                            ? 'Break · ${session.title}'
                            : session.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w500,
                          fontSize: 12,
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
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                    ],
                  ),
                ),
                const CircleAvatar(
                  radius: 15,
                  backgroundColor: Colors.white,
                  child: Icon(Icons.open_in_full, color: primary, size: 16),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
  Widget _control(
    IconData icon,
    String label,
    VoidCallback? callback, {
    bool main = false,
  }) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Material(
        color: main ? primary : Colors.white,
        shape: const CircleBorder(),
        elevation: 3,
        child: IconButton(
          tooltip: label,
          onPressed: callback,
          iconSize: main ? 32 : 24,
          padding: EdgeInsets.all(main ? 20 : 14),
          icon: Icon(
            icon,
            color: main ? Colors.white : const Color(0xFF241D37),
          ),
        ),
      ),
      const SizedBox(height: 6),
      Text(label, style: const TextStyle(fontSize: 11)),
    ],
  );
  Widget _fullScreen(FocusSession session, DateTime now) {
    final onBreak = session.isOnBreakAt(now),
        expired = session.isExpiredAt(now);
    return Material(
      color: const Color(0xFFFFF8F4),
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            final diameter = (c.maxWidth - 56).clamp(160.0, 310.0).toDouble();
            return SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: (c.maxHeight - 40)
                      .clamp(0.0, double.infinity)
                      .toDouble(),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                onBreak ? 'Break Time' : 'Focus Session',
                                style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: Color(0xFF201C35),
                                ),
                              ),
                              Text(
                                expired
                                    ? 'Saving completion...'
                                    : onBreak
                                    ? 'Focus resumes automatically.'
                                    : 'Stay focused on your habit.',
                                style: const TextStyle(color: Colors.grey),
                              ),
                            ],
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
                    Center(
                      child: SizedBox(
                        width: diameter,
                        height: diameter,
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
                                    : 1 - session.progressAt(now),
                                color: primary,
                                backgroundColor: const Color(0xFFFFE6CC),
                                strokeWidth: 9,
                                strokeCap: StrokeCap.round,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    onBreak
                                        ? Icons.coffee_outlined
                                        : Icons.spa_outlined,
                                    color: primary,
                                    size: 35,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    session.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  FittedBox(
                                    child: Text(
                                      _format(
                                        onBreak
                                            ? session.breakRemainingAt(now)
                                            : session.remainingAt(now),
                                      ),
                                      style: const TextStyle(
                                        fontSize: 56,
                                        fontWeight: FontWeight.w800,
                                        color: Color(0xFF201C35),
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFFE9D2),
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      onBreak
                                          ? 'Break Mode'
                                          : session
                                                    .target
                                                    .snapshot['smallStepMinutes'] !=
                                                null
                                          ? 'Small Step'
                                          : 'Focus Mode',
                                      style: const TextStyle(
                                        color: Color(0xFFAD590A),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (onBreak)
                      Text(
                        'Focus remaining: ${_format(session.remainingAt(now))}',
                        textAlign: TextAlign.center,
                      ),
                    const SizedBox(height: 24),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _control(
                          _muted ? Icons.volume_off : Icons.volume_up,
                          _muted ? 'Unmute' : 'Mute',
                          () => _toggleAudio(session),
                        ),
                        _control(
                          session.highPriority
                              ? Icons.stop_rounded
                              : Icons.pause_rounded,
                          session.highPriority ? 'Stop' : 'Options',
                          _busy || expired ? null : () => _askStop(session),
                          main: true,
                        ),
                        _control(
                          Icons.music_note,
                          'Music',
                          () => _audioSelect(session),
                        ),
                      ],
                    ),
                    if (session.target.snapshot['appLockEnabled'] == true)
                      TextButton.icon(
                        onPressed: () => _showLockedApps(session),
                        icon: const Icon(Icons.lock_outline),
                        label: const Text('View App Lock'),
                      ),
                    if (_busy) const LinearProgressIndicator(),
                    if (_error != null)
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.red),
                      ),
                    const SizedBox(height: 16),
                    SizedBox(
                      height: 64,
                      child: CustomPaint(
                        painter: _FocusLandscape(),
                        child: const Align(
                          alignment: Alignment.bottomCenter,
                          child: Icon(
                            Icons.spa,
                            color: Color(0xFF6E9C48),
                            size: 32,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(activeFocusSessionProvider).asData?.value;
    if (session?.id != _sessionId) {
      _sessionId = session?.id;
      _audioMode = 'None';
      _muted = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_syncAudio(session));
      });
      _expanded = true;
      _stopDialog = false;
      _error = null;
    }
    final now = DateTime.now();
    return ColoredBox(
      color: const Color(0xFFFFF8F4),
      child: Stack(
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
                      : (session.target.snapshot['creditedMinutes'] as int? ??
                                0) >
                            0
                      ? 'No break fits. End the remaining session without losing completed Small Steps.'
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
                    if ((session.target.snapshot['creditedMinutes'] as int? ??
                                0) ==
                            0 &&
                        !_breaks.any(
                          (m) =>
                              _stoppedAt != null &&
                              _stoppedAt!
                                  .add(Duration(minutes: m))
                                  .isAfter(now),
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
                    child: Text(
                      (session.target.snapshot['creditedMinutes'] as int? ??
                                  0) >
                              0
                          ? 'End remaining session'
                          : 'Fail Habit',
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FocusLandscape extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    for (final layer in [0, 1]) {
      final p = Paint()
        ..color = layer == 0
            ? const Color(0xFFFFE9CF)
            : const Color(0xFFFFD6A1);
      final y = size.height * (layer == 0 ? 0.35 : 0.68);
      final path = Path()
        ..moveTo(0, y)
        ..quadraticBezierTo(size.width * .2, y - 15, size.width * .48, y + 10)
        ..quadraticBezierTo(size.width * .76, y + 24, size.width, y - 8)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant _FocusLandscape oldDelegate) => false;
}
