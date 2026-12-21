import 'package:flutter/material.dart';

import 'liquid_fill_container.dart';

class WeeklyDateSelector extends StatefulWidget {
  const WeeklyDateSelector({
    super.key,
    required this.selectedDate,
    required this.onDateSelected,
  });
  final DateTime selectedDate;
  final ValueChanged<DateTime> onDateSelected;

  @override
  State<WeeklyDateSelector> createState() => _WeeklyDateSelectorState();
}

class _WeeklyDateSelectorState extends State<WeeklyDateSelector>
    with SingleTickerProviderStateMixin {
  late DateTime _center = widget.selectedDate;
  late final AnimationController _slide = AnimationController(
    vsync: this,
    lowerBound: -1,
    upperBound: 1,
    value: 0,
  );
  DateTime _day(int n) =>
      DateTime(_center.year, _center.month, _center.day + n);
  DateTime _limit(DateTime value) => value.isBefore(DateTime(2020))
      ? DateTime(2020)
      : value.isAfter(DateTime(2100))
      ? DateTime(2100)
      : value;
  @override
  void dispose() {
    _slide.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant WeeklyDateSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    final date = widget.selectedDate;
    if (!DateUtils.isSameDay(date, oldWidget.selectedDate) &&
        (DateUtils.isSameDay(date, DateTime.now()) ||
            date.isBefore(_day(-2)) ||
            date.isAfter(_day(2)))) {
      _slide.value = 0;
      _center = date;
    }
  }

  Future<void> _move(int step) async {
    final next = _limit(_day(step * 5));
    if (next == _center) {
      step = 0;
    }
    if (!homeReducedMotion(context)) {
      await _slide.animateTo(
        -step.toDouble(),
        duration: const Duration(milliseconds: 230),
        curve: Curves.easeOutCubic,
      );
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _slide.value = 0;
      _center = next;
    });
    if (step != 0) {
      widget.onDateSelected(next);
    }
  }

  Widget _group(int page) {
    final local = MaterialLocalizations.of(context);
    return Row(
      children: List.generate(5, (index) {
        final date = _day(page * 5 + index - 2);
        final selected = DateUtils.isSameDay(widget.selectedDate, date);
        final label = Localizations.localeOf(context).languageCode == 'en'
            ? const [
                'Mon',
                'Tue',
                'Wed',
                'Thu',
                'Fri',
                'Sat',
                'Sun',
              ][date.weekday - 1]
            : local.narrowWeekdays[date.weekday % 7];
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2.5, vertical: 6),
            child: Semantics(
              button: true,
              selected: selected,
              label: local.formatFullDate(date),
              child: GestureDetector(
                onTap: _limit(date) != date
                    ? null
                    : () => widget.onDateSelected(date),
                child: AnimatedContainer(
                  duration: homeReducedMotion(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(15),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: selected
                          ? const [Color(0xFFFFAB45), Color(0xFFC65300)]
                          : const [Color(0xFF3B393B), Color(0xFF252426)],
                    ),
                    border: Border.all(
                      color: selected ? homeHighlight : const Color(0xFF484649),
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0xFF09090B),
                        blurRadius: 4,
                        offset: Offset(0, 3),
                      ),
                    ],
                  ),
                  alignment: Alignment.center,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: TextStyle(
                            fontSize: 11,
                            color: selected
                                ? const Color(0xFF25160B)
                                : const Color(0xFFD1CFCF),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${date.day}',
                          style: TextStyle(
                            color: selected
                                ? const Color(0xFF201309)
                                : Colors.white,
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _arrow(int step) => Semantics(
    button: true,
    child: Tooltip(
      message: step < 0 ? 'Previous five days' : 'Next five days',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _move(step),
        child: SizedBox(
          width: 40,
          height: 60,
          child: Icon(
            step < 0 ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
            color: homeHighlight,
          ),
        ),
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 72,
    child: LayoutBuilder(
      builder: (context, c) {
        final width = (c.maxWidth - 80).clamp(1.0, double.infinity);
        final previous = IgnorePointer(
          child: RepaintBoundary(child: _group(-1)),
        );
        final next = IgnorePointer(child: RepaintBoundary(child: _group(1)));
        return Row(
          children: [
            _arrow(-1),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (_) => _slide.stop(),
                onHorizontalDragUpdate: (d) {
                  _slide.value += d.delta.dx / width;
                },
                onHorizontalDragCancel: () => _move(0),
                onHorizontalDragEnd: (d) {
                  final speed = d.primaryVelocity ?? 0;
                  _move(
                    speed.abs() > 360
                        ? -speed.sign.toInt()
                        : _slide.value.abs() * width >= 28
                        ? -_slide.value.sign.toInt()
                        : 0,
                  );
                },
                child: ClipRect(
                  child: AnimatedBuilder(
                    animation: _slide,
                    child: RepaintBoundary(child: _group(0)),
                    builder: (context, child) => Stack(
                      fit: StackFit.expand,
                      clipBehavior: Clip.none,
                      children: [
                        Transform.translate(
                          offset: Offset(_slide.value * width, 0),
                          child: child,
                        ),
                        if (_slide.value != 0)
                          Transform.translate(
                            offset: Offset(
                              (_slide.value - _slide.value.sign) * width,
                              0,
                            ),
                            child: _slide.value < 0 ? next : previous,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            _arrow(1),
          ],
        );
      },
    ),
  );
}
