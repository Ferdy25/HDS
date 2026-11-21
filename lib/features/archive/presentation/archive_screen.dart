
import 'package:flutter/material.dart';

import '../../habits/data/habit_store.dart';
import 'widgets/archived_habit_card.dart';

class ArchiveScreen extends StatefulWidget {
  const ArchiveScreen({super.key});

  @override
  State<ArchiveScreen> createState() => _ArchiveScreenState();
}

class _ArchiveScreenState extends State<ArchiveScreen> {
  @override
  void initState() {
    super.initState();
    habitStore.addListener(refreshUI);
  }

  @override
  void dispose() {
    habitStore.removeListener(refreshUI);
    super.dispose();
  }

  void refreshUI() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<bool> showConfirmationDialog({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    );

    return result ?? false;
  }

  Future<void> restoreHabit(
    Map<String, dynamic> habit,
  ) async {
    final confirmed = await showConfirmationDialog(
      title: 'Restore Habit',
      message: 'Restore "${habit['title']}" to its original date?',
      confirmLabel: 'Restore',
    );

    if (!confirmed || !mounted) return;

    habitStore.restoreHabit(habit);
  }

  Future<void> deleteHabit(
    Map<String, dynamic> habit,
  ) async {
    final confirmed = await showConfirmationDialog(
      title: 'Delete Habit',
      message: 'Permanently delete "${habit['title']}"?',
      confirmLabel: 'Delete',
    );

    if (!confirmed || !mounted) return;

    habitStore.deleteHabit(
      habit,
      isArchived: true,
    );
  }

  void handleEdit(Map<String, dynamic> habit) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Edit ${habit['title']} akan segera tersedia.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final archivedHabits = habitStore.archivedHabits;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Archived Habits',
          style: TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 18,
          ),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: archivedHabits.isEmpty
            ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.archive_outlined,
                      size: 56,
                      color: Colors.grey.shade400,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'No archived habits yet',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: Colors.grey.shade700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Your archived habits will appear here.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14,
                        color: Colors.grey.shade500,
                      ),
                    ),
                  ],
                ),
              )
            : ListView.builder(
                itemCount: archivedHabits.length,
                itemBuilder: (context, index) {
                  final habit = archivedHabits[index];

                  return ArchivedHabitCard(
                    title: habit['title'] ?? '',
                    category: habit['category'] ?? '',
                    duration: '${habit['duration'] ?? 0}',
                    onEdit: () => handleEdit(habit),
                    onRestore: () => restoreHabit(habit),
                    onDelete: () => deleteHabit(habit),
                  );
                },
              ),
      ),
    );
  }
}
