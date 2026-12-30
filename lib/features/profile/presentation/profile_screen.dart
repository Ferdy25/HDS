import '../../../core/providers/database_providers.dart';
import '../data/profile_appearance.dart';
import 'profile_customization.dart';
import 'personal_drive_settings.dart';
import '../../home/presentation/widgets/hds_dark_theme.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/sync/habit_sync_status.dart';

import '../../auth/domain/server_identity.dart';
import '../../auth/presentation/server_identity_screen.dart';
import '../../auth/presentation/server_identity_view_model.dart';
import '../../focus/data/focus_lock_platform.dart';
import '../../focus/presentation/focus_lock_settings.dart';
import '../../reminder/data/habit_reminder_service.dart';
import '../domain/local_profile.dart';
import 'profile_view_model.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  bool _busy = false;
  static const _ink = Color(0xFFF5F3F2);
  static const _purple = Color(0xFFD0B9FF);
  static const _orange = Color(0xFFFFD28A);
  static const _green = Color(0xFFA7EAB6);
  static const _blue = Color(0xFFA9DFFF);
  static const _pink = Color(0xFFFFB5D5);

  void _message(String text) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _perform(Future<void> Function() action) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await action();
    } catch (_) {
      _message('Unable to complete the action. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _edit(LocalProfile value, IdentityState? identity) async {
    final account = identity?.account;
    final db = ref.read(hdsDatabaseProvider);
    final original = await ref.read(profileAppearanceProvider.future);
    if (!mounted) return;
    final draft = await showModalBottomSheet<ProfileDraft>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 540),
      backgroundColor: Colors.transparent,
      builder: (_) => ProfileEditor(
        profile: value,
        look: original,
        canEditText:
            account == null || identity?.status == IdentityStatus.verified,
      ),
    );
    if (!mounted ||
        draft == null ||
        !identical(db, ref.read(hdsDatabaseProvider))) {
      return;
    }
    if (ref.read(serverIdentityProvider).asData?.value.account?.id !=
        account?.id) {
      return;
    }
    final updated = draft.profile;
    if (value.name != updated.name || value.bio != updated.bio) {
      if (account == null) {
        await ref.read(profileViewModelProvider.notifier).save(updated);
      } else {
        await ref
            .read(serverIdentityProvider.notifier)
            .updateProfile(updated.name, updated.bio);
        if (!mounted) return;
        final result = ref.read(serverIdentityProvider).asData?.value;
        if (result?.account?.id != account.id ||
            result?.account?.displayName != updated.name ||
            result?.account?.bio != updated.bio) {
          _message(
            result?.message ?? 'Could not save profile. Please try again.',
          );
          return;
        }
      }
    }
    if (!mounted || !identical(db, ref.read(hdsDatabaseProvider))) return;
    final cloud = ref.read(profileCloudProvider);
    await ProfileAppearanceStore(db).save(draft.look, original: original);
    if (!mounted) return;
    final sent = await cloud?.sync();
    if (mounted) {
      _message(
        sent == false
            ? 'Saved on this device. Profile sync will retry.'
            : 'Profile saved.',
      );
    }
  }

  Future<void> _notifications() async {
    final Object? message = await ref
        .read(habitReminderServiceProvider)
        .requestPermissions(exact: true);
    _message(
      message?.toString() ?? 'Notification permission request finished.',
    );
  }

  Future<void> _quietHours() => showQuietHoursSettings(context);

  Future<void> _information(String title, String description) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _openAccount({bool register = false}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => ServerIdentityScreen(initialRegister: register),
      ),
    );
  }

  Future<void> _signOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'Your server session will end. Your account habits and journals '
          'stay in your account workspace. Guest Mode will open.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) {
      return;
    }
    await ref.read(serverIdentityProvider.notifier).logout();
    if (!mounted) {
      return;
    }
    final current = ref.read(serverIdentityProvider).asData?.value;
    if (current?.account != null) {
      _message(
        current?.message ?? 'Sign out failed. Use Account settings to remove the local session.',
      );
    }
  }

  Future<void> _syncDetails() => showDialog<void>(
    context: context,
    builder: (_) => HabitSyncDialog(control: ref.read(habitSyncStatusProvider)),
  );

  Widget _syncBadge(IdentityState? identity) {
    final sync = ref.watch(habitSyncStatusProvider);
    final journals = sync?.journals;
    Widget pill(String status) {
      final on =
          identity?.status == IdentityStatus.verified &&
          sync != null &&
          !{
            'guest',
            'disabled',
            'authentication_required',
            'local_identity_blocked',
          }.contains(status);
      final waiting =
          on &&
          (journals?.pendingChanges == true ||
              journals?.needsConnection == true ||
              {
                'transport_unavailable',
                'pull_unavailable',
                'retry_scheduled',
                'ack_retry',
                'version_conflict_pending',
                'mutation_blocked',
                'remote_apply_failed',
                'remote_policy_incompatible',
                'remote_record_invalid',
                'remote_review_required',
              }.contains(status));
      final color = waiting
          ? homeHighlight
          : on
          ? _green
          : hdsMuted;
      return TextButton.icon(
        style: TextButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.padded,
          backgroundColor: homeBackground,
          foregroundColor: color,
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
        ),
        onPressed: _syncDetails,
        icon: Icon(
          waiting
              ? Icons.cloud_queue
              : on
              ? Icons.cloud_done_outlined
              : Icons.cloud_off_outlined,
          size: 18,
        ),
        label: Text(
          waiting
              ? 'Sync pending'
              : on
              ? 'Sync on'
              : 'Sync off',
          textAlign: TextAlign.center,
        ),
      );
    }

    return sync == null
        ? pill('disabled')
        : ValueListenableBuilder<String>(
            valueListenable: sync.status,
            builder: (_, v, _) => journals == null
                ? pill(v)
                : ListenableBuilder(
                    listenable: journals,
                    builder: (_, _) => pill(v),
                  ),
          );
  }

  Widget _card(LocalProfile profile, IdentityState? identity) {
    final appearance = ref.watch(profileAppearanceProvider);
    final edit = _busy || identity?.busy == true || !appearance.hasValue
        ? null
        : () => _perform(() => _edit(profile, identity));
    return Material(
      color: homeGlass,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ProfileBanner(
            look: appearance.asData?.value ?? const ProfileAppearance(),
            name: profile.name,
            onAvatar: edit,
            badge: _syncBadge(identity),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  profile.name,
                  style: const TextStyle(
                    color: hdsInk,
                    fontSize: 23,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  identity?.account?.email ?? 'Guest',
                  style: const TextStyle(color: hdsMuted, fontSize: 14),
                ),
                if (profile.bio.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      profile.bio,
                      style: const TextStyle(color: hdsInk),
                    ),
                  ),
                const SizedBox(height: 14),
                if (appearance.hasError)
                  TextButton(
                    onPressed: () => ref.invalidate(profileAppearanceProvider),
                    child: const Text('Retry loading profile photos'),
                  )
                else
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                      backgroundColor: homeOrange,
                      foregroundColor: homeBackground,
                    ),
                    onPressed: edit,
                    icon: const Icon(Icons.edit_outlined, size: 19),
                    label: const Text('Edit profile'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _guestSuggestion() => Container(
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      border: Border.all(color: const Color(0xFF434246)),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Create your HDS account',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        const Text('Sign in to sync across devices.'),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy ? null : () => _openAccount(register: true),
          child: const Text('Create account'),
        ),
        OutlinedButton(
          onPressed: _busy ? null : () => _openAccount(),
          child: const Text('Sign in'),
        ),
      ],
    ),
  );

  Widget _section(String title, IconData icon, List<Widget> items) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Material(
      color: homeGlass,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey<String>(title),
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 5),
        childrenPadding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
        iconColor: homeHighlight,
        collapsedIconColor: hdsMuted,
        leading: Icon(icon, color: homeHighlight),
        title: Text(
          title,
          style: const TextStyle(
            color: hdsInk,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
        children: items,
      ),
    ),
  );

  Widget _tile({
    required IconData icon,
    required Color color,
    required String title,
    required String subtitle,
    required Future<void> Function() onTap,
    bool enabled = true,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: ListTile(
      tileColor: homeGlass,
      enabled: enabled && !_busy,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFF434246)),
      ),
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: homeBackground),
      ),
      title: Text(
        title,
        style: TextStyle(
          fontWeight: FontWeight.w600,
          color: enabled ? hdsInk : hdsMuted,
        ),
      ),
      subtitle: Text(
        enabled ? subtitle : '$subtitle · Android only',
        style: const TextStyle(color: hdsMuted),
      ),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: enabled && !_busy ? () => _perform(onTap) : null,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(profileViewModelProvider);
    final identity = ref.watch(serverIdentityProvider).asData?.value;
    final android = FocusLockPlatform.supported;
    return Theme(
      data: hdsDarkTheme(context),
      child: Scaffold(
        backgroundColor: homeBackground,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
                children: [
                  const Text(
                    'Profile',
                    style: TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: _ink,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (identity != null && identity.account != null)
                    _card(
                      LocalProfile(
                        name: identity.account!.displayName,
                        bio: identity.account!.bio,
                      ),
                      identity,
                    )
                  else
                    profile.when(
                      loading: () => const LinearProgressIndicator(),
                      error: (error, stack) => ListTile(
                        title: const Text('Could not load local profile'),
                        subtitle: const Text(
                          'Existing data has not been reset.',
                        ),
                        trailing: TextButton(
                          onPressed: () =>
                              ref.invalidate(profileViewModelProvider),
                          child: const Text('Retry'),
                        ),
                      ),
                      data: (value) => _card(value, identity),
                    ),
                  if (identity?.account == null) _guestSuggestion(),
                  if (identity?.busy == true) const LinearProgressIndicator(),
                  _section('Account & data', Icons.manage_accounts_outlined, [
                    if (identity?.account != null)
                      _tile(
                        icon: Icons.person_outline,
                        color: _blue,
                        title: 'Account settings',
                        subtitle: 'Google, identity and sign-in recovery',
                        onTap: _openAccount,
                      ),
                    _tile(
                      icon: Icons.sync_outlined,
                      color: _green,
                      title: 'Data & Synchronization',
                      subtitle: 'Check status or sync now',
                      onTap: _syncDetails,
                    ),
                    if (ref.watch(habitSyncStatusProvider)?.journals != null)
                      _tile(
                        icon: Icons.cloud_outlined,
                        color: _blue,
                        title: 'Cloud storage',
                        subtitle: 'Personal Google Drive',
                        onTap: () => showPersonalDriveSettings(
                          context, ref.read(habitSyncStatusProvider)!.journals!,
                        ),
                      ),
                    _tile(
                      icon: Icons.security_outlined,
                      color: _pink,
                      title: 'Journal Security',
                      subtitle: 'Encryption and account recovery',
                      onTap: () => _information(
                        'Journal Security',
                        'Creative Journal and Quick Notes use local AES-GCM encryption. '
                            'Do not clear app data or uninstall if you need your local notes. '
                            'Account recovery lets signed-in devices sync automatically. The backend holds the recovery key after activation, so journal sync is not end-to-end encrypted against HDS. Protect your account and the backend database. '
                            'Journal content is not intended for analytics.',
                      ),
                    ),
                  ]),
                  _section('Discipline controls', Icons.shield_outlined, [
                    _tile(
                      icon: Icons.lock_outline,
                      color: _orange,
                      title: 'App Lock',
                      subtitle:
                          'Distracting apps and Accessibility permissions',
                      enabled: android,
                      onTap: () => showFocusLockSettings(context),
                    ),
                    _tile(
                      icon: Icons.bedtime_outlined,
                      color: _purple,
                      title: 'Quiet Hours',
                      subtitle:
                          'Pause intervention prompts during selected hours',
                      enabled: android,
                      onTap: _quietHours,
                    ),
                    _tile(
                      icon: Icons.notifications_outlined,
                      color: _blue,
                      title: 'Notifications & Reminder',
                      subtitle:
                          'Request notification and exact alarm permissions',
                      enabled: android,
                      onTap: _notifications,
                    ),
                    _tile(
                      icon: Icons.shield_outlined,
                      color: _green,
                      title: 'Anti-Procrastination & Focus',
                      subtitle: 'How habit-level controls work',
                      onTap: () => _information(
                        'Discipline controls',
                        'Focus, App Lock and Anti-Procrastination are configured per habit. '
                            'High-priority habits require Focus and App Lock. '
                            'Choose distracting apps in App Lock. Quiet Hours suppress intervention prompts, not active Focus locks. '
                            'Focus audio is controlled in the active Focus session.',
                      ),
                    ),
                  ]),
                  _section('About', Icons.info_outline, [
                    _tile(
                      icon: Icons.info_outline,
                      color: _orange,
                      title: 'About HDS',
                      subtitle: 'Hybrid Discipline System',
                      onTap: () => _information(
                        'About HDS',
                        'Build consistent habits using reminders, focus sessions, '
                            'behavioral controls, progress tracking and optional creative notes.',
                      ),
                    ),
                  ]),
                  if (identity?.account != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: OutlinedButton.icon(
                        onPressed: _busy || identity?.busy == true
                            ? null
                            : () => _perform(_signOut),
                        icon: const Icon(Icons.logout),
                        label: const Text('Sign out'),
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

class _QuietHours {
  const _QuietHours(this.enabled, this.start, this.end);
  final bool enabled;
  final int start;
  final int end;
}

class _QuietHoursDialog extends StatefulWidget {
  const _QuietHoursDialog({required this.initial});
  final _QuietHours initial;

  @override
  State<_QuietHoursDialog> createState() => _QuietHoursDialogState();
}

class _QuietHoursDialogState extends State<_QuietHoursDialog> {
  late bool _enabled = widget.initial.enabled;
  late int _start = widget.initial.start;
  late int _end = widget.initial.end;

  TimeOfDay _time(int minutes) =>
      TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60);

  Future<void> _pick(bool first) async {
    final result = await showTimePicker(
      context: context,
      initialTime: _time(first ? _start : _end),
    );
    if (result == null || !mounted) {
      return;
    }
    setState(() {
      final minutes = result.hour * 60 + result.minute;
      if (first) {
        _start = minutes;
      } else {
        _end = minutes;
      }
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Quiet Hours'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SwitchListTile(
            title: const Text('Enable'),
            value: _enabled,
            onChanged: (value) => setState(() => _enabled = value),
          ),
          ListTile(
            title: const Text('Start'),
            trailing: Text(_time(_start).format(context)),
            onTap: _enabled ? () => _pick(true) : null,
          ),
          ListTile(
            title: const Text('End'),
            trailing: Text(_time(_end).format(context)),
            onTap: _enabled ? () => _pick(false) : null,
          ),
          const Text(
            'Overnight intervals are supported. Active focus locks are not disabled.',
          ),
          if (_enabled && _start == _end)
            const Text('Choose different start and end times.'),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _enabled && _start == _end
            ? null
            : () => Navigator.pop(context, _QuietHours(_enabled, _start, _end)),
        child: const Text('Save'),
      ),
    ],
  );
}

Future<void> showQuietHoursSettings(BuildContext context) async {
  final platform = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(focusLockPlatformProvider);
  try {
    if (!FocusLockPlatform.supported) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Quiet Hours requires Android.')),
      );
      return;
    }
    final value = await platform.quietHours();
    if (!context.mounted) return;
    final settings = await showDialog<_QuietHours>(
      context: context,
      builder: (c) => Theme(
        data: hdsDarkTheme(c),
        child: _QuietHoursDialog(
          initial: _QuietHours(
            value['enabled'] == true,
            (value['start'] as int? ?? 1320).clamp(0, 1439).toInt(),
            (value['end'] as int? ?? 420).clamp(0, 1439).toInt(),
          ),
        ),
      ),
    );
    if (settings == null || !context.mounted) return;
    await platform.saveQuietHours(
      settings.enabled,
      settings.start,
      settings.end,
    );
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Quiet hours saved.')));
    }
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to save quiet hours.')),
      );
    }
  }
}
