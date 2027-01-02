import 'package:flutter/material.dart';

import '../../home/presentation/widgets/hds_dark_theme.dart';
import '../../journal/data/journal_cloud.dart';

Future<void> showPersonalDriveSettings(BuildContext context, JournalCloud cloud) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    useSafeArea: true,
    backgroundColor: homeGlass,
    constraints: const BoxConstraints(maxWidth: 540),
    builder: (_) => _DriveSettings(cloud),
  );
  cloud.cancelDriveReview();
}

class _DriveSettings extends StatefulWidget {
  const _DriveSettings(this.cloud);
  final JournalCloud cloud;
  @override
  State<_DriveSettings> createState() => _DriveSettingsState();
}

class _DriveSettingsState extends State<_DriveSettings> {
  bool ready = false, preparing = true;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    try {
      await widget.cloud.prepareDrive();
      if (mounted) setState(() => ready = true);
    } catch (_) {
      if (mounted) setState(() => ready = false);
    } finally {
      if (mounted) setState(() => preparing = false);
    }
  }

  String size(int value) {
    if (value < 1024 * 1024) return '${(value / 1024).toStringAsFixed(1)} KB';
    if (value < 1024 * 1024 * 1024) return '${(value / (1024 * 1024)).toStringAsFixed(1)} MB';
    return '${(value / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: hdsDarkTheme(context),
    child: ListenableBuilder(
      listenable: widget.cloud,
      builder: (context, _) {
        final cloud = widget.cloud;
        final identity = cloud.drive.identity;
        final review = cloud.driveReview;
        final bound = cloud.driveBinding.isNotEmpty;
        final connected = bound && identity?.id == cloud.driveBinding && !review;
        final waiting = cloud.busy || cloud.driveLinking || preparing;
        return SafeArea(child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(children: [
                const Icon(Icons.cloud_outlined, color: homeHighlight),
                const SizedBox(width: 10),
                const Expanded(child: Text('Cloud storage', style: TextStyle(
                  color: hdsInk, fontSize: 20, fontWeight: FontWeight.w700))),
                IconButton(onPressed: cloud.driveLinking ? null : () => Navigator.pop(context),
                  tooltip: 'Close', icon: const Icon(Icons.close)),
              ]),
              const SizedBox(height: 12),
              DecoratedBox(
                decoration: BoxDecoration(color: hdsField, borderRadius: BorderRadius.circular(18)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      const Icon(Icons.folder_outlined, color: homeHighlight, size: 30),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        const Text('Google Drive', style: TextStyle(color: hdsInk, fontWeight: FontWeight.w700)),
                        if (identity != null && identity.email.isNotEmpty)
                          Text(identity.email, style: const TextStyle(color: hdsMuted)),
                        Text(review ? 'Awaiting confirmation' : connected ? 'Connected' : bound ? 'Reconnect required' : 'Not connected',
                          style: TextStyle(color: connected ? const Color(0xff94e5b7) : homeHighlight)),
                      ])),
                    ]),
                    if (identity != null) ...[
                      const SizedBox(height: 16),
                      Text('Google account storage: ${size(identity.used)}${identity.limit == null ? '' : ' / ${size(identity.limit!)}'}',
                        style: const TextStyle(color: hdsMuted)),
                      if ((identity.limit ?? 0) > 0)
                        Padding(padding: const EdgeInsets.only(top: 8),
                          child: LinearProgressIndicator(value: (identity.used / identity.limit!).clamp(0.0,1.0).toDouble())),
                    ],
                  ]),
                ),
              ),
              const SizedBox(height: 14),
              Text(cloud.driveMessage, style: const TextStyle(color: hdsInk)),
              if (bound) Text(cloud.message, style: const TextStyle(color: hdsMuted)),
              const SizedBox(height: 12),
              const Text('Notebooks, whiteboards, quick notes and journal attachments use encrypted app storage in your Drive. Habits and profile sync stay unchanged in this release.',
                style: TextStyle(color: hdsMuted)),
              if (review) ...[
                const SizedBox(height: 12),
                const Text('Use this Google account on every device. Update all HDS devices before activating. The original server-backed journal is retained for recovery.',
                  style: TextStyle(color: hdsInk)),
                const SizedBox(height: 12),
                FilledButton(onPressed: waiting ? null : cloud.activateDrive,
                  child: const Text('Use this Google Drive')),
                TextButton(onPressed: waiting ? null : cloud.cancelDriveReview,
                  child: const Text('Cancel')),
              ] else ...[
                const SizedBox(height: 12),
                if (!ready && !preparing)
                  OutlinedButton(onPressed: () {
                    setState(() => preparing = true);
                    _prepare();
                  }, child: const Text('Retry Google setup'))
                else if (!connected)
                  FilledButton(onPressed: waiting ? null : cloud.connectDrive,
                    child: Text(bound ? 'Reconnect Google Drive' : 'Connect Google Drive')),
                if (connected) ...[
                  FilledButton(onPressed: waiting ? null : () => cloud.sync(connect: true),
                    child: const Text('Sync now')),
                  TextButton(onPressed: waiting ? null : cloud.pauseDrive,
                    child: const Text('Pause until restart')),
                ],
              ],
              if (waiting) const LinearProgressIndicator(),
            ],
          ),
        ));
      },
    ),
  );
}
