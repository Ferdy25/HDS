import '../../../core/sync/habit_sync_status.dart';
import '../../../core/providers/database_providers.dart';
import 'widgets/liquid_fill_container.dart';
import '../../accountability/presentation/viewmodels/accountability_viewmodel.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../journal/presentation/creative_library.dart';

import 'package:flutter/material.dart';

import 'widgets/home_header.dart';
import 'widgets/weekly_date_selector.dart';
import 'widgets/today_habit_section.dart';
import 'widgets/recommendation_section.dart';
import 'widgets/daily_progress_card.dart';
import '../../archive/presentation/archive_screen.dart';
import '../../date_context/data/date_context_store.dart';
import '../../habits/data/habit_store.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});
  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late final HabitStore habitStore = ref
      .read(habitStorePersistenceProvider)
      .store;
  late final DateContextStore dateContext = ref.read(workspaceDateProvider);

  DateTime get selectedDate => dateContext.selectedDate;
  @override
  void initState() {
    super.initState();
    dateContext.addListener(_refresh);
    habitStore.addListener(_refresh);
  }

  @override
  void dispose() {
    dateContext.removeListener(_refresh);
    habitStore.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _pickDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
      helpText: 'Select a day',
    );
    if (mounted && selected != null) {
      dateContext.selectDate(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(habitSyncStatusProvider);
    final today = DateUtils.isSameDay(selectedDate, DateTime.now());
    return Scaffold(
      backgroundColor: homeBackground,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(1.1, -.95),
            radius: 1.45,
            colors: [Color(0xFF513019), homeBackground, Color(0xFF181411)],
            stops: [0, .52, 1],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  constraints.maxWidth < 350 ? 12 : 14,
                  6,
                  constraints.maxWidth < 350 ? 12 : 14,
                  14,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 620),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        HomeHeader(
                          onCalendarPressed: _pickDate,
                          onTodayPressed: today
                              ? null
                              : dateContext.resetToToday,
                        ),
                        const SizedBox(height: 6),
                        WeeklyDateSelector(
                          selectedDate: selectedDate,
                          onDateSelected: dateContext.selectDate,
                        ),
                        const SizedBox(height: 9),
                        if (sync != null)
                          ValueListenableBuilder<String>(
                            valueListenable: sync.status,
                            builder: (context, status, child) {
                              if (!const {
                                'remote_apply_pending',
                                'remote_review_required',
                                'remote_apply_failed',
                                'remote_record_invalid',
                                'version_conflict_pending',
                                'mutation_blocked',
                                'remote_policy_incompatible',
                                'local_identity_blocked',
                                'authentication_required',
                              }.contains(status)) {
                                return const SizedBox.shrink();
                              }
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Material(
                                  color: const Color(0xFF38291E),
                                  borderRadius: BorderRadius.circular(15),
                                  child: ListTile(
                                    leading: const Icon(
                                      Icons.sync_problem,
                                      color: homeHighlight,
                                    ),
                                    title: Text(
                                      habitSyncLabel(status),
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 14,
                                      ),
                                    ),
                                    trailing: const Icon(
                                      Icons.chevron_right,
                                      color: homeHighlight,
                                    ),
                                    onTap: () => showDialog<void>(
                                      context: context,
                                      builder: (_) =>
                                          HabitSyncDialog(control: sync),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        DailyProgressCard(selectedDate: selectedDate),
                        const SizedBox(height: 4),
                        const HomeQuickNotesBoard(),
                        const SizedBox(height: 10),
                        const RecommendationSection(),
                        const SizedBox(height: 5),
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                "${today ? 'Today’s' : MaterialLocalizations.of(context).formatShortDate(selectedDate)} Activities (${habitStore.habitsForDate(selectedDate).length})",
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ],
                        ),
                        TodayHabitSection(selectedDate: selectedDate),
                        InkWell(
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const ArchiveScreen(),
                            ),
                          ),
                          borderRadius: BorderRadius.circular(12),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: 4,
                              vertical: 12,
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.archive_outlined,
                                  color: Color(0xFFCACACA),
                                  size: 17,
                                ),
                                SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    'Archived Habits',
                                    style: TextStyle(
                                      color: Color(0xFFD0D0D0),
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right,
                                  color: Color(0xFFCACACA),
                                  size: 19,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
