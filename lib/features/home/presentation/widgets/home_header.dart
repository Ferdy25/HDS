import 'package:hds/features/auth/presentation/identity_greeting.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../reminder/data/habit_reminder_service.dart';

class HomeHeader extends ConsumerWidget {
  const HomeHeader({
    super.key,
    required this.onCalendarPressed,
    this.onTodayPressed,
  });
  final VoidCallback onCalendarPressed;
  final VoidCallback? onTodayPressed;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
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
                      text: 'User!',
                      style: TextStyle(color: Color(0xFFFFAE55)),
                    ),
                  ],
                ),
                style: TextStyle(
                  color: Color(0xFFFFFFFF),
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                MaterialLocalizations.of(context).formatFullDate(now),
                style: const TextStyle(
                  fontSize: 11,
                  color: Color(0xFFC4C4C4),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Notification permissions',
              icon: const Icon(
                Icons.notifications_none_rounded,
                color: Colors.white,
              ),
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xFF29282A),
              ),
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
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (onTodayPressed != null)
                  TextButton(
                    onPressed: onTodayPressed,
                    child: const Text(
                      'Today',
                      style: TextStyle(
                        color: Color(0xFFFFAE55),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                IconButton(
                  tooltip: 'Open calendar',
                  onPressed: onCalendarPressed,
                  icon: const Icon(
                    Icons.calendar_month_outlined,
                    color: Colors.white,
                    size: 20,
                  ),
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xFF29282A),
                  ),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
