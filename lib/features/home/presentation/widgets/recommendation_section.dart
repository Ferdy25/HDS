import 'package:flutter/material.dart';

class RecommendationSection extends StatefulWidget {
  const RecommendationSection({super.key});
  @override
  State<RecommendationSection> createState() => _RecommendationSectionState();
}

class _RecommendationSectionState extends State<RecommendationSection> {
  int index = 0;
  static const suggestions = [
    ('Morning Exercise', '15–30 minutes', Icons.directions_run),
    ('Read a Book', '10–20 minutes', Icons.menu_book_outlined),
    ('Plan Your Day', '5–10 minutes', Icons.event_note_outlined),
  ];
  @override
  Widget build(BuildContext context) {
    final item = suggestions[index];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Recommended Habit',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (c) => AlertDialog(
                  title: const Text('Habit suggestions'),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final s in suggestions)
                        ListTile(
                          leading: Icon(s.$3),
                          title: Text(s.$1),
                          subtitle: Text(s.$2),
                        ),
                    ],
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(c),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ),
              child: const Text(
                'See All',
                style: TextStyle(
                  color: Color(0xFFF68B13),
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        Row(
          children: [
            IconButton(
              onPressed: () => setState(
                () => index =
                    (index + suggestions.length - 1) % suggestions.length,
              ),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x0C332211),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: const Color(0xFFFFE7DD),
                      child: Icon(item.$3, color: const Color(0xFFF26848)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.$1,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(item.$2, style: const TextStyle(fontSize: 11)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            IconButton(
              onPressed: () =>
                  setState(() => index = (index + 1) % suggestions.length),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < suggestions.length; i++)
              Container(
                width: 6,
                height: 6,
                margin: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i == index
                      ? const Color(0xFFF68B13)
                      : Colors.grey.shade300,
                ),
              ),
          ],
        ),
      ],
    );
  }
}
