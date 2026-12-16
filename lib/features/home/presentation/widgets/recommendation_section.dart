import 'dart:async';

import 'package:flutter/material.dart';

import 'liquid_fill_container.dart';

enum _RecommendationKind { habit, activity, tip }

class _Recommendation {
  const _Recommendation(this.kind, this.title, this.description, this.icon);

  final _RecommendationKind kind;
  final String title;
  final String description;
  final IconData icon;

  String get label => switch (kind) {
    _RecommendationKind.habit => 'Habit',
    _RecommendationKind.activity => 'Activity',
    _RecommendationKind.tip => 'Productivity tip',
  };
}

const _recommendations = <_Recommendation>[
  _Recommendation(
    _RecommendationKind.habit,
    'Two-minute habit',
    'Start with a small, repeatable action.',
    Icons.track_changes,
  ),
  _Recommendation(
    _RecommendationKind.habit,
    'Plan your day',
    '5–10 minutes · Planning',
    Icons.event_note_outlined,
  ),
  _Recommendation(
    _RecommendationKind.habit,
    'Morning exercise',
    '15–30 minutes · Health',
    Icons.directions_walk,
  ),
  _Recommendation(
    _RecommendationKind.habit,
    'Read a book',
    '10–20 minutes · Personal growth',
    Icons.menu_book_outlined,
  ),
  _Recommendation(
    _RecommendationKind.activity,
    'Clear your workspace',
    'Remove distractions before your next task.',
    Icons.cleaning_services_outlined,
  ),
  _Recommendation(
    _RecommendationKind.activity,
    'Take a short reset',
    'Stretch or walk for a few minutes.',
    Icons.directions_walk,
  ),
  _Recommendation(
    _RecommendationKind.activity,
    'Take a screen-free break',
    'Step away from your phone for a few minutes.',
    Icons.self_improvement,
  ),
  _Recommendation(
    _RecommendationKind.activity,
    'Prepare tomorrow',
    'Lay out what you need for your next activity.',
    Icons.event_available,
  ),
  _Recommendation(
    _RecommendationKind.activity,
    'Reflect on your day',
    'Optional: write a short note about what worked.',
    Icons.edit_note,
  ),
  _Recommendation(
    _RecommendationKind.tip,
    'Make habits easier to start',
    'Choose a small, specific first step.',
    Icons.lightbulb_outline,
  ),
  _Recommendation(
    _RecommendationKind.tip,
    'Reduce interruptions',
    'Silence unnecessary notifications during focus time.',
    Icons.notifications_off_outlined,
  ),
  _Recommendation(
    _RecommendationKind.tip,
    'Plan for recovery',
    'Adjust the next opportunity after a missed habit.',
    Icons.refresh,
  ),
];

class RecommendationSection extends StatefulWidget {
  const RecommendationSection({super.key});

  @override
  State<RecommendationSection> createState() => _RecommendationSectionState();
}

class _RecommendationSectionState extends State<RecommendationSection> {
  static const _interval = Duration(seconds: 5);
  final _items = List<_Recommendation>.of(_recommendations)..shuffle();
  Timer? _timer;
  int _index = 0;
  bool _allowAuto = false;
  bool _dragging = false;
  double _dragDistance = 0;

  @override
  void initState() {
    super.initState();
    _restartTimer();
  }

  void _restartTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(_interval, (_) {
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (!mounted ||
          !_allowAuto ||
          _dragging ||
          !homeRegionVisible(context) ||
          !(ModalRoute.of(context)?.isCurrent ?? true) ||
          (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
        return;
      }
      _advance(1, manual: false);
    });
  }

  void _advance(int delta, {bool manual = true}) {
    if (!mounted) {
      return;
    }
    setState(() => _index = (_index + delta) % _items.length);
    if (manual) {
      _restartTimer();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reducedMotion = homeReducedMotion(context);
    _allowAuto =
        !reducedMotion &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    final item = _items[_index];
    return Semantics(
      label: 'Recommendation ${_index + 1} of ${_items.length}: ${item.label}',
      child: GestureDetector(
        onHorizontalDragStart: (_) {
          _dragging = true;
          _dragDistance = 0;
        },
        onHorizontalDragUpdate: (details) => _dragDistance += details.delta.dx,
        onHorizontalDragCancel: () {
          _dragging = false;
          _restartTimer();
        },
        onHorizontalDragEnd: (details) {
          _dragging = false;
          final velocity = details.primaryVelocity ?? 0;
          if (_dragDistance.abs() >= 28 || velocity.abs() >= 150) {
            _advance(
              (_dragDistance.abs() >= 28 ? _dragDistance : velocity) < 0
                  ? 1
                  : -1,
            );
          } else {
            _restartTimer();
          }
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: homeGlass,
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: const Color(0xFF424244)),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.auto_awesome_outlined,
                color: homeHighlight,
                size: 23,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ClipRect(
                  child: AnimatedSwitcher(
                    duration: reducedMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 280),
                    transitionBuilder: (child, animation) => FadeTransition(
                      opacity: animation,
                      child: SlideTransition(
                        position: Tween<Offset>(
                          begin: const Offset(.12, 0),
                          end: Offset.zero,
                        ).animate(animation),
                        child: child,
                      ),
                    ),
                    child: Column(
                      key: ValueKey(_index),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Recommendation',
                          style: TextStyle(
                            color: homeHighlight,
                            fontWeight: FontWeight.w600,
                            fontSize: 11,
                          ),
                        ),
                        Text(
                          item.title,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          item.description,
                          style: const TextStyle(
                            color: Color(0xFFD0D0D0),
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
