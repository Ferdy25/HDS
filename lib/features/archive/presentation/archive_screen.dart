import '../../accountability/presentation/viewmodels/accountability_viewmodel.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';

import '../../habits/data/habit_store.dart';
import 'widgets/archived_habit_card.dart';

class ArchiveScreen extends ConsumerStatefulWidget {
  const ArchiveScreen({super.key});

  @override
  ConsumerState<ArchiveScreen> createState() => _ArchiveScreenState();
}

class _ArchiveScreenState extends ConsumerState<ArchiveScreen> {
  late final HabitStore habitStore = ref
      .read(habitStorePersistenceProvider)
      .store;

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
    if (mounted) setState(() {});
  }

  Future<bool> showConfirmationDialog({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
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
      ),
    );
    return result ?? false;
  }

  bool _isOccurrence(Map<String, dynamic> habit) =>
      habit['archiveType'] == 'occurrence';

  Future<void> restoreHabit(Map<String, dynamic> habit) async {
    final confirmed = await showConfirmationDialog(
      title: 'Restore Habit',
      message: _isOccurrence(habit)
          ? 'Restore "${habit['title']}" to its archived date?'
          : 'Restore "${habit['title']}" to its original date?',
      confirmLabel: 'Restore',
    );
    if (!confirmed || !mounted) return;

    if (_isOccurrence(habit)) {
      habitStore.restoreOccurrence(habit);
    } else {
      habitStore.restoreHabit(habit);
    }
  }

  Future<void> deleteHabit(Map<String, dynamic> habit) async {
    final confirmed = await showConfirmationDialog(
      title: 'Delete Habit',
      message: 'Permanently delete "${habit['title']}"?',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;

    if (_isOccurrence(habit)) {
      final dateKey = habit['archiveDateKey']?.toString();
      if (dateKey == null || dateKey.isEmpty) return;
      final date = DateTime.tryParse(dateKey);
      if (date == null) return;
      habitStore.deleteOccurrence(habit, date);
    } else {
      habitStore.deleteHabit(habit, isArchived: true);
    }
  }

  void handleEdit(Map<String, dynamic> habit) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Edit ${habit['title']} akan segera tersedia.')),
    );
  }

  List<Map<String, dynamic>> get _combinedArchive {
    final combined = <Map<String, dynamic>>[
      ...habitStore.archivedHabits.map((h) => Map<String, dynamic>.from(h)),
      ...habitStore.archivedOccurrences.map(
        (h) => Map<String, dynamic>.from(h),
      ),
    ];
    combined.sort((a, b) {
      final aDate = (a['archivedAt'] ?? a['archiveDateKey'] ?? '').toString();
      final bDate = (b['archivedAt'] ?? b['archiveDateKey'] ?? '').toString();
      return bDate.compareTo(aDate);
    });
    return combined;
  }

  String _duration(Map<String, dynamic> habit) =>
      '${habit['duration'] ?? habit['durationMinutes'] ?? 0}';

  String _category(Map<String, dynamic> habit) =>
      habit['category']?.toString() ?? 'Uncategorized';

  String _formatDate(dynamic raw) {
    if (raw == null || raw.toString().trim().isEmpty) return '';
    final parsed = DateTime.tryParse(raw.toString());
    if (parsed == null) return raw.toString();
    final d = parsed.day.toString().padLeft(2, '0');
    final m = parsed.month.toString().padLeft(2, '0');
    return '$d/$m/${parsed.year}';
  }

  String _scheduledDate(Map<String, dynamic> habit) => _formatDate(
    habit['archiveDateKey'] ??
        habit['startDate'] ??
        habit['date'] ??
        habit['occurrenceDate'],
  );

  String _archivedDate(Map<String, dynamic> habit) =>
      _formatDate(habit['archivedAt']);

  @override
  Widget build(BuildContext context) {
    final archivedHabits = _combinedArchive;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Archived Habits',
          style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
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
                    category: _category(habit),
                    duration: _duration(habit),
                    scheduledDate: _scheduledDate(habit),
                    archivedDate: _archivedDate(habit),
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
