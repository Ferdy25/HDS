import 'dart:ui' show ImageFilter;

import '../../../core/providers/database_providers.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../profile/presentation/profile_screen.dart';
import '../../journal/presentation/creative_library.dart';
import 'habit_outcome_screens.dart';

import 'package:flutter/material.dart';

import '../../home/presentation/home_screen.dart';
import '../../home/presentation/widgets/liquid_fill_container.dart';
import '../../date_context/data/date_context_store.dart';
import '../../habits/presentation/create_habit_screen.dart';

class MainNavigationScreen extends ConsumerStatefulWidget {
  const MainNavigationScreen({super.key});

  @override
  ConsumerState<MainNavigationScreen> createState() =>
      _MainNavigationScreenState();
}

class _MainNavigationScreenState extends ConsumerState<MainNavigationScreen> {
  late final DateContextStore dateContext = ref.read(workspaceDateProvider);

  int _selectedIndex = 0;

  final List<Widget> _screens = const [
    HomeScreen(),
    HabitOutcomeAnalytics(),
    HabitOutcomeHistory(),
    ProfileScreen(),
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
          content: Text('You cannot create a new habit for a past date.'),
        ),
      );

      return;
    }

    Navigator.pop(context);

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => CreateHabitScreen(selectedDate: selectedDate),
      ),
    );
  }

  Future<void> _openJournal() async {
    Navigator.pop(context);
    await openNewNotebook(context, date: dateContext.selectedDate);
  }

  void _showCreateMenu() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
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
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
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
                  onTap: _openJournal,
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
    final selected = _selectedIndex == index;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        label: label,
        child: InkWell(
          onTap: () => setState(() => _selectedIndex = index),
          borderRadius: BorderRadius.circular(30),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 1),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: Colors.white),
                const SizedBox(height: 2),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    color: Colors.white,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final motion = homeReducedMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 320);
    return Scaffold(
      backgroundColor: _selectedIndex == 0
          ? homeBackground
          : Theme.of(context).scaffoldBackgroundColor,
      body: IndexedStack(
        index: _selectedIndex,
        children: [
          for (var i = 0; i < _screens.length; i++)
            TickerMode(enabled: i == _selectedIndex, child: _screens[i]),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 3, 12, 5),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final cell = (constraints.maxWidth - 8) / 5;
              final slot = _selectedIndex < 2
                  ? _selectedIndex
                  : _selectedIndex + 1;
              return Stack(
                alignment: Alignment.center,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(38),
                    child: BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: const Color(0xF029282A),
                          borderRadius: BorderRadius.circular(38),
                          border: Border.all(color: const Color(0xFF505052)),
                        ),
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            AnimatedPositioned(
                              duration: motion,
                              curve: Curves.easeInOutCubic,
                              left: cell * slot + 2,
                              width: cell - 4,
                              top: 1,
                              bottom: 1,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(30),
                                  gradient: const LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Color(0xFFD66B06),
                                      Color(0xFFA84600),
                                    ],
                                  ),
                                  border: Border.all(color: homeHighlight),
                                ),
                              ),
                            ),
                            Row(
                              children: [
                                _navItem(
                                  icon: Icons.home_outlined,
                                  label: 'Home',
                                  index: 0,
                                ),
                                _navItem(
                                  icon: Icons.bar_chart_rounded,
                                  label: 'Analytics',
                                  index: 1,
                                ),
                                const Expanded(child: SizedBox(height: 52)),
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
                          ],
                        ),
                      ),
                    ),
                  ),
                  Material(
                    color: homeOrange,
                    shape: const CircleBorder(
                      side: BorderSide(color: homeHighlight),
                    ),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: _showCreateMenu,
                      child: const SizedBox(
                        width: 48,
                        height: 48,
                        child: Center(
                          child: Icon(
                            Icons.add_rounded,
                            color: Color(0xFF252525),
                            size: 30,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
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
                color: const Color(0xFFD0B9FF),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: const Color(0xFFC44F00)),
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
                    style: const TextStyle(color: Colors.grey, fontSize: 13),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: Colors.grey),
          ],
        ),
      ),
    );
  }
}
