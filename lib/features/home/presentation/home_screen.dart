import 'package:flutter/material.dart';

import 'widgets/home_header.dart';
import 'widgets/weekly_date_selector.dart';
import 'widgets/today_habit_section.dart';
import 'widgets/recommendation_section.dart';
import 'widgets/daily_progress_card.dart';
import '../../archive/presentation/archive_screen.dart';
import '../../date_context/data/date_context_store.dart';
import '../../habits/data/habit_store.dart';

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

  void _quickNote() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Quick Note is not implemented yet.')),
    );
  }

  Widget _tile({
    required IconData icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
    Color color = const Color(0xFF1F1F1F),
  }) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Icon(icon, color: color, size: 23),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF515151),
                      ),
                    ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFFFFFFF),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(13, 10, 13, 80),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const HomeHeader(),
            const SizedBox(height: 6),
            WeeklyDateSelector(
              selectedDate: selectedDate,
              onDateSelected: dateContext.selectDate,
            ),
            const SizedBox(height: 10),
            DailyProgressCard(selectedDate: selectedDate),
            const SizedBox(height: 8),
            _tile(
              icon: Icons.edit_note,
              title: 'Quick Note',
              subtitle: 'Quick access to write daily notes.',
              color: const Color(0xFFC44F00),
              onTap: _quickNote,
            ),
            const SizedBox(height: 6),
            const RecommendationSection(),
            const SizedBox(height: 6),
            _tile(
              icon: Icons.archive_outlined,
              title: 'Archived Habits',
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ArchiveScreen()),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Today’s Activities (${habitStore.habitsForDate(selectedDate).length})',
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF1F1F1F),
                    ),
                  ),
                ),
                const Icon(Icons.format_list_bulleted, size: 19),
              ],
            ),
            const SizedBox(height: 8),
            TodayHabitSection(selectedDate: selectedDate),
          ],
        ),
      ),
    ),
    floatingActionButtonLocation: FloatingActionButtonLocation.startFloat,
    floatingActionButton: FloatingActionButton.extended(
      heroTag: 'quickNote',
      backgroundColor: const Color(0xFFFF9F1C),
      foregroundColor: Colors.white,
      onPressed: _quickNote,
      icon: const Icon(Icons.edit_note),
      label: const Text('Quick Note'),
    ),
  );
}
