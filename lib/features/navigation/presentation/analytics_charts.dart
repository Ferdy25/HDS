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
    final accent = _accent(widget.category);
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
      border: Border.all(color: color),
      borderRadius: BorderRadius.circular(14),
      boxShadow: const [
        BoxShadow(color: Colors.black54, blurRadius: 12, offset: Offset(0, 5)),
      ],
    ),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );
}

class _Categories extends StatefulWidget {
  const _Categories({super.key, required this.period});
  final ActivityPeriod period;
  @override
  State<_Categories> createState() => _CategoriesState();
}

class _CategoriesState extends State<_Categories> {
  String? hover, pin;
  void change(String? name, {bool tap = false}) {
    if (!tap && hover == name) return;
    setState(() {
      if (tap) {
        pin = pin == name ? null : name;
        hover = null;
      } else {
        hover = name;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.period.categories;
    final names = data.keys.toList()
      ..sort((a, b) {
        final cmp = data[b]!.count.compareTo(data[a]!.count);
        return cmp == 0 ? a.compareTo(b) : cmp;
      });
    final total = data.values.fold<int>(0, (n, v) => n + v.count);
    final active = hover ?? pin;
    final detail = data[active];
    final portions = [
      for (final name in names) (data[name]!.count / total, _accent(name)),
    ];
    return _card([
      Visibility(
        visible: detail == null,
        maintainSize: true,
        maintainState: true,
        maintainAnimation: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Activity by category', style: _title),
            const SizedBox(height: 5),
            Text(
              'All categories · Last ${widget.period.length} days',
              style: _soft,
            ),
          ],
        ),
      ),
      if (total == 0)
        const SizedBox(
          height: 138,
          child: Center(
            child: Text('No recorded outcomes in this period.', style: _soft),
          ),
        )
      else ...[
        const SizedBox(height: 13),
        LayoutBuilder(
          builder: (context, c) {
            final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
            final sideBySide = c.maxWidth >= 308 * scale;
            final size = sideBySide ? math.min(c.maxWidth * .45, 196.0) : 176.0;
            String? hit(Offset pos) {
              final v = pos - Offset(size / 2, size / 2);
              if (v.distance > size / 2 || v.distance < size * .23) return null;
              var t = ((v.direction + math.pi / 2) / (2 * math.pi)) % 1;
              for (int i = 0; i < names.length; i++) {
                t -= portions[i].$1;
                if (t < 0) return names[i];
              }
              return names.last;
            }

            final ring = MouseRegion(
              onHover: (e) => change(hit(e.localPosition)),
              onExit: (_) => change(null),
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                key: const ValueKey('category-ring'),
                behavior: HitTestBehavior.opaque,
                onTapUp: (e) => change(hit(e.localPosition), tap: true),
                child: SizedBox.square(
                  dimension: size,
                  child: CustomPaint(
                    painter: _Ring(portions, names.indexOf(active ?? '')),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '$total',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: hdsInk,
                              fontSize: 25,
                            ),
                          ),
                          const Text('recorded', style: _soft),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
            final legend = Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final name in names)
                  MouseRegion(
                    onEnter: (_) => change(name),
                    onExit: (_) => change(null),
                    child: InkWell(
                      key: ValueKey('category-$name'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => change(name, tap: true),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 42),
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        child: Row(
                          children: [
                            Icon(Icons.circle, size: 10, color: _accent(name)),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                name,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: active == name
                                      ? _accent(name)
                                      : hdsInk,
                                ),
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              _percent(data[name]!.count, total),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                                color: hdsMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            );
            return TapRegion(
              onTapOutside: (_) => change(null, tap: true),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Column(
                    children: [
                      if (sideBySide)
                        Row(
                          children: [
                            ring,
                            const SizedBox(width: 12),
                            Expanded(child: legend),
                          ],
                        )
                      else ...[
                        ring,
                        const SizedBox(height: 8),
                        legend,
                      ],
                      const SizedBox(height: 6),
                      const Text(
                        'Tap a segment or category for details',
                        style: _soft,
                      ),
                    ],
                  ),
                  if (detail != null)
                    Positioned(
                      top: -57 * scale,
                      left: 0,
                      right: 0,
                      child: IgnorePointer(
                        child: _Tip(
                          color: _accent(active),
                          children: [
                            Wrap(
                              spacing: 10,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  active!,
                                  style: TextStyle(
                                    color: _accent(active),
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '${detail.done}/${detail.count} completed  ·  ${_percent(detail.done, detail.count)}',
                                  style: _title.copyWith(fontSize: 14),
                                ),
                              ],
                            ),
                            Text(
                              '${detail.measurable == 0 ? '—' : '${detail.minutes} min'} timed  ·  ${detail.planned} min planned',
                              style: _soft,
                            ),
                            if (detail.measurable > 0 &&
                                detail.measurable != detail.planned)
                              Text(
                                'Timed goal: ${detail.measurable} min · ${_percent(detail.minutes, detail.measurable)}',
                                style: _soft,
                              ),
                            if (detail.unmeasured != 0)
                              Text(
                                '${detail.unmeasured} without measured time',
                                style: _soft,
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    ]);
  }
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
