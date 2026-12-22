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
        child: RepaintBoundary(
          child: ClipRect(
            child: AnimatedSwitcher(
              duration: reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 270),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              transitionBuilder: (child, animation) => AnimatedBuilder(
                animation: animation,
                child: child,
                builder: (context, w) {
                  final sign = animation.status == AnimationStatus.reverse
                      ? -_direction
                      : _direction;
                  return FractionalTranslation(
                    translation: Offset(sign * (1 - animation.value), 0),
                    child: w,
                  );
                },
              ),
              child: _Ticket(
                key: ValueKey(_index),
                item: item,
                number: _index,
                count: _items.length,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Ticket extends StatelessWidget {
  const _Ticket({
    super.key,
    required this.item,
    required this.number,
    required this.count,
  });
  final _Recommendation item;
  final int number, count;
  static const palettes = [
    [Color(0xffffb4c9), Color(0xffff92af), Color(0xffffa88c)],
    [Color(0xff94ead5), Color(0xffa4efcc), Color(0xffd3f3bd)],
    [Color(0xffc1b1ff), Color(0xffd1c4ff), Color(0xffffcef0)],
    [Color(0xffffbd82), Color(0xffffd58a), Color(0xffffe3a3)],
    [Color(0xff98ccff), Color(0xffaedbff), Color(0xffb3ede7)],
    [Color(0xffffae91), Color(0xffffbaad), Color(0xffffc3cf)],
  ];
  @override
  Widget build(BuildContext context) {
    const ink = Color(0xff241d28);
    return ClipPath(
      clipper: const _TicketEdge(),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: palettes[number % palettes.length],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        child: CustomPaint(
          foregroundPainter: const _Perforation(),
          child: Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 12, right: 17),
            child: Row(
              children: [
                SizedBox(
                  width: 62,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(item.icon, size: 26, color: ink),
                      const SizedBox(height: 4),
                      FittedBox(
                        child: Text(
                          '${(number + 1).toString().padLeft(2, "0")} / $count',
                          style: const TextStyle(
                            color: ink,
                            fontWeight: FontWeight.w700,
                            fontSize: 10,
                            letterSpacing: .45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 15),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Recommendation',
                        style: TextStyle(
                          color: ink,
                          fontSize: 11,
                          letterSpacing: .45,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        item.title,
                        style: const TextStyle(
                          color: ink,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          height: 1.35,
                        ),
                      ),
                      Text(
                        item.description,
                        style: const TextStyle(
                          color: ink,
                          fontSize: 12,
                          height: 1.4,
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
    );
  }
}

class _TicketEdge extends CustomClipper<Path> {
  const _TicketEdge();
  @override
  Path getClip(Size size) {
    final body = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(13)),
      );
    final holes = Path();
    for (final y in [0.0, size.height]) {
      holes.addOval(Rect.fromCircle(center: Offset(62, y), radius: 6));
    }
    for (final x in [0.0, size.width]) {
      for (double y = size.height / 2; y >= 12; y -= 10) {
        holes.addOval(Rect.fromCircle(center: Offset(x, y), radius: 2.5));
        if (y != size.height / 2) {
          holes.addOval(
            Rect.fromCircle(center: Offset(x, size.height - y), radius: 2.5),
          );
        }
      }
    }
    return Path.combine(PathOperation.difference, body, holes);
  }

  @override
  bool shouldReclip(_TicketEdge oldClipper) => false;
}

class _Perforation extends CustomPainter {
  const _Perforation();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xff514250)
      ..strokeWidth = 1.25;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(7),
        const Radius.circular(9),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = const Color(0xff5b4352)
        ..strokeWidth = .85,
    );
    for (double y = 10; y < size.height - 10; y += 7) {
      canvas.drawLine(Offset(62, y), Offset(62, y + 3.5), paint);
    }
  }

  @override
  bool shouldRepaint(_Perforation oldDelegate) => false;
}
