import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../reminder/data/habit_reminder_service.dart';
import '../../../focus/data/focus_lock_platform.dart';
import '../../../focus/presentation/focus_lock_settings.dart';
import '../../../auth/presentation/feature_permissions.dart';
import '../../domain/habit_execution_scope.dart';

Map<String, dynamic> normalizeHabitSettings(
  Map<String, dynamic> values,
  String priority,
) {
  final high = priority == 'High';
  final focus = high || values['focusEnabled'] == true;
  return {
    'reminderEnabled': values['reminderEnabled'] != false,
    'focusEnabled': focus,
    'appLockEnabled': high || (focus && values['appLockEnabled'] == true),
    'antiInterventionEnabled': focus,
    ...HabitExecutionScope.scopes(values),
  };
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
      if (!value || !FocusLockPlatform.supported) return;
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
        } else if (key == 'appLockEnabled' || key == 'focusEnabled') {
          await requestAppLockAccess(context, platform);
        }
      } finally {
        if (mounted) setState(() => _requesting = false);
      }
    }

    Widget scope(String feature, String title) => Padding(
      padding: const EdgeInsets.only(left: 16, bottom: 8),
      child: Row(
        children: [
          Expanded(child: Text('$title scope')),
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
    Widget toggle(
      String key,
      String title,
      String subtitle,
      IconData icon, {
      bool editable = true,
    }) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      secondary: Icon(icon, color: const Color(0xFFC44F00)),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text(subtitle),
      value: v[key] == true,
      onChanged: enabled && editable ? (value) => change(key, value) : null,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Habit settings',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
        toggle(
          'reminderEnabled',
          'Reminder',
          'Notify at scheduled start',
          Icons.notifications_outlined,
        ),
        scope('reminderEnabled', 'Reminder'),
        toggle(
          'focusEnabled',
          'Focus Session',
          high
              ? 'Required for High priority'
              : 'Complete automatically when timer ends',
          Icons.timer_outlined,
          editable: !high,
        ),
        scope('focusEnabled', 'Focus'),
        toggle(
          'appLockEnabled',
          'App Lock',
          high
              ? 'Required for High priority'
              : 'Block selected apps during focus',
          Icons.lock_outline,
          editable: !high && v['focusEnabled'] == true,
        ),
        scope('appLockEnabled', 'App Lock'),
        if ((v['appLockEnabled'] == true ||
                v['antiInterventionEnabled'] == true) &&
            FocusLockPlatform.supported)
          OutlinedButton.icon(
            onPressed: enabled ? () => showFocusLockSettings(context) : null,
            icon: const Icon(Icons.apps),
            label: const Text('Choose apps & permissions'),
          ),
        if (v['focusEnabled'] == true)
          const Text(
            'Anti-Intervention is automatically enabled with Focus Session.',
          ),
        scope('antiInterventionEnabled', 'Intervention'),
        const Text(
          'Device scope is saved locally. All-device delivery requires sync; permissions, selected apps and active sessions stay on this device.',
        ),
        if (v['reminderEnabled'] == true)
          OutlinedButton.icon(
            icon: const Icon(Icons.alarm_on),
            label: const Text('Enable exact reminder permissions'),
            onPressed: enabled
                ? () async {
                    setState(() => _requesting = true);
                    try {
                      await requestReminderAccess(
                        context,
                        ref.read(habitReminderServiceProvider),
                        ref.read(focusLockPlatformProvider),
                        exact: true,
                      );
                    } finally {
                      if (mounted) setState(() => _requesting = false);
                    }
                  }
                : null,
          ),
      ],
    );
  }
}
