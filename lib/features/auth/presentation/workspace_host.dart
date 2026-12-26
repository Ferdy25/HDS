import 'boot_logo.dart';
import '../../profile/data/profile_appearance.dart';
import '../../../core/sync/habit_live.dart';
import '../../journal/data/journal_cloud.dart';

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app.dart';
import '../../../core/database/account_workspace.dart';
import '../../../core/database/workspace_import.dart';
import '../../../core/database/workspace_key.dart';
import '../../../core/sync/habit_sync_delivery.dart';
import '../../../core/sync/habit_remote_apply.dart';
import '../../../core/sync/habit_sync_status.dart';
import '../../../core/sync/habit_sync_transport.dart';
import '../../../core/sync/sync_device_identity.dart';
import '../../../core/providers/database_providers.dart';
import '../../accountability/presentation/viewmodels/accountability_viewmodel.dart';
import '../../accountability/presentation/widgets/accountability_monitor.dart';
import '../../focus/data/focus_lock_platform.dart';
import '../../focus/presentation/app_lock_monitor.dart';
import '../../focus/presentation/focus_session_host.dart';
import '../../journal/data/creative_repository.dart';
import '../../navigation/presentation/main_navigation_screen.dart';
import '../../reminder/data/habit_reminder_service.dart';
import '../../reminder/presentation/reminder_monitor.dart';
import '../domain/server_identity.dart';
import 'active_workspace_identity.dart';
import 'server_identity_view_model.dart';
import 'startup_identity_gate.dart';
import 'permission_onboarding.dart';

/// The authentication provider lives above every workspace. The whole navigator
/// and all account feature providers are replaced on an identity transition.
class WorkspaceHost extends ConsumerStatefulWidget {
  const WorkspaceHost({super.key});
  @override
  ConsumerState<WorkspaceHost> createState() => _WorkspaceHostState();
}

class _WorkspaceHostState extends ConsumerState<WorkspaceHost>
    with WidgetsBindingObserver {
  AccountWorkspace? _active;
  AccountWorkspace? _candidate;
  String? _requested;
  bool _requestedOnce = false;
  bool _loading = true;
  bool _choice = false;
  bool _canImport = false;
  bool _resumeImport = false;
  String? _error;
  int _generation = 0;
  Future<void> _queue = Future<void>.value();
  Timer? _timer;
  Timer? _syncTimer;
  Timer? _liveTimer;
  HabitLive? _live;
  void _syncLive() {
    if (mounted && _syncForeground && !_loading) {
      unawaited(_live?.sync());
    }
  }

  ProfileCloud? _profile;
  HttpHabitSyncTransport? _profileHttp;
  Timer? _profileTimer;
  Future<void> _closeProfile() async {
    final previous = _profile;
    _profile = null;
    _profileHttp?.close();
    _profileHttp = null;
    await previous?.close();
  }

  JournalCloud? _journals;
  Future<void> _syncJournals({bool manual = false}) async {
    if (mounted && _syncForeground && !_loading) {
      _syncLive();
      await Future.wait<void>([
        if (_profile != null) _profile!.sync().then<void>((_) {}),
        if (_journals != null)
          _journals!.sync(connect: manual).then<void>((_) {}),
      ]);
    }
  }

  HabitSyncDelivery? _syncDelivery;
  bool _syncBusy = false;
  bool _syncForeground = true;
  String? _lastSyncStatus;
  final _syncUiStatus = ValueNotifier<String>('checking');
  final _syncDetails = ValueNotifier<HabitSyncDetails?>(null);
  Set<String> _pendingFocus = const <String>{};
  bool _openingSync = false;

  Future<void> _readCounts(
    AccountWorkspace workspace,
    int generation, {
    bool pulled = false,
  }) async {
    try {
      final snapshot = await workspace.db.customSelect("""
        SELECT COALESCE((SELECT cursor FROM hds_sync_checkpoint WHERE id=1),0) AS revision,
          (SELECT COUNT(*) FROM hds_habit_mutation_staging) AS outgoing,
          (SELECT COUNT(*) FROM hds_sync_inbox) AS incoming
      """).getSingle();
      if (!_current(generation)) {
        return;
      }
      final id = ref.read(serverIdentityProvider).asData?.value.account?.id;
      if (id == null || accountWorkspaceKey(id) != workspace.key) {
        return;
      }
      _syncDetails.value = HabitSyncDetails(
        account: id.length > 8 ? id.substring(id.length - 8) : id,
        pulled: pulled
            ? DateTime.now().toIso8601String().substring(11, 19)
            : _syncDetails.value?.pulled,
        revision: snapshot.read<int>('revision'),
        outgoing: snapshot.read<int>('outgoing'),
        incoming: snapshot.read<int>('incoming'),
      );
    } catch (_) {
      if (_current(generation)) {
        _syncDetails.value = null;
      }
    }
  }

  String? _countsKey;
  String? _remoteApplyIssue;
  DateTime? _deviceRegisteredAt;
  int? _keepLocalGeneration;
  int? _sharedReviewGeneration;
  // Explicit opt-in for development or signed beta builds.
  static const _syncTest = bool.fromEnvironment('HDS_SYNC_TRANSPORT_TEST');
  static const _betaSync = bool.fromEnvironment('HDS_BETA_SYNC');
  static const _syncEnabled = (kDebugMode && _syncTest) || _betaSync;

  String _lease() {
    final random = Random.secure();
    return List.generate(
      24,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!_syncEnabled) {
      _profileTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        if (mounted && _syncForeground && !_loading) _profile?.sync();
      });
    }
    _timer = Timer.periodic(const Duration(minutes: 10), (_) => _verify());
    if (_syncEnabled) {
      _liveTimer = Timer.periodic(
        const Duration(seconds: 3),
        (_) => _syncLive(),
      );
      _syncTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        _syncJournals();
        unawaited(_syncOnce());
      });
    }
  }

  Future<void> _syncOnce({bool manual = false}) async {
    if (!_syncEnabled) {
      return;
    }
    // Keep the batch stable while a conflict or consent decision is open.
    if (_openingSync ||
        _remoteApplyIssue == 'remote_review_required' ||
        _remoteApplyIssue == 'version_conflict_pending' ||
        (!manual && _syncUiStatus.value == 'remote_apply_pending')) {
      return;
    }
    if (!mounted || _syncBusy || !_syncForeground || _loading) {
      return;
    }
    final active = _active;
    if (active == null || active.key == guestWorkspaceKey) {
      return;
    }
    final generation = _generation;
    bool current() {
      if (!_current(generation) ||
          !_syncForeground ||
          !identical(_active, active)) {
        return false;
      }
      final identity = ref.read(serverIdentityProvider).asData?.value;
      final id = identity?.account?.id;
      return id != null &&
          accountWorkspaceKey(id) == active.key &&
          identity?.busy == false &&
          (identity?.status == IdentityStatus.verified ||
              identity?.status == IdentityStatus.offline);
    }

    if (!current()) {
      return;
    }
    _syncBusy = true;
    if (manual || _remoteApplyIssue == null) {
      _syncUiStatus.value = 'syncing';
    }
    try {
      final session = await ref.read(identityRepositoryProvider).read();
      if (!current() ||
          session == null ||
          session.refreshPending ||
          accountWorkspaceKey(session.account.id) != active.key) {
        return;
      }
      await active.persistence.flush();
      if (!current()) {
        return;
      }
      final delivery = _syncDelivery ??= HabitSyncDelivery(
        active.db,
        HttpHabitSyncTransport(),
      );
      var status = await delivery.run(session, isCurrent: current);
      if (manual &&
          current() &&
          (status.startsWith('acknowledged_') ||
              status.startsWith('batch_complete_'))) {
        // Confirm our own mutations on the same authenticated pull feed as the other client.
        status = await delivery.run(session, isCurrent: current);
      }
      if (current() &&
          (status == 'idle' ||
              status == 'remote_apply_pending' ||
              status.startsWith('acknowledged_') ||
              status.startsWith('batch_complete_'))) {
        await _readCounts(active, generation, pulled: true);
      }
      final transport = delivery.transport;
      final registeredAt = _deviceRegisteredAt;
      if (current() &&
          !kIsWeb &&
          transport is HttpHabitSyncTransport &&
          (status == 'idle' ||
              status == 'remote_apply_pending' ||
              status.startsWith('acknowledged_') ||
              status.startsWith('batch_complete_')) &&
          (registeredAt == null ||
              DateTime.now().difference(registeredAt) >=
                  const Duration(minutes: 10))) {
        try {
          final id = await SyncDeviceIdentity.read();
          if (!current()) {
            return;
          }
          final response = await transport.registerDevice(
            session.accessToken,
            id,
          );
          if (current() &&
              response.status == 200 &&
              response.body['registered'] == true) {
            _deviceRegisteredAt = DateTime.now();
            debugPrint('[HDS-SYNC] device_registered');
          }
        } catch (_) {
          // Registry failure must not discard or block local habits.
        }
      }
      if (!current()) {
        return;
      }
      if (current()) {
        _syncUiStatus.value = status == 'remote_apply_pending'
            ? _remoteApplyIssue ?? status
            : status;
        if (status != _lastSyncStatus) {
          debugPrint('[HDS-SYNC] $status');
          _lastSyncStatus = status;
        }
        if (manual &&
            status == 'remote_apply_pending' &&
            _remoteApplyIssue == null) {
          final live = await active.db
              .customSelect(
                "SELECT 1 FROM habit_occurrences WHERE status IN ('inProgress','recovery') AND COALESCE(snapshot_json,'') NOT LIKE '%\"remoteView\":true%' LIMIT 1",
              )
              .get();
          if (current() && live.isEmpty) {
            _schedule(active.key);
          } else if (current()) {
            _syncUiStatus.value = 'session_running';
          }
        }
        if (status == 'authentication_required') {
          _verify();
        }
      }
    } catch (_) {
      if (current()) {
        _syncUiStatus.value = 'local_write_pending';
      }
      if (current() && _lastSyncStatus != 'local_write_pending') {
        debugPrint('[HDS-SYNC] local_write_pending');
        _lastSyncStatus = 'local_write_pending';
      }
    } finally {
      _syncBusy = false;
      if (current() && _syncUiStatus.value == 'syncing') {
        _syncUiStatus.value = 'authentication_required';
      }
    }
  }

  Future<void> _reopenForSync(
    AccountWorkspace active, {
    bool keepLocal = false,
    bool approveSharedExecution = false,
    bool Function()? stillSafe,
  }) async {
    if (!mounted ||
        _loading ||
        _syncBusy ||
        _openingSync ||
        !identical(_active, active)) {
      return;
    }
    final generation = _generation;
    _openingSync = true;
    try {
      await active.persistence.flush();
      final rows = await active.db
          .customSelect(
            "SELECT 1 FROM habit_occurrences WHERE status IN ('inProgress','recovery') AND COALESCE(snapshot_json,'') NOT LIKE '%\"remoteView\":true%' LIMIT 1",
          )
          .get();
      if (!_current(generation) ||
          _loading ||
          !identical(_active, active) ||
          !(stillSafe?.call() ?? true)) {
        return;
      }
      if (rows.isNotEmpty) {
        _remoteApplyIssue = null;
        _syncUiStatus.value = 'session_running';
        return;
      }
      _schedule(
        active.key,
        keepLocal: keepLocal,
        approveSharedExecution: approveSharedExecution,
      );
    } catch (_) {
      if (_current(generation) && identical(_active, active)) {
        _syncUiStatus.value = 'local_write_pending';
      }
    } finally {
      _openingSync = false;
    }
  }

  void _verify() {
    if (!mounted || _active == null) return;
    final current = ref.read(serverIdentityProvider).asData?.value;
    if (current?.account != null &&
        current?.status != IdentityStatus.reauthenticationRequired &&
        current?.busy == false) {
      unawaited(ref.read(serverIdentityProvider.notifier).verify());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _syncForeground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      _verify();
      _syncJournals();
      unawaited(_syncOnce());
    }
  }

  bool _current(int generation) => mounted && generation == _generation;

  void _schedule(
    String? key, {
    bool keepLocal = false,
    bool approveSharedExecution = false,
  }) {
    _requestedOnce = true;
    _requested = key;
    final generation = ++_generation;
    _keepLocalGeneration = keepLocal ? generation : null;
    _sharedReviewGeneration = approveSharedExecution ? generation : null;
    // build immediately hides the old Navigator; close after it is unmounted.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_current(generation)) return;
      setState(() {
        _loading = true;
        _choice = false;
        _error = null;
      });
      _queue = _queue.then((_) => _switch(key, generation));
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _switch(String? key, int generation) async {
    if (!_current(generation)) {
      return;
    }
    final fromGuest = _active?.key == guestWorkspaceKey;
    try {
      await _closeOld();
      if (!_current(generation)) return;
      if (key == null) {
        setState(() => _loading = false);
        return;
      }
      final candidate = await AccountWorkspace.open(key, _lease());
      if (!_current(generation)) {
        await candidate.close();
        return;
      }
      _candidate = candidate;
      if (key != guestWorkspaceKey) {
        final decision = await WorkspaceImport.decision(candidate.db);
        if (!_current(generation)) {
          return;
        }
        if (decision == WorkspaceImport.imported) {
          _resumeImport = true;
          await _finishChoice(true, generation);
          return;
        }
        if (decision == null) {
          final hasData = await WorkspaceImport.hasData(candidate.db);
          if (!_current(generation)) {
            return;
          }
          // Only a real Guest -> account transition can offer a copy.
          final canCopy =
              fromGuest &&
              !hasData &&
              await _cloudHabitHistoryEmpty(candidate.key, generation);
          if (!_current(generation)) {
            return;
          }
          if (canCopy) {
            setState(() {
              _canImport = true;
              _resumeImport = false;
              _choice = true;
              _loading = false;
            });
            return;
          }
          await WorkspaceImport.mark(candidate.db, WorkspaceImport.fresh);
        } else if (decision != WorkspaceImport.fresh &&
            decision != WorkspaceImport.complete) {
          throw StateError('Unknown workspace entry decision');
        }
      }
      if (!_current(generation)) {
        return;
      }
      await _activate(candidate, generation);
    } catch (_) {
      await _fail(generation);
    }
  }

  Future<bool> _cloudHabitHistoryEmpty(String key, int generation) async {
    if (!_current(generation)) {
      return false;
    }
    HttpHabitSyncTransport? transport;
    try {
      final session = await ref.read(identityRepositoryProvider).read();
      if (!_current(generation) ||
          session == null ||
          session.refreshPending ||
          accountWorkspaceKey(session.account.id) != key) {
        return false;
      }
      final client = HttpHabitSyncTransport();
      transport = client;
      final response = await client.pull(session.accessToken, 0);
      final changes = response.body['changes'];
      return _current(generation) &&
          response.status == 200 &&
          changes is List &&
          changes.isEmpty &&
          response.body['next_cursor'] == 0 &&
          response.body['has_more'] == false;
    } catch (_) {
      return false;
    } finally {
      transport?.close();
    }
  }

  Future<void> _closeOld() async {
    final active = _active;
    final candidate = _candidate;
    _active = null;
    _candidate = null;
    try {
      // Invalidate native lease before letting the old database finish writes.
      await FocusLockPlatform.selectWorkspace(null, _lease());
    } finally {
      try {
        if (active != null) {
          final delivery = _syncDelivery;
          _syncDelivery = null;
          _lastSyncStatus = null;
          _deviceRegisteredAt = null;
          try {
            await _closeProfile();
            await _live?.close();
            _live = null;
            await _journals?.close();
            _journals = null;
            await delivery?.close();
          } finally {
            await active.close(wasActive: true);
          }
        } else {
          await HabitReminderService.cancelDeviceNotifications();
        }
      } finally {
        if (candidate != null && !identical(active, candidate)) {
          await candidate.close();
        }
      }
    }
  }

  Future<void> _activate(AccountWorkspace candidate, int generation) async {
    if (!_current(generation)) return;
    final lastReview = _countsKey == candidate.key
        ? _pendingFocus
        : const <String>{};
    _pendingFocus = const <String>{};
    if (candidate.key == guestWorkspaceKey || _countsKey != candidate.key) {
      _syncDetails.value = null;
    }
    _countsKey = candidate.key;
    _remoteApplyIssue = null;
    _syncUiStatus.value = candidate.key == guestWorkspaceKey
        ? 'guest'
        : _syncEnabled
        ? 'checking'
        : 'disabled';
    if (candidate.key != guestWorkspaceKey && _syncEnabled) {
      await candidate.persistence.flush();
      final keepLocal = _keepLocalGeneration == generation;
      _keepLocalGeneration = null;
      final approveSharedExecution = _sharedReviewGeneration == generation;
      _sharedReviewGeneration = null;
      await HabitSyncDelivery.createTables(candidate.db);
      final blocked = await candidate.db
          .customSelect(
            "SELECT 1 FROM habit_occurrences WHERE status IN ('inProgress','recovery') AND COALESCE(snapshot_json,'') NOT LIKE '%\"remoteView\":true%' AND EXISTS(SELECT 1 FROM hds_sync_inbox) LIMIT 1",
          )
          .get();
      if (!_current(generation)) {
        return;
      }
      final result = blocked.isNotEmpty
          ? 'session_running'
          : await HabitRemoteApply.apply(
              candidate.db,
              isCurrent: () => _current(generation),
              keepLocal: keepLocal,
              approveSharedExecution: !kIsWeb && approveSharedExecution,
              webDataOnly: kIsWeb,
              approvedWebIds: kIsWeb && approveSharedExecution
                  ? lastReview
                  : const <String>{},
            );
      if (!_current(generation)) return;
      if (result.startsWith('applied_')) {
        await candidate.persistence.reloadAfterImport();
      }
      if (!_current(generation)) return;
      await _readCounts(candidate, generation);
      if (!_current(generation)) {
        return;
      }
      if (result != 'idle') {
        _syncUiStatus.value = result;
        if (!result.startsWith('applied_') && result != 'session_running') {
          _remoteApplyIssue = result;
        }
        debugPrint('[HDS-SYNC] $result');
      }
    }
    if (kIsWeb && candidate.key != guestWorkspaceKey) {
      final review = await HabitRemoteApply.pendingWebFocus(candidate.db);
      if (!_current(generation)) {
        return;
      }
      _pendingFocus = Set<String>.unmodifiable(review);
    }
    await FocusLockPlatform.selectWorkspace(
      candidate.key,
      candidate.platform.lease!,
    );
    if (!_current(generation)) return;
    if (candidate.key != guestWorkspaceKey && _syncEnabled) {
      _journals = JournalCloud(candidate.journal, candidate.key, () async {
        if (!mounted || !identical(_active, candidate)) {
          return null;
        }
        final session = await ref.read(identityRepositoryProvider).read();
        if (!mounted ||
            !identical(_active, candidate) ||
            session == null ||
            session.refreshPending ||
            accountWorkspaceKey(session.account.id) != candidate.key) {
          return null;
        }
        return session.accessToken;
      });
      _live = HabitLive(candidate.db, _journals!.access);
    }
    if (candidate.key != guestWorkspaceKey) {
      final http = _profileHttp = HttpHabitSyncTransport();
      _profile = ProfileCloud(candidate.db, () async {
        if (!mounted || !identical(_active, candidate)) return null;
        final session = await ref.read(identityRepositoryProvider).read();
        if (!mounted ||
            !identical(_active, candidate) ||
            session == null ||
            session.refreshPending ||
            accountWorkspaceKey(session.account.id) != candidate.key) {
          return null;
        }
        return session.accessToken;
      }, http.profile);
    }
    setState(() {
      _active = candidate;
      _candidate = null;
      _choice = false;
      _loading = false;
      _error = null;
    });
    _syncJournals();
    if (candidate.key != guestWorkspaceKey && _remoteApplyIssue == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_current(generation)) {
          unawaited(_syncOnce());
        }
      });
    }
  }

  Future<void> _fail(int generation) async {
    try {
      await _closeOld();
    } catch (_) {
      /* Still keep UI locked. */
    }
    if (_current(generation)) {
      setState(() {
        _loading = false;
        _choice = false;
        _error =
            'Could not safely open this workspace. No Guest data was deleted.';
      });
    }
  }

  void _choose(bool keep) {
    if (_loading || !_choice || (keep && !_canImport)) return;
    final generation = _generation;
    setState(() => _loading = true);
    _queue = _queue.then((_) => _finishChoice(keep, generation));
  }

  Future<void> _finishChoice(bool keep, int generation) async {
    if (!_current(generation)) return;
    final candidate = _candidate;
    if (candidate == null) return;
    try {
      if (keep) {
        if (!_resumeImport) {
          final empty = await _cloudHabitHistoryEmpty(
            candidate.key,
            generation,
          );
          if (!_current(generation)) {
            return;
          }
          if (!empty) {
            setState(() {
              _canImport = false;
              _loading = false;
            });
            return;
          }
          final guest = await AccountWorkspace.open(
            guestWorkspaceKey,
            _lease(),
          );
          try {
            await WorkspaceImport.copyGuest(
              guest: guest.db,
              target: candidate.db,
              guestJournal: guest.journal,
              accountJournal: candidate.journal,
              guestStore: guest.store,
            );
          } finally {
            await guest.close();
          }
        }
        if (!_current(generation)) return;
        // Import wrote the snapshot directly to Drift, not the live HabitStore.
        // Refresh the candidate before exposing any feature provider or native state.
        await candidate.persistence.reloadAfterImport();
        if (!_current(generation)) return;
        // Guest data was explicitly copied. Native permissions, app selections,
        // and consent are not transferred to another workspace.
        await WorkspaceImport.mark(candidate.db, WorkspaceImport.complete);
      } else {
        await WorkspaceImport.mark(candidate.db, WorkspaceImport.fresh);
      }
      if (!_current(generation)) return;
      await _activate(candidate, generation);
    } catch (_) {
      await _fail(generation);
    }
  }

  Widget _loadingScreen() => const HdsBootLogo();

  Widget _choiceScreen() {
    const background = Color(0xFFFAFAF8);
    const orange = Color(0xFFFF8700);
    const ink = Color(0xFF252525);
    const muted = Color(0xFF626262);
    const card = Color(0xFFEDEDEA);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: background,
        systemNavigationBarColor: background,
      ),
      child: Scaffold(
        backgroundColor: background,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final padding = constraints.maxWidth < 350 ? 16.0 : 24.0;
              return SingleChildScrollView(
                padding: EdgeInsets.symmetric(
                  horizontal: padding,
                  vertical: 24,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: 430,
                      minHeight: (constraints.maxHeight - 48)
                          .clamp(0.0, double.infinity)
                          .toDouble(),
                    ),
                    child: IntrinsicHeight(
                      child: Column(
                        children: [
                          const Spacer(flex: 2),
                          hdsPermissionEntryLogo(),
                          const SizedBox(height: 20),
                          const Text(
                            'Keep your Guest progress?',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: ink,
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Choose how to start with your account.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: muted, fontSize: 14),
                          ),
                          const SizedBox(height: 28),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: card,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              _canImport
                                  ? 'Keep your Guest habits, history and notes in this account. Your Guest data stays on this device. App Lock consent and app selections are set up separately.'
                                  : 'Guest import is unavailable because the account may already have cloud data or the connection could not be verified. Open your account without importing.',
                              style: const TextStyle(
                                color: ink,
                                fontSize: 14,
                                height: 1.4,
                              ),
                            ),
                          ),
                          const Spacer(flex: 3),
                          const SizedBox(height: 24),
                          if (_canImport) ...[
                            SizedBox(
                              width: double.infinity,
                              child: FilledButton(
                                onPressed: _loading
                                    ? null
                                    : () => _choose(true),
                                style: FilledButton.styleFrom(
                                  backgroundColor: orange,
                                  foregroundColor: ink,
                                  elevation: 0,
                                  minimumSize: const Size(0, 48),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(13),
                                  ),
                                ),
                                child: const Text(
                                  'Keep Guest Progress',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton(
                              onPressed: _loading ? null : () => _choose(false),
                              style: FilledButton.styleFrom(
                                backgroundColor: _canImport ? card : orange,
                                foregroundColor: ink,
                                elevation: 0,
                                minimumSize: const Size(0, 48),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(13),
                                ),
                              ),
                              child: const Text(
                                'Start Fresh',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Your Guest data will not be deleted.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: muted, fontSize: 13),
                          ),
                          const SizedBox(height: 16),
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

  @override
  Widget build(BuildContext context) {
    final identity = ref.watch(activeWorkspaceIdentityProvider);
    final key = identity == null
        ? null
        : identity.isGuest
        ? guestWorkspaceKey
        : accountWorkspaceKey(identity.accountId!);
    final changed = !_requestedOnce || key != _requested;
    if (changed) _schedule(key);
    final active = _active;
    if (!changed &&
        !_loading &&
        _error == null &&
        active != null &&
        active.key == key) {
      return ProviderScope(
        key: ValueKey(active.platform.lease),
        overrides: [
          profileCloudProvider.overrideWithValue(_profile),
          habitSyncStatusProvider.overrideWithValue(
            HabitSyncStatus(
              _syncUiStatus,
              () async {
                if (mounted && identical(_active, active)) {
                  await Future.wait([
                    _syncJournals(manual: true),
                    _syncOnce(manual: true),
                  ]);
                }
              },
              () {
                if (mounted &&
                    identical(_active, active) &&
                    !_loading &&
                    !_syncBusy) {
                  unawaited(_reopenForSync(active));
                }
              },
              journals: _journals,
              syncDetails: active.key == guestWorkspaceKey
                  ? null
                  : _syncDetails,
              pendingFocus: _pendingFocus.length,
              applyIfSafe: (safe) {
                if (_syncForeground &&
                    _syncUiStatus.value == 'remote_apply_pending' &&
                    safe()) {
                  unawaited(
                    _reopenForSync(
                      active,
                      stillSafe: () => _syncForeground && safe(),
                    ),
                  );
                }
              },
              keepLocal: () {
                if (mounted &&
                    identical(_active, active) &&
                    !_loading &&
                    !_syncBusy) {
                  unawaited(_reopenForSync(active, keepLocal: true));
                }
              },
              approveSharedExecution: () {
                if (mounted &&
                    identical(_active, active) &&
                    !_loading &&
                    !_syncBusy &&
                    (_syncUiStatus.value == 'remote_review_required' ||
                        (kIsWeb && _pendingFocus.isNotEmpty))) {
                  unawaited(
                    _reopenForSync(active, approveSharedExecution: true),
                  );
                }
              },
            ),
          ),
          pendingBrowserFocusProvider.overrideWithValue(_pendingFocus),
          hdsDatabaseProvider.overrideWithValue(active.db),
          workspaceDateProvider.overrideWithValue(active.dateContext),
          habitStorePersistenceProvider.overrideWithValue(active.persistence),
          focusLockPlatformProvider.overrideWithValue(active.platform),
          creativeRepositoryProvider.overrideWithValue(active.journal),
          habitReminderServiceProvider.overrideWithValue(active.reminders),
        ],
        child: HDSApp(
          home: PermissionOnboarding(
            workspaceKey: active.key,
            reminders: active.reminders,
            platform: active.platform,
            child: const ReminderMonitor(
              child: AccountabilityMonitor(
                child: AppLockMonitor(
                  child: FocusSessionHost(child: MainNavigationScreen()),
                ),
              ),
            ),
          ),
        ),
      );
    }

    Widget home;
    if (changed || _loading) {
      home = _loadingScreen();
    } else if (_error != null) {
      home = Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!),
                TextButton(
                  onPressed: () => setState(() {
                    _requestedOnce = false;
                    _loading = true;
                  }),
                  child: const Text('Retry'),
                ),
                TextButton(
                  onPressed: () => ref
                      .read(serverIdentityProvider.notifier)
                      .logout(localOnly: true),
                  child: const Text('Sign out locally'),
                ),
              ],
            ),
          ),
        ),
      );
    } else if (_choice) {
      home = _choiceScreen();
    } else {
      home = StartupIdentityGate(child: _loadingScreen());
    }
    return HDSApp(key: const ValueKey('workspace-gate'), home: home);
  }

  @override
  void dispose() {
    _generation++;
    _timer?.cancel();
    _syncTimer?.cancel();
    _liveTimer?.cancel();
    _profileTimer?.cancel();
    unawaited(_closeProfile());
    unawaited(_live?.close());
    _live = null;
    unawaited(_journals?.close());
    _journals = null;
    _syncDetails.dispose();
    unawaited(_syncDelivery?.close());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
