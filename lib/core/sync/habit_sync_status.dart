import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../features/journal/data/journal_cloud.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/home/presentation/widgets/hds_dark_theme.dart';

class HabitSyncDetails {
  const HabitSyncDetails({
    required this.account,
    required this.revision,
    required this.outgoing,
    required this.incoming,
    this.pulled,
  });
  final String account;
  final String? pulled;
  final int revision;
  final int outgoing;
  final int incoming;
}

/// Scoped to the active account workspace. No account payload in UI status.
class HabitSyncStatus {
  const HabitSyncStatus(
    this.status,
    this.syncNow,
    this.applyDownloaded, {
    this.keepLocal,
    this.approveSharedExecution,
    this.syncDetails,
    this.journals,
    this.pendingFocus = 0,
    this.applyIfSafe,
  });
  final JournalCloud? journals;
  final ValueNotifier<String> status;
  final Future<void> Function() syncNow;
  final VoidCallback applyDownloaded;
  final VoidCallback? keepLocal;
  final VoidCallback? approveSharedExecution;
  final ValueNotifier<HabitSyncDetails?>? syncDetails;
  final int pendingFocus;
  final void Function(bool Function() safe)? applyIfSafe;
}

final habitSyncStatusProvider = Provider<HabitSyncStatus?>(
  (ref) => null,
  dependencies: [],
);

String habitSyncLabel(String status) {
  if (status.startsWith('acknowledged_') ||
      status.startsWith('batch_complete_')) {
    return 'Changes uploaded';
  }
  if (status.startsWith('applied_')) {
    return 'Downloaded habits applied';
  }
  return switch (status) {
    'disabled' => 'Local only — sync not enabled',
    'guest' => 'Local only — Guest',
    'checking' => 'Checking synchronization…',
    'idle' => 'Habits up to date',
    'syncing' => 'Synchronizing…',
    'session_running' =>
      'Finish the active session, then tap Sync now. Your download is saved.',
    'remote_apply_pending' => 'Downloaded changes waiting to apply',
    'version_conflict_pending' || 'mutation_blocked' =>
      'Sync conflict or rejected change — local data retained',
    'remote_review_required' => 'Review automatic focus on this device',
    'remote_policy_incompatible' =>
      'Downloaded policy conflicts with habit rules — local data retained',
    'remote_record_invalid' =>
      'Downloaded record could not be validated — local data retained',
    'authentication_required' => 'Sign-in verification required',
    'local_identity_blocked' => 'Local habit identity needs repair',
    'local_write_pending' => 'Waiting for local storage',
    'transport_unavailable' ||
    'pull_unavailable' ||
    'retry_scheduled' ||
    'ack_retry' => 'Connection or upload pending — changes kept locally',
    'remote_apply_failed' => 'Could not apply changes — try again',
    _ => 'Synchronization pending',
  };
}

class HabitSyncDialog extends StatelessWidget {
  const HabitSyncDialog({super.key, required this.control});
  final HabitSyncStatus? control;

  @override
  Widget build(BuildContext context) {
    final sync = control;
    return _SyncPanel(
      title: 'Synchronization',
      child: sync == null
          ? const Text('No active account. Your habits are saved locally.')
          : ValueListenableBuilder<String>(
              valueListenable: sync.status,
              builder: (context, status, _) => _content(context, sync, status),
            ),
    );
  }

  Widget _content(BuildContext context, HabitSyncStatus sync, String status) {
    final busy = status == 'syncing' || status == 'checking';
    final review = status == 'remote_review_required';
    final conflict = status == 'version_conflict_pending';
    final apply =
        status == 'remote_apply_pending' || status == 'remote_apply_failed';
    final local = status == 'guest' || status == 'disabled';
    final browser =
        sync.pendingFocus > 0 && !review && !conflict && !apply && !local;
    final good =
        status == 'idle' ||
        status.startsWith('applied_') ||
        status.startsWith('acknowledged_');
    final tone = good ? const Color(0xFF94E5B7) : homeHighlight;
    Future<void> confirm({bool keep = false}) async {
      final action = keep ? sync.keepLocal : sync.approveSharedExecution;
      if (action == null) {
        return;
      }
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => _SyncPanel(
          title: keep
              ? 'Keep local edits?'
              : browser
              ? 'Enable auto-start?'
              : 'Review settings',
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                keep
                    ? 'Your local edits will replace the cloud version for eligible Low priority habits. Deletions, repeated edits and shared policies stay protected.'
                    : browser
                    ? 'The downloaded High priority habits are already visible. Allow their scheduled focus timers to start in this browser? This does not enable Android App Lock.'
                    : 'Both priorities include Focus. High priority starts automatically and uses App Lock and reminders. Selected apps and Android permissions stay on this device. Approval does not grant system permissions.',
                style: const TextStyle(color: hdsInk, height: 1.45),
              ),
              const SizedBox(height: 14),
              const Text(
                'Finish any running session first. HDS will reopen this workspace.',
                style: TextStyle(color: hdsMuted),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(
                  keep
                      ? 'Keep local edits'
                      : browser
                      ? 'Enable in browser'
                      : 'Approve & apply',
                ),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      );
      if (!context.mounted || accepted != true) {
        return;
      }
      final now = sync.status.value;
      if ((!browser && now != status) ||
          now == 'syncing' ||
          now == 'checking' ||
          (browser &&
              (now == 'remote_apply_pending' ||
                  now == 'version_conflict_pending'))) {
        return;
      }
      Navigator.pop(context);
      action();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              good
                  ? Icons.check_circle_outline_rounded
                  : busy
                  ? Icons.sync_rounded
                  : Icons.info_outline_rounded,
              size: 21,
              color: tone,
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                habitSyncLabel(status),
                style: TextStyle(
                  fontSize: 15,
                  height: 1.3,
                  fontWeight: FontWeight.w600,
                  color: tone,
                ),
              ),
            ),
          ],
        ),
        if (sync.syncDetails case final details?)
          ValueListenableBuilder<HabitSyncDetails?>(
            valueListenable: details,
            builder: (context, data, _) =>
                data == null ? const SizedBox.shrink() : _SyncCounts(data),
          ),
        const SizedBox(height: 16),
        Text(
          review
              ? 'Approve the downloaded settings to show these habits. Android permissions stay local.'
              : conflict
              ? 'Your edits are safe. Check which changes you want to keep before continuing.'
              : apply
              ? 'HDS will reopen this workspace to load the changes. Finish any active session first.'
              : local
              ? 'Sign in to a sync-enabled account to share habits.'
              : 'Habits, progress and timers sync across devices. Manage a running session on the device that started it.',
          style: const TextStyle(fontSize: 13, height: 1.45, color: hdsMuted),
        ),
        if (sync.journals != null) _JournalPanel(sync.journals!),
        if (browser) ...[
          const SizedBox(height: 12),
          Text(
            'Auto-start paused for ${sync.pendingFocus} downloaded High priority ${sync.pendingFocus == 1 ? "habit" : "habits"}.',
            style: const TextStyle(
              color: homeHighlight,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
        if (!local) ...[
          const SizedBox(height: 18),
          if (busy)
            const LinearProgressIndicator(
              color: homeOrange,
              backgroundColor: hdsField,
            )
          else if (review)
            FilledButton(
              onPressed: sync.approveSharedExecution == null
                  ? null
                  : () => confirm(),
              child: const Text('Review settings'),
            )
          else if (conflict)
            FilledButton(
              onPressed: sync.keepLocal == null
                  ? null
                  : () => confirm(keep: true),
              child: const Text('Review conflict'),
            )
          else if (apply)
            FilledButton(
              onPressed: () {
                Navigator.pop(context);
                sync.applyDownloaded();
              },
              child: const Text('Apply & reopen'),
            )
          else ...[
            FilledButton.icon(
              onPressed: sync.syncNow,
              icon: const Icon(Icons.sync_rounded),
              label: const Text('Sync now'),
            ),
            if (browser)
              TextButton(
                onPressed: () => confirm(),
                child: const Text('Review auto-start'),
              ),
          ],
        ],
      ],
    );
  }
}

class _SyncCounts extends StatelessWidget {
  const _SyncCounts(this.data);
  final HabitSyncDetails data;
  @override
  Widget build(BuildContext context) {
    Widget metric(String name, int value) => Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '$value',
              style: TextStyle(
                fontSize: 22,
                color: value > 0 && name != 'Revision' ? homeHighlight : hdsInk,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            name,
            textAlign: TextAlign.center,
            style: const TextStyle(color: hdsMuted, fontSize: 12),
          ),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: homeGlass,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                'Account …${data.account}',
                style: const TextStyle(fontSize: 12, color: hdsInk),
              ),
              if (data.pulled != null)
                Text(
                  'Last pull ${data.pulled}',
                  style: const TextStyle(fontSize: 12, color: hdsMuted),
                ),
            ],
          ),
          const Divider(height: 26, color: hdsLine),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              metric('Revision', data.revision),
              metric('To send', data.outgoing),
              metric('To apply', data.incoming),
            ],
          ),
        ],
      ),
    );
  }
}

class _SyncPanel extends StatelessWidget {
  const _SyncPanel({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) => Theme(
    data: hdsDarkTheme(context),
    child: Dialog(
      backgroundColor: homeBackground,
      surfaceTintColor: homeBackground,
      shadowColor: Colors.black,
      elevation: 16,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 396),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(18, 14, 8, 14),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(colors: [hdsSelected, homeGlass]),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.cloud_sync_rounded,
                      color: homeHighlight,
                      size: 26,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 19,
                          color: hdsInk,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close_rounded, color: hdsInk),
                    ),
                  ],
                ),
              ),
              Padding(padding: const EdgeInsets.all(18), child: child),
            ],
          ),
        ),
      ),
    ),
  );
}

class _JournalPanel extends StatelessWidget {
  const _JournalPanel(this.cloud);
  final JournalCloud cloud;
  Future<void> _pair(BuildContext context) async {
    if (!cloud.needsCode && !cloud.paired) {
      await cloud.sync(connect: true);
    }
    if (!context.mounted || cloud.busy) {
      return;
    }
    final code = cloud.code;
    if (code == null && !cloud.needsCode) {
      return;
    }
    var draft = '';
    final entered = await showDialog<String>(
      context: context,
      builder: (ctx) => _SyncPanel(
        title: code == null ? 'Pair this device' : 'Pair another device',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              code == null
                  ? 'Sign in to the same account. Paste the private code from the other device.'
                  : 'Keep this code private. Save it before clearing app or browser data. Only paste it into HDS on your own device.',
              style: const TextStyle(color: hdsMuted),
            ),
            const SizedBox(height: 12),
            if (code == null) ...[
              TextField(
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                onChanged: (v) => draft = v,
                decoration: const InputDecoration(labelText: 'Pairing code'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, draft),
                child: const Text('Pair & sync'),
              ),
            ] else ...[
              SelectableText(
                code,
                style: const TextStyle(color: hdsInk, fontFamily: 'monospace'),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.copy),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: code));
                  if (ctx.mounted) {
                    Navigator.pop(ctx);
                  }
                },
                label: const Text('Copy private code'),
              ),
            ],
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
    if (entered != null && entered.trim().isNotEmpty && context.mounted) {
      await cloud.sync(connect: true, entered: entered);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: cloud,
    builder: (c, child) => Container(
      margin: const EdgeInsets.only(top: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xff302b26),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xff564432)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.lock_outline, color: homeHighlight, size: 18),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Quick Notes & Daily Journal',
                  style: TextStyle(color: hdsInk, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            cloud.message,
            style: const TextStyle(color: hdsMuted, fontSize: 13),
          ),
          Wrap(
            children: [
              TextButton(
                onPressed: cloud.busy ? null : () => _pair(c),
                child: Text(
                  cloud.paired
                      ? 'Pairing code'
                      : cloud.needsCode
                      ? 'Enter code'
                      : 'Connect journals',
                ),
              ),
              if (cloud.paired)
                IconButton(
                  tooltip: 'Sync journals',
                  onPressed: cloud.busy ? null : () => cloud.sync(),
                  icon: const Icon(Icons.sync, color: homeHighlight),
                ),
            ],
          ),
        ],
      ),
    ),
  );
}
