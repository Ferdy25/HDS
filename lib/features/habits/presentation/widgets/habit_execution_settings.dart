import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../reminder/data/habit_reminder_service.dart';
import '../../../focus/data/focus_lock_platform.dart';
import '../../../focus/presentation/focus_lock_settings.dart';
import '../../../auth/presentation/feature_permissions.dart';
import '../../domain/habit_execution_scope.dart';
import '../../domain/habit_execution_policy.dart';
import '../../../home/presentation/widgets/hds_dark_theme.dart';

Map<String, dynamic> normalizeHabitSettings(
  Map<String, dynamic> values,
  String priority,
) {
  return HabitExecutionPolicy.effective(values, priority);
}

class HabitExecutionSettings extends ConsumerStatefulWidget {
  final String priority;
  final Map<String, dynamic> values;
  final ValueChanged<Map<String, dynamic>> onChanged;
  final ValueChanged<String>? onPermissionRequested;
  final bool enabled;
  const HabitExecutionSettings({
    super.key,
    required this.priority,
    required this.values,
    required this.onChanged,
    this.onPermissionRequested,
    this.enabled = true,
  });
  @override
  ConsumerState<HabitExecutionSettings> createState() =>
      _HabitExecutionSettingsState();
}

class _HabitExecutionSettingsState
    extends ConsumerState<HabitExecutionSettings> {
  bool _requesting = false;

  @override
  Widget build(BuildContext context) {
    final priority = widget.priority;
    final enabled = widget.enabled && !_requesting;
    final high = priority == 'High';
    final v = normalizeHabitSettings(widget.values, priority);
    Future<void> change(String key, bool value) async {
      if (_requesting) return;
      widget.onChanged(normalizeHabitSettings({...v, key: value}, priority));
      if (!value || !FocusLockPlatform.supported || key == 'focusEnabled') {
        return;
      }
      widget.onPermissionRequested?.call(key);
      setState(() => _requesting = true);
      try {
        final platform = ref.read(focusLockPlatformProvider);
        if (key == 'reminderEnabled') {
          await requestReminderAccess(
            context,
            ref.read(habitReminderServiceProvider),
            platform,
          );
        } else if (key == 'appLockEnabled') {
          await requestAppLockAccess(context, platform);
        }
      } finally {
        if (mounted) setState(() => _requesting = false);
      }
    }

    Widget scope(String feature, String title) => Padding(
      padding: const EdgeInsets.only(left: 16, bottom: 8),
      child: Wrap(
        spacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('$title scope'),
          DropdownButton<String>(
            value: HabitExecutionScope.read(v, feature),
            items: const [
              DropdownMenuItem(
                value: HabitExecutionScope.device,
                child: Text('This device only'),
              ),
              DropdownMenuItem(
                value: HabitExecutionScope.all,
                child: Text('All my devices'),
              ),
            ],
            onChanged: enabled
                ? (value) {
                    if (value == null) return;
                    widget.onChanged(
                      normalizeHabitSettings({
                        ...v,
                        HabitExecutionScope.keys[feature]!: value,
                      }, priority),
                    );
                  }
                : null,
          ),
        ],
      ),
    );
    Widget toggle(String key, String title, String subtitle, IconData icon) =>
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          secondary: Icon(icon, color: homeHighlight),
          controlAffinity: ListTileControlAffinity.trailing,
          fillColor: WidgetStateProperty.resolveWith((states) => states.contains(WidgetState.selected) ? homeOrange : hdsField),
          checkColor: homeBackground,
          side: BorderSide.none,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
          title: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          subtitle: Text(subtitle),
          value: v[key] == true,
          onChanged: enabled ? (value) => change(key, value == true) : null,
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Habit settings',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        const SizedBox(height: 8),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.timer_outlined, color: homeHighlight),
          title: const Text('Focus Session & Anti-Intervention'),
          subtitle: Text(
            high
                ? 'Automatic · starts at scheduled time'
                : 'Manual start · always available',
          ),
          trailing: const Icon(Icons.check_circle, color: homeHighlight),
        ),
        if (!high) ...[
          toggle(
            'reminderEnabled',
            'Reminder',
            'Notify at scheduled start',
            Icons.notifications_outlined,
          ),
          toggle(
            'appLockEnabled',
            'App Lock',
            'Block selected apps during focus',
            Icons.lock_outline,
          ),
        ] else
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.lock_outline, color: homeHighlight),
            title: Text('App Lock & Reminder'),
            subtitle: Text('Always active for High priority'),
            trailing: Icon(Icons.check_circle, color: homeHighlight),
          ),
        if (v['appLockEnabled'] == true && FocusLockPlatform.supported)
          OutlinedButton.icon(
            onPressed: enabled ? () => showFocusLockSettings(context) : null,
            icon: const Icon(Icons.apps),
            label: const Text('Choose apps & permissions'),
          ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Device scope'),
          subtitle: const Text('Permissions and app selection remain local'),
          children: [
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Select all'),
              subtitle: const Text('Apply all four settings to my devices'),
              value: HabitExecutionScope.keys.keys.every(
                (key) =>
                    HabitExecutionScope.read(v, key) == HabitExecutionScope.all,
              ),
              onChanged: enabled
                  ? (checked) => widget.onChanged(
                      normalizeHabitSettings({
                        ...v,
                        for (final key in HabitExecutionScope.keys.values)
                          key: checked == true
                              ? HabitExecutionScope.all
                              : HabitExecutionScope.device,
                      }, priority),
                    )
                  : null,
            ),
            scope('reminderEnabled', 'Reminder'),
            scope('focusEnabled', 'Focus'),
            scope('appLockEnabled', 'App Lock'),
            scope('antiInterventionEnabled', 'Intervention'),
          ],
        ),
      ],
    );
  }
}
