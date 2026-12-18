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

class _WeeklyDateSelectorState extends State<WeeklyDateSelector> {
  late DateTime _center = widget.selectedDate;
  double _dragDistance = 0;
  DateTime _day(int offset) =>
      DateTime(_center.year, _center.month, _center.day + offset);
  bool _same(DateTime a, DateTime b) => DateUtils.isSameDay(a, b);

  @override
  void didUpdateWidget(covariant WeeklyDateSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_same(oldWidget.selectedDate, widget.selectedDate) &&
        (_same(widget.selectedDate, DateTime.now()) ||
            !List.generate(
              5,
              (i) => _day(i - 2),
            ).any((d) => _same(d, widget.selectedDate)))) {
      _center = widget.selectedDate;
    }
  }

  @override
  Widget build(BuildContext context) {
    final local = MaterialLocalizations.of(context);
    final selected = List.generate(
      5,
      (i) => _day(i - 2),
    ).indexWhere((d) => _same(d, widget.selectedDate));
    final motion = homeReducedMotion(context)
        ? Duration.zero
        : const Duration(milliseconds: 320);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) => _dragDistance = 0,
      onHorizontalDragUpdate: (details) => _dragDistance += details.delta.dx,
      onHorizontalDragCancel: () => _dragDistance = 0,
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        final distance = _dragDistance;
        _dragDistance = 0;
        if (distance.abs() < 28 && velocity.abs() < 120) {
          return;
        }
        final direction = distance.abs() >= 28 ? distance : velocity;
        final candidate = _day(direction < 0 ? 5 : -5);
        final first = DateTime(2020);
        final last = DateTime(2100);
        final next = candidate.isBefore(first)
            ? first
            : candidate.isAfter(last)
            ? last
            : candidate;
        if (_same(next, _center)) {
          return;
        }
        setState(() => _center = next);
        widget.onDateSelected(next);
      },
      child: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF35373B), homeGlass],
          ),
          border: Border.all(color: const Color(0xFF454547)),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final cell = constraints.maxWidth / 5;
            return Stack(
              children: [
                if (selected >= 0)
                  AnimatedPositioned(
                    duration: motion,
                    curve: Curves.easeInOutCubic,
                    left: cell * selected + 3,
                    width: cell - 6,
                    top: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(15),
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [homeHighlight, Color(0xFFB75100)],
                        ),
                        border: Border.all(color: homeHighlight),
                      ),
                    ),
                  ),
                Row(
                  children: List.generate(5, (i) {
                    final date = _day(i - 2);
                    final day = local.narrowWeekdays[(date.weekday % 7)];
                    // MaterialLocalizations supplies localized full dates; short weekday labels are derived using its weekday ordering.
                    final weekday = local
                        .formatMediumDate(date)
                        .split(RegExp(r'[, ]'))
                        .first;
                    final weekdayLabel =
                        Localizations.localeOf(context).languageCode == 'en'
                        ? const [
                            'Mon',
                            'Tue',
                            'Wed',
                            'Thu',
                            'Fri',
                            'Sat',
                            'Sun',
                          ][date.weekday - 1]
                        : (weekday.length <= 4 ? weekday : day);
                    return Expanded(
                      child: Semantics(
                        selected: i == selected,
                        label: local.formatFullDate(date),
                        button: true,
                        child: InkWell(
                          onTap:
                              date.isBefore(DateTime(2020)) ||
                                  date.isAfter(DateTime(2100))
                              ? null
                              : () {
                                  if (_same(date, DateTime.now())) {
                                    setState(() => _center = date);
                                  }
                                  widget.onDateSelected(date);
                                },
                          borderRadius: BorderRadius.circular(15),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 5,
                              horizontal: 1,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  weekdayLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: i == selected
                                        ? Colors.white
                                        : const Color(0xFFC4C4C4),
                                    fontSize: 11,
                                  ),
                                ),
                                Text(
                                  '${date.day}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
