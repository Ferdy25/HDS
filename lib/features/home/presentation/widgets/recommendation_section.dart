import 'dart:async';
import 'dart:math' as math;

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
  const RecommendationSection({super.key, this.hasPlans = true});
  final bool hasPlans;

  @override
  State<RecommendationSection> createState() => _RecommendationSectionState();
}

class _RecommendationSectionState extends State<RecommendationSection> {
  static const _interval = Duration(seconds: 5);
  final _items = List<_Recommendation>.of(_recommendations)..shuffle();
  Timer? _timer;
  int _index = 0;
  double _direction = 1;
  bool _allowAuto = false;
  bool _dragging = false;
  double _dragDistance = 0;

  @override
  void initState() {
    super.initState();
    _prioritize();
    _restartTimer();
  }

  void _prioritize() {
    final hour = DateTime.now().hour;
    final first = !widget.hasPlans
        ? (hour >= 18 ? 'Prepare tomorrow' : 'Two-minute habit')
        : hour < 11
        ? 'Plan your day'
        : hour < 17
        ? 'Take a short reset'
        : 'Reflect on your day';
    final index = _items.indexWhere((item) => item.title == first);
    if (index > 0) _items.insert(0, _items.removeAt(index));
  }

  @override
  void didUpdateWidget(RecommendationSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hasPlans != widget.hasPlans) {
      _index = 0;
      _prioritize();
      _restartTimer();
    }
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
    setState(() {
      _direction = delta.sign.toDouble();
      _index = (_index + delta) % _items.length;
    });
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
      onIncrease: () => _advance(1),
      onDecrease: () => _advance(-1),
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
        behavior: HitTestBehavior.opaque,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Recommendation',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 8),
            LayoutBuilder(
              builder: (context, box) {
                final width = math.min(290.0, box.maxWidth * .93);
                const gap = 10.0;
                final visible = math.min(
                  3,
                  math.max(1, ((box.maxWidth + gap) / (width + gap)).ceil()),
                );
                final height =
                    136.0 +
                    math.max(
                          0.0,
                          MediaQuery.textScalerOf(context).scale(14) - 14,
                        ) *
                        13;
                return SizedBox(
                  height: height,
                  child: RepaintBoundary(
                    child: ClipRect(
                      child: AnimatedSwitcher(
                        duration: reducedMotion
                            ? Duration.zero
                            : const Duration(milliseconds: 270),
                        switchInCurve: Curves.easeOutCubic,
                        switchOutCurve: Curves.easeInCubic,
                        transitionBuilder: (child, animation) =>
                            AnimatedBuilder(
                              animation: animation,
                              child: child,
                              builder: (_, w) {
                                final sign =
                                    animation.status == AnimationStatus.reverse
                                    ? -_direction
                                    : _direction;
                                return FractionalTranslation(
                                  translation: Offset(
                                    sign * (1 - animation.value) * .42,
                                    0,
                                  ),
                                  child: FadeTransition(
                                    opacity: animation,
                                    child: w,
                                  ),
                                );
                              },
                            ),
                        child: OverflowBox(
                          key: ValueKey((_index, visible, width)),
                          alignment: Alignment.centerLeft,
                          minWidth: width * visible + gap * (visible - 1),
                          maxWidth: width * visible + gap * (visible - 1),
                          child: Row(
                            children: [
                              for (
                                int offset = 0;
                                offset < visible;
                                offset++
                              ) ...[
                                if (offset != 0) const SizedBox(width: gap),
                                SizedBox(
                                  key: ValueKey('recommendation-card-$offset'),
                                  width: width,
                                  height: height,
                                  child: _PhotoCard(
                                    item:
                                        _items[(_index + offset) %
                                            _items.length],
                                    number: (_index + offset) % _items.length,
                                    count: _items.length,
                                    width: width,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoCard extends StatelessWidget {
  const _PhotoCard({
    required this.item,
    required this.number,
    required this.count,
    required this.width,
  });
  final _Recommendation item;
  final int number, count;
  final double width;

  @override
  Widget build(BuildContext context) {
    final index = _recommendations.indexOf(item);
    const tones = <Color>[
      Color(0xff58432e),
      Color(0xff514533),
      Color(0xff304b35),
      Color(0xff574632),
      Color(0xff3e4c3b),
      Color(0xff36533b),
      Color(0xff3e4c3b),
      Color(0xff5b4937),
      Color(0xff604633),
      Color(0xff504b36),
      Color(0xff3d4943),
      Color(0xff57503d),
    ];
    final tone = tones[index];
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: tone,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: width * .34,
              child: Image.asset(
                'assets/recommendations/$index.jpg',
                fit: BoxFit.cover,
                cacheWidth: 260,
                errorBuilder: (_, error, stack) => Center(
                  child: Icon(item.icon, color: Colors.white, size: 30),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(11, 9, 10, 9),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xfff1e8d4),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14,
                        height: 1.2,
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: Text(
                          item.description,
                          maxLines: 5,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            height: 1.22,
                            color: Color(0xfff1e8d4),
                          ),
                        ),
                      ),
                    ),
                    Text(
                      '${(number + 1).toString().padLeft(2, '0')} / ${count.toString().padLeft(2, '0')}',
                      style: const TextStyle(
                        fontSize: 10,
                        color: Color(0xfff1e8d4),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
