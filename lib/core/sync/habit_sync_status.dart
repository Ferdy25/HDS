import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Scoped to the active account workspace. No account payload in UI status.
class HabitSyncStatus {
  const HabitSyncStatus(
    this.status,
    this.syncNow,
    this.applyDownloaded, {
    this.keepLocal,
    this.approveSharedExecution,
    this.syncDetails,
  });
  final ValueNotifier<String> status;
  final Future<void> Function() syncNow;
  final VoidCallback applyDownloaded;
  final VoidCallback? keepLocal;
  final VoidCallback? approveSharedExecution;
  final ValueNotifier<String>? syncDetails;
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
    'idle' => 'Connected — no pending habit uploads',
    'syncing' => 'Synchronizing…',
    'session_running' =>
      'Finish the active session, then tap Sync now. Your download is saved.',
    'remote_apply_pending' => 'Downloaded changes waiting to apply',
    'version_conflict_pending' || 'mutation_blocked' =>
      'Sync conflict or rejected change — local data retained',
    'remote_review_required' => 'Downloaded habits require execution review',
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
    final value = control;
    if (value == null) {
      return const AlertDialog(
        title: Text('Synchronization'),
        content: Text('No active sync workspace. Your data remains local.'),
      );
    }
    return ValueListenableBuilder<String>(
      valueListenable: value.status,
      builder: (context, status, _) => AlertDialog(
        title: const Text('Synchronization'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              habitSyncLabel(status),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            if (value.syncDetails case final details?)
              ValueListenableBuilder<String>(
                valueListenable: details,
                builder: (context, text, child) => text.isEmpty
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          text,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
              ),
            const SizedBox(height: 12),
            const Text(
              'Habit sync is local-first. Journals, native permissions and active focus sessions are not uploaded by habit sync.',
            ),
            if (status == 'remote_apply_pending' ||
                status == 'remote_apply_failed' ||
                status == 'remote_review_required' ||
                status == 'version_conflict_pending') ...[
              const SizedBox(height: 12),
              const Text(
                'Finish any active focus session before applying. The workspace will reopen to apply downloaded changes safely. Conflicting or unsafe policies are retained, not overwritten.',
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
          if (status == 'version_conflict_pending' && value.keepLocal != null)
            TextButton(
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Keep local edits?'),
                    content: const Text(
                      'Your pending edits to simple Low priority habits will replace the conflicting cloud versions after synchronization. Remote deletions, multiple pending edits and shared execution policies remain blocked. Finish active sessions first.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('Keep local edits'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true && context.mounted) {
                  Navigator.pop(context);
                  value.keepLocal?.call();
                }
              },
              child: const Text('Keep local edits'),
            ),
          if (status == 'remote_review_required' &&
              value.approveSharedExecution != null)
            TextButton(
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('Apply shared execution settings?'),
                    content: const Text(
                      'Downloaded execution settings need your approval. Focus is included for both priorities. High priority also requires App Lock and Reminder and starts automatically at its scheduled time. Android permissions and selected apps remain local; approval does not grant them. Finish active sessions first. Cancel keeps downloads pending.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('Approve on this device'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true && context.mounted) {
                  Navigator.pop(context);
                  value.approveSharedExecution?.call();
                }
              },
              child: const Text('Review execution settings'),
            ),
          if (status != 'disabled' && status != 'guest' && status != 'syncing')
            TextButton(
              onPressed: () async {
                await value.syncNow();
              },
              child: const Text('Sync now'),
            ),
          if (status == 'remote_apply_pending' ||
              status == 'remote_apply_failed' ||
              status == 'remote_review_required' ||
              status == 'version_conflict_pending')
            FilledButton(
              onPressed: () {
                Navigator.pop(context);
                value.applyDownloaded();
              },
              child: const Text('Apply & reopen'),
            ),
        ],
      ),
    );
  }
}
