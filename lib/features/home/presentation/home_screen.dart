
import 'package:flutter/material.dart';

import 'widgets/home_header.dart';
import 'widgets/weekly_date_selector.dart';
import 'widgets/today_habit_section.dart';
import 'widgets/recommendation_section.dart';
import 'widgets/daily_progress_card.dart';

import '../../archive/presentation/archive_screen.dart';
import '../../date_context/data/date_context_store.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  DateTime get selectedDate => dateContext.selectedDate;

  @override
  void initState() {
    super.initState();
    dateContext.addListener(_onDateChanged);
  }

  @override
  void dispose() {
    dateContext.removeListener(_onDateChanged);
    super.dispose();
  }

  void _onDateChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Widget buildArchiveEntry() {
    return Padding(
      padding: const EdgeInsets.only(
        top: 12,
        bottom: 24,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const ArchiveScreen(),
              ),
            );
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(
              vertical: 10,
              horizontal: 4,
            ),
            child: Row(
              children: [
                Icon(
                  Icons.archive_outlined,
                  size: 20,
                  color: Colors.grey.shade700,
                ),
                const SizedBox(width: 10),
                Text(
                  'Archived Habits',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: Colors.grey.shade800,
                  ),
                ),
                const Spacer(),
                Icon(
                  Icons.chevron_right,
                  color: Colors.grey.shade600,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget buildScheduleHeader() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Daily Schedule',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: Color(0xFF25212E),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Your routines for the selected day',
            style: TextStyle(
              fontSize: 13,
              color: Colors.grey.shade600,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8F7FC),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const HomeHeader(),

                const SizedBox(height: 24),

                WeeklyDateSelector(
                  selectedDate: selectedDate,
                  onDateSelected: dateContext.selectDate,
                ),

                const SizedBox(height: 12),

                DailyProgressCard(selectedDate: selectedDate),

                const SizedBox(height: 24),

                const RecommendationSection(),

                buildArchiveEntry(),

                buildScheduleHeader(),

                TodayHabitSection(
                  selectedDate: selectedDate,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
