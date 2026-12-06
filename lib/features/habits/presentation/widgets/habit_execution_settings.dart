import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../reminder/data/habit_reminder_service.dart';
import '../../../focus/data/focus_lock_platform.dart';
import '../../../focus/presentation/focus_lock_settings.dart';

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
  };
}

class HabitExecutionSettings extends ConsumerWidget {
  final String priority;
  final Map<String, dynamic> values;
  final ValueChanged<Map<String, dynamic>> onChanged;
  final bool enabled;
  const HabitExecutionSettings({
    super.key,
    required this.priority,
    required this.values,
    required this.onChanged,
    this.enabled = true,
  });
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final high = priority == 'High';
    final v = normalizeHabitSettings(values, priority);
    void change(String key, bool value) =>
        onChanged(normalizeHabitSettings({...v, key: value}, priority));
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
        toggle(
          'focusEnabled',
          'Focus Session',
          high
              ? 'Required for High priority'
              : 'Complete automatically when timer ends',
          Icons.timer_outlined,
          editable: !high,
        ),
        toggle(
          'appLockEnabled',
          'App Lock',
          high
              ? 'Required for High priority'
              : 'Block selected apps during focus',
          Icons.lock_outline,
          editable: !high && v['focusEnabled'] == true,
        ),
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
        if (v['reminderEnabled'] == true)
          OutlinedButton.icon(
            icon: const Icon(Icons.alarm_on),
            label: const Text('Enable exact reminder permissions'),
            onPressed: enabled
                ? () async {
                    try {
                      final reminder = ref.read(habitReminderServiceProvider);
                      final message = await reminder.requestPermissions(
                        exact: true,
                      );
                      await reminder.sync();
                      if (context.mounted && message != null) {
                        ScaffoldMessenger.of(context)
                            .showSnackBar(SnackBar(content: Text(message)));
                      }
                    } catch (_) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Check Alarms & reminders permission in Android Settings.',
                            ),
                          ),
                        );
                      }
                    }
                  }
                : null,
          ),
      ],
    );
  }
}
