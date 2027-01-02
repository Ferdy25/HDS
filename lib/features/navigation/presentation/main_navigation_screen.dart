import 'dart:async';

import '../../../core/sync/habit_sync_status.dart';

import '../../../core/providers/database_providers.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../profile/presentation/profile_screen.dart';
import '../../journal/presentation/creative_library.dart';
import 'habit_outcome_screens.dart';

import 'package:flutter/material.dart';

import '../../home/presentation/home_screen.dart';
import '../../home/presentation/widgets/hds_dark_theme.dart';
import '../../focus/presentation/standalone_tool_screen.dart';
import '../../focus/presentation/focus_session_host.dart'
    show FocusSessionIsland;
import '../../focus/data/standalone_session_repository.dart';
import '../../focus/data/focus_session_providers.dart';
import '../../focus/domain/standalone_session.dart';
import '../../date_context/data/date_context_store.dart';
import '../../habits/presentation/create_habit_screen.dart';
import '../../habits/presentation/widgets/habit_form_revision.dart';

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

  Future<void> _openCreateHabit() async {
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

    final result = await Navigator.push<HabitSavedResult>(
      context,
      MaterialPageRoute<HabitSavedResult>(
        builder: (c) => Theme(
          data: hdsDarkTheme(c).copyWith(textTheme: hdsDarkTheme(c).textTheme.apply(fontFamily: 'Poppins')),
          child: CreateHabitScreen(selectedDate: selectedDate),
        ),
      ),
    );
    if (!mounted || result == null) return;
    setState(() => _selectedIndex = 0);
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) await showHabitSavedOnHome(context, result);
  }

  Future<void> _openJournal() async {
    Navigator.pop(context);
    await openNewNotebook(context, date: dateContext.selectedDate);
  }

  void _openStandalone(bool appLock) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (c) => Theme(
          data: hdsDarkTheme(c),
          child: StandaloneToolScreen(appLock: appLock),
        ),
      ),
    );
  }

  void _showCreateMenu() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: homeBackground,
      showDragHandle: true,
      elevation: 16,
      clipBehavior: Clip.antiAlias,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (sheetContext) => Theme(
        data: hdsDarkTheme(sheetContext),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment.topRight,
              radius: 1.22,
              colors: [Color(0xFF49301D), homeBackground],
            ),
          ),
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Create New',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: hdsInk,
                        ),
                      ),
                      const SizedBox(height: 12),
                      _CreateMenuItem(
                        icon: Icons.check_circle_outline_rounded,
                        title: 'Create Habit',
                        subtitle: 'Build a new habit',
                        onTap: _openCreateHabit,
                      ),
                      const SizedBox(height: 4),
                      _CreateMenuItem(
                        icon: Icons.edit_note_rounded,
                        title: 'Daily Journal',
                        subtitle: 'Choose a cover and start a notebook',
                        onTap: _openJournal,
                      ),
                      const SizedBox(height: 12),
                      const Divider(height: 1),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          _QuickTool(
                            icon: Icons.lock_outline,
                            label: 'App Lock',
                            onTap: () {
                              Navigator.pop(sheetContext);
                              _openStandalone(true);
                            },
                          ),
                          _QuickTool(
                            icon: Icons.bedtime_outlined,
                            label: 'Quiet Hours',
                            onTap: () {
                              Navigator.pop(sheetContext);
                              unawaited(showQuietHoursSettings(context));
                            },
                          ),
                          _QuickTool(
                            icon: Icons.timer_outlined,
                            label: 'Focus Timer',
                            onTap: () {
                              Navigator.pop(sheetContext);
                              _openStandalone(false);
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(habitSyncStatusProvider);
    final currentRoute = ModalRoute.of(context)?.isCurrent == true;
    return Scaffold(
      extendBody: _selectedIndex == 0,
      // The outer scaffold also paints the padding beneath the navigation bar.
      backgroundColor: homeBackground,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (sync != null && _selectedIndex == 0 && currentRoute)
            ValueListenableBuilder<String>(
              valueListenable: sync.status,
              builder: (context, status, child) {
                if (status == 'remote_apply_pending') {
                  // Do not tear down a form, sheet, other tab or non-today view.
                  bool safe() =>
                      mounted &&
                      context.mounted &&
                      _selectedIndex == 0 &&
                      ModalRoute.of(context)?.isCurrent == true &&
                      MediaQuery.viewInsetsOf(context).bottom == 0 &&
                      DateUtils.isSameDay(
                        dateContext.selectedDate,
                        DateTime.now(),
                      ) &&
                      ref
                              .read(standaloneFocusProvider)
                              .asData
                              ?.value
                              ?.activeAt(DateTime.now()) !=
                          true &&
                      sync.status.value == 'remote_apply_pending';
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (safe()) {
                      sync.applyIfSafe?.call(safe);
                    }
                  });
                }
                return const SizedBox.shrink();
              },
            ),
          IndexedStack(
            index: _selectedIndex,
            children: [
              for (var i = 0; i < _screens.length; i++)
                TickerMode(
                  enabled: i == _selectedIndex,
                  child: RepaintBoundary(child: _screens[i]),
                ),
            ],
          ),
          Positioned(
            top: MediaQuery.paddingOf(context).top + 2,
            left: 10,
            right: 10,
            child: _StandaloneIsland(onOpen: () => _openStandalone(false)),
          ),
        ],
      ),
      bottomNavigationBar: HomeDock(
        indexSelected: _selectedIndex,
        onSelected: (index) => setState(() => _selectedIndex = index),
        onCreate: _showCreateMenu,
      ),
    );
  }
}

class HomeDock extends StatelessWidget {
  const HomeDock({
    super.key,
    required this.indexSelected,
    required this.onSelected,
    required this.onCreate,
  });
  final int indexSelected;
  final ValueChanged<int> onSelected;
  final VoidCallback onCreate;
  Widget _navItem(
    BuildContext context, {
    required IconData icon,
    required String label,
    required int index,
  }) {
    final selected = indexSelected == index;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        label: label,
        child: InkWell(
          onTap: () => onSelected(index),
          borderRadius: BorderRadius.circular(30),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 1),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: MediaQuery.sizeOf(context).width >= 600 ? 24 : 20,
                  color: selected ? Colors.white : homeBackground,
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: "Poppins",
                    fontSize: MediaQuery.sizeOf(context).width >= 600 ? 12 : 10,
                    color: selected ? Colors.white : homeBackground,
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
        : const Duration(milliseconds: 200);
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 664),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 3, 12, 5),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cell = (constraints.maxWidth - 8) / 5;
                final slot = indexSelected < 2
                    ? indexSelected
                    : indexSelected + 1;
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(38),
                      child: RepaintBoundary(
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF7F7EF),
                            borderRadius: BorderRadius.circular(38),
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
                                    color: homeBackground,
                                  ),
                                ),
                              ),
                              Row(
                                children: [
                                  _navItem(
                                    context,
                                    icon: Icons.home_outlined,
                                    label: 'Home',
                                    index: 0,
                                  ),
                                  _navItem(
                                    context,
                                    icon: Icons.bar_chart_rounded,
                                    label: 'Analytics',
                                    index: 1,
                                  ),
                                  Expanded(
                                    child: SizedBox(
                                      height:
                                          MediaQuery.sizeOf(context).width >=
                                              600
                                          ? 62
                                          : 52,
                                    ),
                                  ),
                                  _navItem(
                                    context,
                                    icon: Icons.auto_stories_outlined,
                                    label: 'Library',
                                    index: 2,
                                  ),
                                  _navItem(
                                    context,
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
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: onCreate,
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
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: const LinearGradient(
            colors: [Color(0xFF3C3633), homeGlass],
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0xFF09090A),
              blurRadius: 7,
              offset: Offset(0, 4),
            ),
          ],
        ),
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [hdsSelected, homeGlass],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, color: homeHighlight),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: hdsInk,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(color: hdsMuted, fontSize: 13),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: hdsMuted),
          ],
        ),
      ),
    );
  }
}

class _QuickTool extends StatelessWidget {
  const _QuickTool({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Material(
      color: hdsField,
      elevation: 7,
      shadowColor: Colors.black,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: SizedBox(
          width: 54,
          height: 54,
          child: Icon(icon, color: homeHighlight, size: 26),
        ),
      ),
    ),
  );
}

/// Only this small subtree listens to the second clock; the home page and nav
/// do not repaint for a standalone timer. Habit Focus always takes precedence.
class _StandaloneIsland extends ConsumerWidget {
  const _StandaloneIsland({required this.onOpen});
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final habit = ref.watch(activeFocusSessionProvider).asData?.value;
    final standalone = ref.watch(standaloneFocusProvider).asData?.value;
    if (habit != null || standalone == null) return const SizedBox.shrink();
    final now =
        ref.watch(focusProgressClockProvider).asData?.value ?? DateTime.now();
    if (!standalone.activeAt(now)) return const SizedBox.shrink();
    return FocusSessionIsland(
      title: 'Focus Timer',
      time: StandaloneSession.format(standalone.displayAt(now)),
      onBreak: false,
      onOpen: onOpen,
    );
  }
}
