import 'dart:async';

import 'package:flutter/material.dart';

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
  static const _interval = Duration(seconds: 6);
  final _items = List<_Recommendation>.of(_recommendations)..shuffle();
  Timer? _timer;
  int _index = 0;
  bool _paused = false;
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
    if (_paused) {
      return;
    }
    _timer = Timer.periodic(_interval, (_) {
      final lifecycle = WidgetsBinding.instance.lifecycleState;
      if (!mounted ||
          !_allowAuto ||
          _dragging ||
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

  void _togglePause() {
    setState(() => _paused = !_paused);
    _restartTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reducedMotion =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    _allowAuto =
        !reducedMotion &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.of(context)?.isCurrent ?? true);
    final item = _items[_index];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Recommendation',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            IconButton(
              tooltip: reducedMotion
                  ? 'Auto-slide disabled by accessibility settings'
                  : (_paused ? 'Resume auto-slide' : 'Pause auto-slide'),
              onPressed: reducedMotion ? null : _togglePause,
              icon: Icon(
                _paused || reducedMotion
                    ? Icons.play_arrow_rounded
                    : Icons.pause_rounded,
              ),
            ),
          ],
        ),
        GestureDetector(
          onHorizontalDragStart: (_) {
            _dragging = true;
            _dragDistance = 0;
          },
          onHorizontalDragUpdate: (details) =>
              _dragDistance += details.delta.dx,
          onHorizontalDragCancel: () {
            _dragging = false;
            _restartTimer();
          },
          onHorizontalDragEnd: (details) {
            _dragging = false;
            final velocity = details.primaryVelocity ?? 0;
            if (_dragDistance.abs() >= 28 || velocity.abs() >= 150) {
              final direction = _dragDistance.abs() >= 28
                  ? _dragDistance
                  : velocity;
              _advance(direction < 0 ? 1 : -1);
            } else {
              _restartTimer();
            }
          },
          child: Container(
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              border: Border.all(color: colors.outlineVariant),
              borderRadius: BorderRadius.circular(14),
            ),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Previous recommendation',
                  onPressed: () => _advance(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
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
                            begin: const Offset(0.12, 0),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: ConstrainedBox(
                        key: ValueKey(_index),
                        constraints: const BoxConstraints(minHeight: 84),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(item.icon, color: colors.primary, size: 25),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.label,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: colors.primary,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    item.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    item.description,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Next recommendation',
                  onPressed: () => _advance(1),
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Semantics(
          label: 'Recommendation ${_index + 1} of ${_items.length}',
          child: ExcludeSemantics(
            child: Wrap(
              alignment: WrapAlignment.center,
              spacing: 4,
              runSpacing: 4,
              children: [
                for (var i = 0; i < _items.length; i++)
                  AnimatedContainer(
                    duration: reducedMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 180),
                    width: i == _index ? 14 : 5,
                    height: 5,
                    decoration: BoxDecoration(
                      color: i == _index
                          ? colors.primary
                          : colors.outlineVariant,
                      borderRadius: BorderRadius.circular(5),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
