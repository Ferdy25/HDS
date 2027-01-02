import '../../auth/presentation/boot_logo.dart';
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

  final _notes = GlobalKey(), _folders = GlobalKey();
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
    final activities = habitStore.habitsForDate(selectedDate);
    final today = DateUtils.isSameDay(selectedDate, DateTime.now());
    final base = Theme.of(context);
    return Theme(
      data: base.copyWith(
        textTheme: base.textTheme.apply(fontFamily: 'Poppins'),
      ),
      child: Scaffold(
        backgroundColor: homeBackground,
        body: SizedBox.expand(
          child: SafeArea(
            bottom: false,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final tablet = constraints.maxWidth >= 600;
                final wide =
                    constraints.maxWidth >= 760 &&
                    MediaQuery.textScalerOf(context).scale(14) <= 21;
                final inset = constraints.maxWidth >= 840
                    ? 32.0
                    : tablet
                    ? 24.0
                    : 16.0;
                final wideRecommendations = wide;
                final overview = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 4),
                    HomeQuickNotesBoard(key: _notes, grid: tablet),
                    const SizedBox(height: 10),
                    if (!wideRecommendations)
                      RecommendationSection(hasPlans: activities.isNotEmpty),
                    const SizedBox(height: 5),
                  ],
                );
                final agenda = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            "${today ? 'Today’s' : MaterialLocalizations.of(context).formatShortDate(selectedDate)} Activities (${activities.length})",
                            style: TextStyle(
                              fontSize: tablet ? 21 : 17,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TodayHabitSection(
                      key: _folders,
                      selectedDate: selectedDate,
                    ),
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
                );
                return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    12,
                    inset,
                    110 + MediaQuery.paddingOf(context).bottom,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1280),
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
                                      leading: const HdsMark(size: 36),
                                      title: Text(
                                        status == 'authentication_required'
                                            ? 'Sign in again to resume sync'
                                            : habitSyncLabel(status),
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 14,
                                        ),
                                      ),
                                      subtitle:
                                          status == 'authentication_required'
                                          ? const Text(
                                              'Your changes are saved on this device.',
                                              style: TextStyle(
                                                color: Color(0xffffd7ac),
                                              ),
                                            )
                                          : null,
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
                          const SizedBox(height: 12),
                          if (wideRecommendations) ...[
                            RecommendationSection(
                              hasPlans: activities.isNotEmpty,
                            ),
                            const SizedBox(height: 12),
                          ],
                          if (wide)
                            Row(
                              key: const ValueKey('home-columns'),
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 3, child: agenda),
                                const SizedBox(width: 22),
                                Expanded(flex: 2, child: overview),
                              ],
                            )
                          else ...[
                            overview,
                            agenda,
                          ],
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
