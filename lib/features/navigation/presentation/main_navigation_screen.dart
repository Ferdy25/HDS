import 'package:flutter/material.dart';

import '../../home/presentation/home_screen.dart';
import '../../date_context/data/date_context_store.dart';
import '../../habits/presentation/create_habit_screen.dart';

class MainNavigationScreen extends StatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  State<MainNavigationScreen> createState() =>
      _MainNavigationScreenState();
}

class _MainNavigationScreenState extends State<MainNavigationScreen> {
  int _selectedIndex = 0;

  static const Color primaryColor = Color(0xFF7256CB);

  final List<Widget> _screens = const [
    HomeScreen(),
    _PlaceholderScreen(
      title: 'Progress',
      icon: Icons.bar_chart_rounded,
    ),
    _PlaceholderScreen(
      title: 'History',
      icon: Icons.history_rounded,
    ),
    _PlaceholderScreen(
      title: 'Profile',
      icon: Icons.person_outline_rounded,
    ),
  ];

  void _openCreateHabit() {
    final selectedDate = dateContext.selectedDate;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    final target = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day,
    );

    if (target.isBefore(today)) {
      Navigator.pop(context);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'You cannot create a new habit for a past date.',
          ),
        ),
      );

      return;
    }

    Navigator.pop(context);

    Navigator.push(
      this.context,
      MaterialPageRoute(
        builder: (_) => CreateHabitScreen(
          selectedDate: selectedDate,
        ),
      ),
    );
  }

  void _openJournalPlaceholder() {
    Navigator.pop(context);

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Daily Journal coming soon'),
      ),
    );
  }

  void _showCreateMenu() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(26),
        ),
      ),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Create New',
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 20),
                _CreateMenuItem(
                  icon: Icons.check_circle_outline_rounded,
                  title: 'Create Habit',
                  subtitle: 'Build a new habit',
                  onTap: _openCreateHabit,
                ),
                const SizedBox(height: 12),
                _CreateMenuItem(
                  icon: Icons.edit_note_rounded,
                  title: 'Daily Journal',
                  subtitle: 'Write about your day',
                  onTap: _openJournalPlaceholder,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _navItem({
    required IconData icon,
    required String label,
    required int index,
  }) {
    final bool selected = _selectedIndex == index;

    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            _selectedIndex = index;
          });
        },
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 21,
              color: selected
                  ? const Color(0xFF38204F)
                  : const Color(0xFF9E9E9E),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 9,
                color: selected
                    ? const Color(0xFF38204F)
                    : const Color(0xFF999999),
                fontWeight:
                    selected ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _selectedIndex,
        children: _screens,
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
          child: SizedBox(
            height: 64,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Container(
                  height: 60,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(40),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.05),
                        blurRadius: 14,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      _navItem(
                        icon: Icons.home_rounded,
                        label: 'Home',
                        index: 0,
                      ),

                      _navItem(
                        icon: Icons.bar_chart_rounded,
                        label: 'Progress',
                        index: 1,
                      ),

                      const Expanded(child: SizedBox()),

                      _navItem(
                        icon: Icons.history_rounded,
                        label: 'History',
                        index: 2,
                      ),

                      _navItem(
                        icon: Icons.person_outline_rounded,
                        label: 'Profile',
                        index: 3,
                      ),
                    ],
                  ),
                ),

                Positioned(
                  top: -24,
                  child: GestureDetector(
                    onTap: _showCreateMenu,
                    child: Container(
                      width: 62,
                      height: 62,
                      decoration: BoxDecoration(
                        color: primaryColor,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white,
                          width: 4,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: primaryColor.withValues(alpha: 0.22),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.add_rounded,
                        color: Colors.white,
                        size: 32,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PlaceholderScreen extends StatelessWidget {
  final String title;
  final IconData icon;

  const _PlaceholderScreen({
    required this.title,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 60,
            color: const Color(0xFF7256CB),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'This feature is under development',
            style: TextStyle(color: Colors.grey),
          ),
        ],
      ),
    );
  }
}

class _CreateMenuItem extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _CreateMenuItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: const Color(0xFFF1EDFF),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                icon,
                color: const Color(0xFF7256CB),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      color: Colors.grey,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: Colors.grey,
            ),
          ],
        ),
      ),
    );
  }
}