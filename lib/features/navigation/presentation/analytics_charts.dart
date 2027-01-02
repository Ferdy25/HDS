part of 'analytics_dashboard.dart';

class _Trend extends StatefulWidget {
  const _Trend({
    super.key,
    required this.period,
    required this.category,
    required this.onCategory,
    required this.metric,
    required this.onMetric,
  });
  final ActivityPeriod period;
  final String? category;
  final ValueChanged<String?> onCategory;
  final int metric;
  final ValueChanged<int> onMetric;
  @override
  State<_Trend> createState() => _TrendState();
}

class _TrendState extends State<_Trend> {
  int get metric => widget.metric;
  int? point;
  void select(int? index) {
    if (point != index) setState(() => point = index);
  }

  @override
  Widget build(BuildContext context) {
    final period = widget.period;
    final selected = period.selected;
    final cats = period.categories.keys.toList()..sort();
    const accent = _orangeV3;
    final values = [
      for (final d in period.daily) metric == 0 ? d.done : d.minutes,
    ];
    final maxY = values.fold(0, math.max);
    final step = math.max(1, (maxY / 4).ceil());
    final text = metric == 0 ? '${selected.done}' : '${selected.minutes}';
    final unit = metric == 0 ? 'completed' : 'min recorded';
    final pick = PopupMenuButton<String>(
      tooltip: 'Filter trend by category',
      color: const Color(0xff30313a),
      initialValue: widget.category ?? '',
      onSelected: (v) {
        select(null);
        widget.onCategory(v.isEmpty ? null : v);
      },
      itemBuilder: (_) => [
        for (final name in ['', ...cats])
          PopupMenuItem(
            value: name,
            child: Text(name.isEmpty ? 'All Categories' : name),
          ),
      ],
      child: Container(
        constraints: const BoxConstraints(maxWidth: 174, minHeight: 44),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                widget.category ?? 'All Categories',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: accent,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            Icon(Icons.keyboard_arrow_down_rounded, size: 20, color: accent),
          ],
        ),
      ),
    );
    return _card([
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          const Text('Daily trend', style: _title),
          pick,
        ],
      ),
      const SizedBox(height: 6),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        spacing: 8,
        runSpacing: 6,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                text,
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                  color: accent,
                ),
              ),
              const SizedBox(width: 6),
              Text(unit, style: _soft),
            ],
          ),
          _SwitchRow(
            labels: const ['Done', 'Minutes'],
            index: metric,
            onChange: widget.onMetric,
          ),
        ],
      ),
      const SizedBox(height: 14),
      if (selected.count == 0 || metric == 1 && selected.measurable == 0)
        SizedBox(
          height: 166,
          child: Center(
            child: Text(
              selected.count == 0
                  ? 'No recorded outcomes in this period.'
                  : 'No timed activity recorded.',
              style: _soft,
            ),
          ),
        )
      else
        LayoutBuilder(
          builder: (context, c) {
            final width = c.maxWidth;
            const left = 34.0, right = 9.0;
            final dx = (width - left - right) / (values.length - 1);
            int hit(Offset p) =>
                ((p.dx - left) / dx).round().clamp(0, values.length - 1);
            final i = point;
            final count = width > 440
                ? 7
                : width < 260
                ? 3
                : 4;
            final tipWidth = math.min(196.0, width);
            return TapRegion(
              onTapOutside: (_) => select(null),
              child: MouseRegion(
                onHover: (e) => select(hit(e.localPosition)),
                onExit: (_) => select(null),
                child: GestureDetector(
                  key: const ValueKey('trend-plot'),
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (e) => select(hit(e.localPosition)),
                  onHorizontalDragStart: (e) => select(hit(e.localPosition)),
                  onHorizontalDragUpdate: (e) => select(hit(e.localPosition)),
                  child: Semantics(
                    label: 'Daily $unit',
                    value: [
                      for (int j = 0; j < values.length; j++)
                        '${_date(period.start.add(Duration(days: j)))} ${values[j]}',
                    ].join(', '),
                    child: SizedBox(
                      height: 170,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned(
                            left: left,
                            right: right,
                            top: 9,
                            bottom: 31,
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: _Line(values, step * 4, accent, i),
                              ),
                            ),
                          ),
                          for (var y = 0; y <= 4; y++)
                            Positioned(
                              top: y * 32.5,
                              left: 0,
                              width: 30,
                              height: 18,
                              child: Align(
                                alignment: Alignment.centerLeft,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    '${(4 - y) * step}',
                                    style: _soft,
                                  ),
                                ),
                              ),
                            ),
                          for (int tick = 0; tick < count; tick++)
                            Builder(
                              builder: (_) {
                                final j =
                                    ((values.length - 1) * tick / (count - 1))
                                        .round();
                                return Positioned(
                                  left: (left + dx * j - 22).clamp(
                                    0,
                                    width - 46,
                                  ),
                                  bottom: 0,
                                  width: 46,
                                  height: 18,
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      _date(
                                        period.start.add(Duration(days: j)),
                                      ),
                                      style: _soft,
                                    ),
                                  ),
                                );
                              },
                            ),
                          if (i != null)
                            Positioned(
                              left: (left + i * dx - tipWidth / 2).clamp(
                                0,
                                width - tipWidth,
                              ),
                              width: tipWidth,
                              top: values[i] > step * 2 ? 76 : 0,
                              child: IgnorePointer(
                                child: _Tip(
                                  color: accent,
                                  children: [
                                    Text(
                                      _date(
                                        period.start.add(Duration(days: i)),
                                      ),
                                      style: TextStyle(
                                        color: accent,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13,
                                      ),
                                    ),
                                    Text(
                                      '${period.daily[i].done}/${period.daily[i].count} done  ·  ${period.daily[i].unmeasured > 0 && period.daily[i].measurable == 0 ? '—' : '${period.daily[i].minutes} min'}',
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: hdsInk,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      if (metric == 1 && selected.unmeasured > 0)
        Text(
          '${selected.unmeasured} manual completions without a duration excluded.',
          style: _soft,
        ),
    ]);
  }
}

class _Line extends CustomPainter {
  const _Line(this.values, this.max, this.color, this.point);
  final List<int> values;
  final int max;
  final Color color;
  final int? point;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final paint = Paint()
      ..color = const Color(0xff393b44)
      ..strokeWidth = 1;
    for (int k = 0; k <= 4; k++) {
      canvas.drawLine(Offset(0, h * k / 4), Offset(w, h * k / 4), paint);
    }
    Offset pos(int i) =>
        Offset(i * w / (values.length - 1), h - h * values[i] / max);
    final line = Path()..moveTo(0, pos(0).dy);
    for (int i = 1; i < values.length; i++) {
      final p = pos(i - 1), q = pos(i);
      final mid = (p.dx + q.dx) / 2;
      line.cubicTo(mid, p.dy, mid, q.dy, q.dx, q.dy);
    }
    final area = Path.from(line)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color.lerp(_surface, color, .44)!,
            Color.lerp(_surface, color, .03)!,
          ],
        ).createShader(Offset.zero & size),
    );
    canvas.drawPath(
      line,
      Paint()
        ..color = color
        ..strokeWidth = 2.6
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round,
    );
    for (int i = 0; i < values.length; i++) {
      if (i != point && i != values.length - 1 && values.length > 7) continue;
      final p = pos(i);
      if (point == i) {
        canvas.drawLine(Offset(p.dx, 0), Offset(p.dx, h), paint..color = color);
      }
      canvas.drawCircle(p, i == point ? 7 : 4, Paint()..color = color);
      canvas.drawCircle(p, i == point ? 3.5 : 2, Paint()..color = _surface);
    }
  }

  @override
  bool shouldRepaint(_Line old) =>
      old.values != values ||
      old.point != point ||
      old.color != color ||
      old.max != max;
}

class _Tip extends StatelessWidget {
  const _Tip({required this.color, required this.children});
  final Color color;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: const Color(0xff101116),
      borderRadius: BorderRadius.circular(14),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );
}

class _Categories extends StatelessWidget {
  const _Categories({super.key, required this.period});
  final ActivityPeriod period;
  @override
  Widget build(BuildContext context) {
    final names = period.categories.keys.toList()..sort();
    final total = period.categories.values.fold<int>(0, (n, v) => n + v.count);
    final portions = [
      for (final name in names)
        (period.categories[name]!.count / total, _accent(name)),
    ];
    void open(String? selected) {
      Widget detail(BuildContext c) => SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Category Details', style: _title),
            for (final name in [
              ?selected,
              ...names.where((n) => n != selected),
            ]) ...[
              const SizedBox(height: 14),
              Text(name, style: _title.copyWith(color: _accent(name))),
              Builder(
                builder: (_) {
                  final d = period.categories[name]!;
                  return Text(
                    '${d.done}/${d.count} completed · ${_percent(d.done, d.count)}\n${d.minutes} min timed · ${d.planned} min planned\nMissed: ${d.missed} · Skipped: ${d.skipped} · Failed: ${d.failed}\n${d.unmeasured} without measured time',
                    style: _soft,
                  );
                },
              ),
            ],
            if (names.isEmpty)
              const Text('No recorded outcomes in this period.', style: _soft),
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      if (MediaQuery.sizeOf(context).width >= 760) {
        showDialog<void>(
          context: context,
          builder: (c) => Dialog(
            backgroundColor: _surface,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: detail(c),
            ),
          ),
        );
      } else {
        showModalBottomSheet<void>(
          context: context,
          backgroundColor: _surface,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (c) => SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(c).height * .72,
              ),
              child: detail(c),
            ),
          ),
        );
      }
    }

    return Column(
      children: [
        InkWell(
          onTap: () => open(null),
          child: const Text(
            'Activity by category ›',
            style: _title,
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: 10),
        if (total == 0)
          const Text(
            'No recorded outcomes',
            style: _soft,
            textAlign: TextAlign.center,
          )
        else
          LayoutBuilder(
            builder: (_, c) {
              final size = math.min(c.maxWidth, 82.0);
              return GestureDetector(
                key: const ValueKey('category-ring'),
                onTapUp: (e) {
                  var t =
                      (((e.localPosition - Offset(size / 2, size / 2))
                                  .direction +
                              math.pi / 2) /
                          (math.pi * 2)) %
                      1;
                  String? name;
                  for (var i = 0; i < names.length; i++) {
                    t -= portions[i].$1;
                    if (t < 0) {
                      name = names[i];
                      break;
                    }
                  }
                  open(name);
                },
                child: SizedBox.square(
                  dimension: size,
                  child: CustomPaint(painter: _CategoryPie(portions)),
                ),
              );
            },
          ),
      ],
    );
  }
}

class _CategoryPie extends CustomPainter {
  const _CategoryPie(this.portions);
  final List<(double, Color)> portions;
  @override
  void paint(Canvas canvas, Size size) {
    var start = -math.pi / 2;
    for (final entry in portions) {
      final sweep = entry.$1 * math.pi * 2;
      canvas.drawArc(
        Offset.zero & size,
        start + .012,
        math.max(0, sweep - .024),
        true,
        Paint()..color = entry.$2,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_CategoryPie oldDelegate) =>
      oldDelegate.portions != portions;
}

class _Ring extends CustomPainter {
  const _Ring(this.items, this.active);
  final List<(double, Color)> items;
  final int active;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.width * .36;
    var start = -math.pi / 2;
    for (int i = 0; i < items.length; i++) {
      final arc = items[i].$1 * math.pi * 2;
      final gap = items.length == 1 ? 0.0 : math.min(.045, arc * .18);
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * (i == active ? .225 : .18)
        ..color = active < 0 || active == i
            ? items[i].$2
            : Color.lerp(_surface, items[i].$2, .6)!;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: r),
        start + gap / 2,
        arc - gap,
        false,
        paint,
      );
      start += arc;
    }
  }

  @override
  bool shouldRepaint(_Ring old) => items != old.items || active != old.active;
}
