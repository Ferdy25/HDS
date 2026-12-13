import 'package:hds/features/auth/presentation/identity_greeting.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../reminder/data/habit_reminder_service.dart';

class HomeHeader extends ConsumerWidget {
  const HomeHeader({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const HdsIdentityRichGreeting(
                TextSpan(
                  text: 'Hello, ',
                  children: [
                    TextSpan(
                      text: 'User! 👋',
                      style: TextStyle(color: Color(0xFFC44F00)),
                    ),
                  ],
                ),
                style: TextStyle(
                  color: Color(0xFF1F1F1F),
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                '${days[now.weekday - 1]}, ${now.day} ${months[now.month - 1]}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Notification permissions',
          icon: const Icon(Icons.notifications_none_rounded),
          onPressed: () async {
            try {
              final message = await ref
                  .read(habitReminderServiceProvider)
                  .requestPermissions(exact: true);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      message ?? 'Notification permissions enabled.',
                    ),
                  ),
                );
              }
            } catch (e) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Unable to request notification permissions.',
                    ),
                  ),
                );
              }
            }
          },
        ),
      ],
    );
  }
}
