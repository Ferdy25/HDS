import 'package:flutter/material.dart';
import 'package:flutter_slidable/flutter_slidable.dart';

class ArchivedHabitCard extends StatelessWidget {
  final String title;
  final String category;
  final String duration;
  final String scheduledDate;
  final String archivedDate;
  final VoidCallback onEdit;
  final VoidCallback onRestore;
  final VoidCallback onDelete;

  const ArchivedHabitCard({
    super.key,
    required this.title,
    required this.category,
    required this.duration,
    this.scheduledDate = '',
    this.archivedDate = '',
    required this.onEdit,
    required this.onRestore,
    required this.onDelete,
  });

  Widget buildAction({
    required Color color,
    required IconData icon,
    required String label,
    required VoidCallback callback,
  }) {
    return CustomSlidableAction(
      onPressed: (_) => callback(),
      backgroundColor: Colors.transparent,
      padding: EdgeInsets.zero,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 4),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(16),
        ),
        alignment: Alignment.center,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.white, size: 21),
            const SizedBox(height: 5),
            Text(
              label,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Slidable(
        key: ValueKey(title),
        closeOnScroll: true,

        // Swipe right: Edit
        startActionPane: ActionPane(
          motion: const DrawerMotion(),
          extentRatio: 0.22,
          children: [
            buildAction(
              color: Colors.blue,
              icon: Icons.edit,
              label: 'Edit',
              callback: onEdit,
            ),
          ],
        ),

        // Swipe left: Restore + Delete
        endActionPane: ActionPane(
          motion: const DrawerMotion(),
          extentRatio: 0.46,
          children: [
            buildAction(
              color: Colors.green,
              icon: Icons.unarchive_outlined,
              label: 'Restore',
              callback: onRestore,
            ),
            buildAction(
              color: Colors.red,
              icon: Icons.delete_outline,
              label: 'Delete',
              callback: onDelete,
            ),
          ],
        ),

        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFFF0EBFF),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.archive_outlined,
                  color: Color(0xFF8B6DDF),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      '$category • $duration min',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey.shade600,
                      ),
                    ),
                    if (scheduledDate.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Scheduled: $scheduledDate',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey.shade600,
                        ),
                      ),
                    ],
                    if (archivedDate.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        'Archived: $archivedDate',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey.shade500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
