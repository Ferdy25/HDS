import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/focus_session_providers.dart';
import 'focus_garden.dart';
import '../data/focus_lock_platform.dart';
import '../domain/focus_session.dart';
import '../../accountability/domain/accountability.dart';
import '../../home/presentation/widgets/hds_dark_theme.dart'
    show
        hdsDarkTheme,
        homeBreakTheme,
        homeBackground,
        homeGlass,
        homeOrange,
        homeHighlight,
        hdsInk,
        hdsMuted;

class FocusSessionHost extends ConsumerStatefulWidget {
  final Widget child;
  const FocusSessionHost({super.key, required this.child});

  /// Reopen the existing timer from Home, without starting a second session.
  /// A newly persisted session is still opened by the existing host logic.
  static void openExisting(BuildContext context, String id) {
    final host = context.findAncestorStateOfType<_FocusSessionHostState>();
    if (host == null || !host.mounted) return;
    host._openFromHabit(id);
  }

  @override
  ConsumerState<FocusSessionHost> createState() => _FocusSessionHostState();
}

class _FocusSessionHostState extends ConsumerState<FocusSessionHost>
    with WidgetsBindingObserver {
  late final FocusLockPlatform _platform;
  static const primary = homeOrange;
  String _audioMode = 'None';
  String? _audioKey;
  bool _muted = false;
  Timer? _timer;
  String? _sessionId;
  bool _expanded = true;
  void _openFromHabit(String id) {
    if (ref.read(activeFocusSessionProvider).asData?.value?.id == id &&
        !_expanded) {
      setState(() => _expanded = true);
    }
  }

  FocusLook? _finale;
  String? _celebrated;
  void _dismissFinale() {
    if (_finale == null || !mounted) return;
    setState(() => _finale = null);
    if (_foreground) unawaited(_offerNext());
  }

  bool _stopDialog = false;
  List<int> _breaks = [];
  DateTime? _stoppedAt;
  bool _readingNative = false;
  bool _busy = false;
  String? _error;
  bool _needsBannerAccess = false;
  Future<void> _checkBanner() async {
    if (!FocusLockPlatform.supported) return;
    try {
      final ready = await _platform.bannerReady();
      if (mounted && _needsBannerAccess == ready) {
        setState(() => _needsBannerAccess = !ready);
      }
    } catch (_) {
      /* Older native builds keep their existing banner. */
    }
  }

  Future<void> _allowBanner() async {
    try {
      await _platform.openBannerSettings();
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'In Android Settings, allow HDS to display over other apps.',
        );
      }
    }
  }

  String? _bannerKey;
  bool _nativeAudioMissing = false;
  bool _nativeBannerMissing = false;
  AccountabilityTarget? _pendingSmallStep;
  bool _offeringNext = false;
  bool _foreground = true;
  late final GardenProgress _garden = ref.read(habitGardenProvider);
  @override
  void initState() {
    super.initState();
    _platform = ref.read(focusLockPlatformProvider);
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
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _garden.leave();
    }
    if (_foreground && mounted) {
      _bannerKey = null;
      unawaited(_checkBanner());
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
      final request = await _platform.takeBreakRequest();
      if (!mounted ||
          request == null ||
          session.highPriority ||
          request['sessionId'] != session.id ||
          request['at'] is! int) {
        return;
      }
      final at = DateTime.fromMillisecondsSinceEpoch(request['at'] as int);
      if (at.isBefore(session.startedAt) ||
          at.isAfter(DateTime.now()) ||
          DateTime.now().difference(at).inMinutes >= 7) {
        return;
      }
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
    if (ref.read(activeFocusSessionProvider).hasValue) {
      unawaited(_syncBanner(session));
    }
    if (session == null) {
      await _syncAudio(null);
      if (_foreground) unawaited(_offerNext());
      return;
    }
    unawaited(_syncAudio(session));
    if (_foreground) {
      setState(() {});
    }
    if (!_stopDialog && !_busy) unawaited(_readBreakRequest());
    if (session.isExpiredAt(DateTime.now()) && !_busy) {
      final vm = ref.read(focusSessionViewModelProvider);
      final look = _garden.look;
      final key = '${session.id}/${session.startedAt.microsecondsSinceEpoch}';
      final visible = _expanded;
      await _run(() async {
        final result = await vm.complete(session);
        if (result == null &&
            mounted &&
            _foreground &&
            visible &&
            _celebrated != key &&
            look != FocusLook.timer) {
          _celebrated = key;
          setState(() => _finale = look);
        }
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
      if (await _platform.takeBannerOpen() && mounted) {
        setState(() => _expanded = true);
      }
    } catch (_) {}
  }

  Future<void> _syncBanner(FocusSession? session) async {
    if (!FocusLockPlatform.supported || _nativeBannerMissing) return;
    final active = session != null && !session.isExpiredAt(DateTime.now())
        ? session
        : null;
    final deadline = active?.endsAt.millisecondsSinceEpoch ?? 0;
    final breakUntil = active?.breakUntil?.millisecondsSinceEpoch ?? 0;
    final key = '${active?.id}:${active?.title}:$deadline:$breakUntil';
    if (_bannerKey == key) return;
    _bannerKey = key;
    try {
      await _platform.syncBanner(active?.title ?? '', deadline, breakUntil);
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
    if (_finale != null ||
        target == null ||
        !_foreground ||
        !mounted ||
        _offeringNext ||
        _busy) {
      return;
    }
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
      if (result != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(result)));
      } else {
        setState(() => _expanded = true);
      }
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
      if (mounted) {
        setState(() => _error = 'Unable to save session. Try again.');
      }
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
          session.isExpiredAt(DateTime.now())) {
        return;
      }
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
        session.isExpiredAt(DateTime.now())) {
      return;
    }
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
      backgroundColor: homeGlass,
      builder: (c) => Theme(
        data: hdsDarkTheme(c),
        child: SafeArea(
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
              for (final mode in [
                'None',
                'Rain',
                'Brown Noise',
                'Focus Ambient',
              ])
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
      await _platform.audio(mode, deadline: deadline);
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
      final platform = _platform;
      final selected = await platform.selected();
      final apps = await platform.apps();
      if (!mounted || _sessionId != session.id) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: homeGlass,
        builder: (c) => Theme(
          data: hdsDarkTheme(c),
          child: SafeArea(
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
                      builder: (_, _) => _banner(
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
                                          errorBuilder: (_, _, _) =>
                                              const Icon(Icons.apps, size: 44),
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
        ),
      );
    } catch (e) {
      if (mounted) setState(() => _error = 'Unable to load installed apps.');
    }
  }

  Widget _banner(FocusSession session, DateTime now, {VoidCallback? onTap}) =>
      FocusSessionIsland(
        title: session.title,
        onBreak: session.isOnBreakAt(now),
        time: _format(
          session.isOnBreakAt(now)
              ? session.breakRemainingAt(now)
              : session.remainingAt(now),
        ),
        allowCollapse: false,
        onOpen: onTap ?? () => setState(() => _expanded = true),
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
        color: main ? primary : homeGlass,
        shape: const CircleBorder(),
        elevation: 0,
        child: IconButton(
          tooltip: label,
          onPressed: callback,
          iconSize: main ? 32 : 24,
          padding: EdgeInsets.all(main ? 20 : 14),
          icon: Icon(icon, color: main ? homeBackground : homeHighlight),
        ),
      ),
      const SizedBox(height: 6),
      Text(label, style: const TextStyle(fontSize: 11)),
    ],
  );
  Widget _fullScreen(FocusSession session, DateTime now) {
    final onBreak = session.isOnBreakAt(now),
        expired = session.isExpiredAt(now);
    final data = session.target.snapshot;
    final duration =
        data['sessionDurationMinutes'] ??
        data['smallStepMinutes'] ??
        data['duration'];
    final timed = duration is int && duration > 0;
    final dark = hdsDarkTheme(context);
    final mode = onBreak
        ? 'Break Mode'
        : data['smallStepMinutes'] != null
        ? 'Small Step'
        : 'Focus Mode';
    final display = _format(
      onBreak ? session.breakRemainingAt(now) : session.remainingAt(now),
    );
    final art = timed && _garden.look != FocusLook.timer;
    void select(FocusLook look) => setState(() => _garden.look = look);
    Widget controls() => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (art && onBreak)
          Text('Focus remaining: ${_format(session.remainingAt(now))}'),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _control(
              _muted ? Icons.volume_off : Icons.volume_up,
              _muted ? 'Unmute' : 'Mute',
              () => _toggleAudio(session),
            ),
            _control(
              session.highPriority ? Icons.stop_rounded : Icons.pause_rounded,
              onBreak
                  ? 'End break'
                  : session.highPriority
                  ? 'Stop'
                  : 'Options',
              _busy || expired ? null : () => _askStop(session),
              main: true,
            ),
            _control(Icons.music_note, 'Music', () => _audioSelect(session)),
          ],
        ),
        if (_needsBannerAccess && !expired)
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: art ? Colors.white : homeHighlight,
            ),
            icon: const Icon(Icons.picture_in_picture_alt_outlined),
            onPressed: _allowBanner,
            label: const Text('Show HDS over other apps'),
          ),
        if (session.target.snapshot['appLockEnabled'] == true)
          TextButton.icon(
            style: art
                ? TextButton.styleFrom(foregroundColor: Colors.white)
                : null,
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
      ],
    );
    if (art) {
      return Theme(
        data: dark,
        child: FocusLandscape(
          look: _garden.look,
          level: _garden.look == FocusLook.ship
              ? session.progressAt(now)
              : _garden.level,
          lost: _garden.lost,
          title: '${session.title}  ·  $mode',
          time: display,
          paused: onBreak || !_foreground,
          onSelect: select,
          onExit: () => setState(() => _expanded = false),
          controls: controls(),
        ),
      );
    }
    return Theme(
      data: hdsDarkTheme(context),
      child: Material(
        color: homeBackground,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, c) {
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
                                    color: hdsInk,
                                  ),
                                ),
                                Text(
                                  expired
                                      ? 'Saving completion...'
                                      : onBreak
                                      ? 'Focus resumes automatically.'
                                      : 'Stay focused on your habit.',
                                  style: const TextStyle(color: hdsMuted),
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
                      if (timed)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: GardenChoice(
                            selected: _garden.look,
                            onChanged: select,
                          ),
                        ),
                      const SizedBox(height: 24),
                      FocusDial(
                        title: session.title,
                        time: display,
                        mode: mode,
                        onBreak: onBreak,
                        remaining: onBreak
                            ? session.breakRemainingAt(now).inMilliseconds /
                                  session.breakDurationMs
                            : 1 - session.progressAt(now),
                      ),
                      if (onBreak)
                        Text(
                          'Focus remaining: ${_format(session.remainingAt(now))}',
                          textAlign: TextAlign.center,
                        ),
                      const SizedBox(height: 24),
                      controls(),
                      const SizedBox(height: 16),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(activeFocusSessionProvider).asData?.value;
    if (session != null) {
      final progress = session.progressAt(DateTime.now());
      _garden.bind(
        '${session.id}/${session.startedAt.microsecondsSinceEpoch}',
        progress,
      );
      _garden.update(
        progress,
        present: _foreground && (_expanded || session.id != _sessionId),
      );
    }
    if (session?.id != _sessionId) {
      if (session != null) _finale = null;
      _sessionId = session?.id;
      _audioMode = 'None';
      _muted = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _sessionId == session?.id) {
          if (session != null) unawaited(_checkBanner());
          if (ref.read(activeFocusSessionProvider).hasValue) {
            unawaited(_syncBanner(session));
          }
          unawaited(_syncAudio(session));
        }
      });
      _expanded = true;
      _stopDialog = false;
      _error = null;
    }
    final now = DateTime.now();
    return ColoredBox(
      color: const Color(0xFFFFFFFF),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Floating sibling: the underlying screen always keeps its size.
          widget.child,
          if (session != null && !_expanded && !session.isExpiredAt(now))
            Positioned(
              top: MediaQuery.paddingOf(context).top + 2,
              left: 10,
              right: 10,
              child: FocusSessionIsland(
                key: ValueKey(session.id),
                title: session.title,
                time: _format(
                  session.isOnBreakAt(now)
                      ? session.breakRemainingAt(now)
                      : session.remainingAt(now),
                ),
                onBreak: session.isOnBreakAt(now),
                onOpen: () => setState(() => _expanded = true),
              ),
            ),
          if (session != null && _expanded)
            Positioned.fill(child: _fullScreen(session, now)),
          if (_finale != null && session == null)
            Positioned.fill(
              child: FocusFinale(look: _finale!, onDone: _dismissFinale),
            ),
          if (session != null && _stopDialog && !session.isExpiredAt(now)) ...[
            Positioned.fill(
              child: ModalBarrier(
                dismissible: true,
                onDismiss: () => setState(() => _stopDialog = false),
                color: Colors.black54,
              ),
            ),
            Center(
              child: Theme(
                data: homeBreakTheme(context),
                child: AlertDialog(
                  elevation: 0,
                  surfaceTintColor: Colors.transparent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24),
                  ),
                  title: Text(
                    session.isOnBreakAt(now)
                        ? 'End break early?'
                        : 'Stop focus session?',
                  ),
                  content: Text(
                    session.isOnBreakAt(now)
                        ? 'Resume remaining focus time now, continue the break, or end the session.'
                        : session.highPriority
                        ? 'High priority cannot take breaks or reschedule. Ending now will mark this habit as failed.'
                        : _breaks.isNotEmpty
                        ? 'Choose a break that fits before your next habit. The remaining focus time will resume automatically.'
                        : (session.target.snapshot['creditedMinutes'] as int? ??
                                  0) >
                              0
                        ? 'No break fits. End the remaining session without losing completed Small Steps.'
                        : 'No break fits. Reschedule or mark this habit as failed.',
                  ),
                  scrollable: true,
                  insetPadding: const EdgeInsets.all(16),
                  backgroundColor: homeGlass,
                  actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  actions: [
                    SizedBox(
                      width: double.infinity,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if (session.isOnBreakAt(now))
                                FilledButton(
                                  onPressed: () {
                                    final vm = ref.read(
                                      focusSessionViewModelProvider,
                                    );
                                    unawaited(_run(() => vm.resume(session)));
                                  },
                                  child: const Text('Resume Focus'),
                                ),
                              if (!session.highPriority &&
                                  !session.isOnBreakAt(now)) ...[
                                for (final minutes in [1, 5, 7])
                                  if (_breaks.isNotEmpty)
                                    FilledButton.tonal(
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(62, 46),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                        ),
                                        backgroundColor: const Color(
                                          0xffd9eba1,
                                        ),
                                        foregroundColor: const Color(
                                          0xff20351f,
                                        ),
                                      ),
                                      onPressed:
                                          _breaks.contains(minutes) &&
                                              _stoppedAt != null &&
                                              _stoppedAt!
                                                  .add(
                                                    Duration(minutes: minutes),
                                                  )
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
                                if ((session.target.snapshot['creditedMinutes']
                                                as int? ??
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
                            ],
                          ),
                          TextButton(
                            onPressed: () {
                              final vm = ref.read(
                                focusSessionViewModelProvider,
                              );
                              unawaited(_run(() => vm.stop(session)));
                            },
                            child: Text(
                              (session.target.snapshot['creditedMinutes']
                                              as int? ??
                                          0) >
                                      0
                                  ? 'End remaining session'
                                  : 'Fail Habit',
                              style: const TextStyle(color: Colors.red),
                            ),
                          ),
                          const SizedBox(height: 8),
                          TextButton(
                            onPressed: () =>
                                setState(() => _stopDialog = false),
                            child: Text(
                              session.isOnBreakAt(now)
                                  ? 'Continue Break'
                                  : 'Cancel',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A presentation-only island; the session clock remains in the host.
class FocusSessionIsland extends StatefulWidget {
  const FocusSessionIsland({
    super.key,
    required this.title,
    required this.time,
    required this.onBreak,
    required this.onOpen,
    this.allowCollapse = true,
  });
  final String title;
  final String time;
  final bool onBreak;
  final VoidCallback onOpen;
  final bool allowCollapse;
  @override
  State<FocusSessionIsland> createState() => _FocusSessionIslandState();
}

class _FocusSessionIslandState extends State<FocusSessionIsland> {
  bool _collapsed = false;
  double _drag = 0;
  void _setCollapsed(bool value) {
    if (widget.allowCollapse && _collapsed != value) {
      setState(() => _collapsed = value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final motion = MediaQuery.of(context).disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 280);
    const ink = Color(0xFFFFAE55);
    final label = widget.onBreak ? 'Break · ${widget.title}' : widget.title;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final expandedWidth = width.clamp(0.0, 272.0).toDouble();
        final collapsedWidth = width.clamp(0.0, 118.0).toDouble();
        return AnimatedAlign(
          alignment: _collapsed ? Alignment.topRight : Alignment.topCenter,
          heightFactor: 1,
          duration: motion,
          curve: Curves.easeInOutCubic,
          child: AnimatedSize(
            duration: motion,
            curve: Curves.easeInOutCubic,
            alignment: Alignment.topCenter,
            child: Padding(
              // Keep the Home notification/calendar column accessible.
              padding: EdgeInsets.only(
                right: _collapsed && width >= 240 ? 50 : 0,
              ),
              child: Semantics(
                button: true,
                label: _collapsed
                    ? 'Focus timer ${widget.time}, expand'
                    : 'Focus session, $label, ${widget.time}',
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _collapsed
                      ? () => _setCollapsed(false)
                      : widget.onOpen,
                  onLongPress: widget.allowCollapse
                      ? () => _setCollapsed(!_collapsed)
                      : null,
                  onVerticalDragStart: widget.allowCollapse
                      ? (_) => _drag = 0
                      : null,
                  onVerticalDragUpdate: widget.allowCollapse
                      ? (d) => _drag += d.delta.dy
                      : null,
                  onVerticalDragCancel: widget.allowCollapse
                      ? () => _drag = 0
                      : null,
                  onVerticalDragEnd: widget.allowCollapse
                      ? (d) {
                          final velocity = d.primaryVelocity ?? 0;
                          final distance = _drag;
                          _drag = 0;
                          final direction = distance.abs() >= 16
                              ? distance
                              : velocity.abs() >= 180
                              ? velocity
                              : 0.0;
                          if (direction < 0) {
                            _setCollapsed(true);
                          } else if (direction > 0) {
                            _setCollapsed(false);
                          }
                        }
                      : null,
                  child: Material(
                    color: Colors.transparent,
                    child: _collapsed
                        ? SizedBox(
                            key: const ValueKey('focus-island-collapsed'),
                            width: collapsedWidth,
                            height: 48,
                            child: Center(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: const Color(0xFF202124),
                                  borderRadius: BorderRadius.circular(15),
                                  border: Border.all(
                                    color: const Color(0xFF505052),
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      widget.time,
                                      style: const TextStyle(
                                        color: ink,
                                        fontWeight: FontWeight.w800,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          )
                        : Container(
                            key: const ValueKey('focus-island-expanded'),
                            width: expandedWidth,
                            padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Color(0xFF303033), Color(0xFF1D1E20)],
                              ),
                              borderRadius: BorderRadius.circular(19),
                              border: Border.all(
                                color: const Color(0xFF555052),
                              ),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF493526),
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: Icon(
                                    widget.onBreak
                                        ? Icons.coffee_outlined
                                        : Icons.timer_outlined,
                                    color: ink,
                                    size: 21,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0xFFECECEC),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          widget.time,
                                          maxLines: 1,
                                          style: const TextStyle(
                                            color: ink,
                                            fontSize: 21,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                      if (widget.allowCollapse)
                                        Container(
                                          margin: const EdgeInsets.only(top: 3),
                                          width: 24,
                                          height: 2,
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF77777A),
                                            borderRadius: BorderRadius.circular(
                                              3,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Return to Focus Session',
                                  onPressed: widget.onOpen,
                                  icon: const Icon(
                                    Icons.open_in_full,
                                    color: ink,
                                    size: 18,
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
