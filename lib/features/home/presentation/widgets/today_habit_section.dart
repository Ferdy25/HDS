
import 'package:flutter/material.dart';

class TodayHabitSection extends StatefulWidget {
  const TodayHabitSection({
    super.key,
    required this.selectedDate,
  });

  final DateTime selectedDate;

  @override
  State<TodayHabitSection> createState() => _TodayHabitSectionState();
}

class _TodayHabitSectionState extends State<TodayHabitSection> {
  final Map<String, List<Map<String, dynamic>>> habitsByDate = {
    '2026-11-21': [
      {
        'title': 'Read 10 Pages',
        'category': 'Personal Growth',
        'duration': 20,
        'startHour': 7,
        'startMinute': 10,
        'completed': false,
      },
      {
        'title': 'Workout',
        'category': 'Health',
        'duration': 30,
        'startHour': 7,
        'startMinute': 30,
        'completed': false,
      },
      {
        'title': 'Learn Flutter',
        'category': 'Learning',
        'duration': 45,
        'startHour': 8,
        'startMinute': 0,
        'completed': false,
      },
    ],
    '2026-11-22': [
      {
        'title': 'Morning Walk',
        'category': 'Health',
        'duration': 30,
        'startHour': 6,
        'startMinute': 30,
        'completed': false,
      },
      {
        'title': 'Read a Book',
        'category': 'Personal Growth',
        'duration': 25,
        'startHour': 7,
        'startMinute': 0,
        'completed': false,
      },
    ],
  };

  // Warna berdasarkan kategori
  Color getCategoryColor(String category) {
    switch (category) {
      case 'Health':
        return Colors.green;

      case 'Personal Growth':
        return Colors.blue;

      case 'Learning':
        return Colors.orange;

      default:
        return Colors.white;
    }
  }

  // Menghitung waktu selesai berdasarkan waktu mulai + durasi
  TimeOfDay calculateEndTime(TimeOfDay startTime, int duration) {
    final totalMinutes =
        startTime.hour * 60 + startTime.minute + duration;

    return TimeOfDay(
      hour: (totalMinutes ~/ 60) % 24,
      minute: totalMinutes % 60,
    );
  }

  // Mengubah TimeOfDay menjadi format HH:mm
  String formatTime(TimeOfDay time) {
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');

    return '$hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    // Mengubah selectedDate menjadi key String
    final dateKey =
        '${widget.selectedDate.year}-${widget.selectedDate.month.toString().padLeft(2, '0')}-${widget.selectedDate.day.toString().padLeft(2, '0')}';

    // Mengambil habits berdasarkan tanggal yang dipilih
    final dailyHabits = habitsByDate[dateKey] ?? [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (dailyHabits.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'No habits scheduled for this day.',
              style: TextStyle(
                color: Colors.grey,
              ),
            ),
          ),

        ...List.generate(dailyHabits.length, (index) {
          final habit = dailyHabits[index];

          final isCompleted = habit['completed'] as bool;

          final categoryColor =
              getCategoryColor(habit['category']);

          final startTime = TimeOfDay(
            hour: habit['startHour'],
            minute: habit['startMinute'],
          );

          final endTime = calculateEndTime(
            startTime,
            habit['duration'],
          );

          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isCompleted
                      ? [
                          Colors.grey.shade100,
                          Colors.white,
                        ]
                      : [
                          categoryColor.withOpacity(0.12),
                          Colors.white,
                          categoryColor.withOpacity(0.04),
                        ],
                ),

                border: Border.all(
                  color: isCompleted
                      ? Colors.grey.shade300
                      : categoryColor.withOpacity(0.25),
                ),

                borderRadius: BorderRadius.circular(18),

                boxShadow: [
                  BoxShadow(
                    color: isCompleted
                        ? Colors.black.withOpacity(0.03)
                        : categoryColor.withOpacity(0.10),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),

              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          habit['title'],
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: isCompleted
                                ? Colors.grey
                                : Colors.black87,
                            decoration: isCompleted
                                ? TextDecoration.lineThrough
                                : TextDecoration.none,
                          ),
                        ),

                        const SizedBox(height: 6),

                        Text(
                          '${habit['category']} · ${habit['duration']} min',
                          style: TextStyle(
                            fontSize: 12,
                            color: isCompleted
                                ? Colors.grey
                                : Colors.grey.shade700,
                            decoration: isCompleted
                                ? TextDecoration.lineThrough
                                : TextDecoration.none,
                          ),
                        ),

                        const SizedBox(height: 10),

                        Row(
                          children: [
                            Icon(
                              Icons.access_time,
                              size: 16,
                              color: isCompleted
                                  ? Colors.grey
                                  : categoryColor,
                            ),

                            const SizedBox(width: 6),

                            Text(
                              '${formatTime(startTime)} – ${formatTime(endTime)}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: isCompleted
                                    ? Colors.grey
                                    : categoryColor,
                                decoration: isCompleted
                                    ? TextDecoration.lineThrough
                                    : TextDecoration.none,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(width: 12),

                  GestureDetector(
                    onTap: () {
                      setState(() {
                        habit['completed'] = !habit['completed'];
                      });
                    },

                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),

                      child: Icon(
                        isCompleted
                            ? Icons.check_circle
                            : Icons.circle_outlined,
                        key: ValueKey(isCompleted),
                        color: isCompleted
                            ? const Color.fromARGB(255, 82, 247, 16)
                            : Colors.grey,
                        size: 28,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}
