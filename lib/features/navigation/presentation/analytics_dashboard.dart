import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/database/hds_database.dart';
import '../../home/presentation/widgets/hds_dark_theme.dart';
import 'analytics_data.dart';
import 'screen_time_panel.dart';

part 'analytics_charts.dart';

const _surface = Color(0xff202126);
const _edge = Color(0xff33353c);
const _cool = Color(0xff76ddff);
const _mint = Color(0xff64e6b0);
const _lavender = Color(0xffbc9bff);
const _soft = TextStyle(fontSize: 12, color: hdsMuted, height: 1.4);
const _title = TextStyle(
  fontWeight: FontWeight.w700,
  fontSize: 16,
  color: hdsInk,
);
const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];
String _date(DateTime date) => '${date.day} ${_months[date.month - 1]}';
String _percent(int n, int d) => d == 0 ? '—' : '${(n * 100 / d).round()}%';
String _time(int n) => n < 60 ? '$n min' : '${n ~/ 60}h ${n % 60}m';
String _days(int n) => n == 1 ? '1 day' : '$n days';
Color _accent(String? c) => switch (c) {
  'Work' => _cool,
  'Health' => const Color(0xffff859e),
  'Learning' => _lavender,
  'Personal Growth' => _mint,
  'Productivity' => const Color(0xffffcd64),
  null => homeHighlight,
  _ => const Color(0xff56d7d6),
};

Widget _card(List<Widget> items, {Key? key}) => Container(
  key: key,
  width: double.infinity,
  padding: const EdgeInsets.all(16),
  decoration: BoxDecoration(
    color: _surface,
    borderRadius: BorderRadius.circular(22),
    border: Border.all(color: _edge),
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: items,
  ),
);

class AnalyticsDashboard extends StatefulWidget {
  const AnalyticsDashboard({super.key, required this.rows});
  final List<HabitOccurrence> rows;
  @override
  State<AnalyticsDashboard> createState() => _AnalyticsDashboardState();
}

class _AnalyticsDashboardState extends State<AnalyticsDashboard>
    with WidgetsBindingObserver {
  int length = 30, metric = 0;
  String? filter;
  late ActivityReport report;
  Timer? midnight;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  void refresh() {
    final now = DateTime.now();
    report = ActivityReport(widget.rows, now);
    midnight?.cancel();
    midnight = Timer(
      DateTime(now.year, now.month, now.day + 1).difference(now),
      () {
        if (mounted) setState(refresh);
      },
    );
  }

  @override
  void didUpdateWidget(AnalyticsDashboard old) {
    super.didUpdateWidget(old);
    if (widget.rows != old.rows) refresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) setState(refresh);
  }

  @override
  void dispose() {
    midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    var period = ActivityPeriod(report, length, filter);
    if (filter != null && !period.categories.containsKey(filter)) {
      filter = null;
      period = ActivityPeriod(report, length, null);
    }
    final now = report.today;
    final range = '${_date(period.start)} – ${_date(now)}, ${now.year}';
    final week = report.week;
    final metricData = [
      (
        'Current streak',
        _days(report.current),
        Icons.local_fire_department_rounded,
        homeOrange,
        report.current > 0,
      ),
      (
        'Best streak',
        _days(report.best),
        Icons.emoji_events_rounded,
        _lavender,
        report.current > 0,
      ),
      (
        'Weekly completion',
        _percent(week.done, week.count),
        Icons.track_changes_rounded,
        _mint,
        report.current > 0 && week.done > 0,
      ),
    ];
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: LayoutBuilder(
          builder: (context, c) {
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final narrow = c.maxWidth < 370 * scale;
            final wide = c.maxWidth >= 830 * scale;
            final picker = _SwitchRow(
              labels: const ['7D', '30D', '90D'],
              index: const [7, 30, 90].indexOf(length),
              onChange: (i) => setState(() {
                length = const [7, 30, 90][i];
              }),
            );
            final header = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Analytics',
                  style: TextStyle(
                    fontSize: 27,
                    color: hdsInk,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -.8,
                  ),
                ),
                Text(range, style: _soft),
              ],
            );
            final chart = _Trend(
              key: ValueKey((length, filter, metric)),
              metric: metric,
              onMetric: (i) => setState(() => metric = i),
              period: period,
              category: filter,
              onCategory: (v) => setState(() => filter = v),
            );
            final ring = _Categories(key: ValueKey(length), period: period);
            final lower = _Outcomes(
              data: period.selected,
              scope: filter ?? 'All categories',
            );
            const gap = SizedBox(height: 14);
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
              children: [
                if (narrow) ...[
                  header,
                  const SizedBox(height: 10),
                  Align(alignment: Alignment.centerLeft, child: picker),
                ] else
                  Row(
                    children: [
                      Expanded(child: header),
                      picker,
                    ],
                  ),
                gap,
                if (c.maxWidth < 310 * scale) ...[
                  for (final entry in metricData)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: _Metric(entry: entry, horizontal: true),
                    ),
                ] else
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < metricData.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Expanded(
                            child: _Metric(
                              entry: metricData[i],
                              horizontal: c.maxWidth > 720 * scale,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                gap,
                if (wide)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 6, child: chart),
                      const SizedBox(width: 14),
                      Expanded(flex: 5, child: ring),
                    ],
                  )
                else ...[
                  chart,
                  gap,
                  ring,
                ],
                gap,
                lower,
                gap,
                _Heatmap(report: report),
                gap,
                const ScreenTimePanel(),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.labels,
    required this.index,
    required this.onChange,
  });
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChange;
  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xff101115),
    borderRadius: BorderRadius.circular(14),
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int i = 0; i < labels.length; i++)
            Semantics(
              selected: index == i,
              button: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(11),
                onTap: () => onChange(i),
                child: AnimatedContainer(
                  duration: homeReducedMotion(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 160),
                  alignment: Alignment.center,
                  constraints: const BoxConstraints(
                    minWidth: 46,
                    minHeight: 40,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  decoration: BoxDecoration(
                    color: index == i ? homeHighlight : const Color(0xff101115),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Text(
                    labels[i],
                    style: TextStyle(
                      color: index == i ? homeBackground : hdsMuted,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _Metric extends StatelessWidget {
  const _Metric({required this.entry, required this.horizontal});
  final (String, String, IconData, Color, bool) entry;
  final bool horizontal;
  @override
  Widget build(BuildContext context) {
    final (label, value, icon, color, on) = entry;
    final glow = _Glow(
      key: ValueKey('$label-${on ? 'on' : 'off'}'),
      icon: icon,
      color: color,
      on: on,
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w800,
              letterSpacing: -.5,
              color: hdsInk,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(
            color: Color(0xffc8cad2),
            fontSize: 12,
            height: 1.2,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 10, 13),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            on ? Color.lerp(_surface, color, .15)! : const Color(0xff292b30),
            _surface,
          ],
        ),
        border: Border.all(color: on ? Color.lerp(_edge, color, .28)! : _edge),
      ),
      child: horizontal
          ? Row(
              children: [
                glow,
                const SizedBox(width: 12),
                Expanded(child: text),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [glow, const SizedBox(height: 8), text],
            ),
    );
  }
}

class _Glow extends StatefulWidget {
  const _Glow({
    super.key,
    required this.icon,
    required this.color,
    required this.on,
  });
  final Color color;
  final IconData icon;
  final bool on;
  @override
  State<_Glow> createState() => _GlowState();
}

class _GlowState extends State<_Glow> with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1850),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.on &&
        TickerMode.valuesOf(context).enabled &&
        !homeReducedMotion(context)) {
      if (!pulse.isAnimating) pulse.repeat(reverse: true);
    } else {
      pulse.stop();
      pulse.value = 0;
    }
  }

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: pulse,
      builder: (_, child) {
        final t = Curves.easeInOut.transform(pulse.value);
        final color = widget.on ? widget.color : const Color(0xff848997);
        return Transform.scale(
          scale: 1 + .08 * t,
          child: SizedBox.square(
            dimension: 35,
            child: Icon(
              widget.icon,
              size: 32,
              color: widget.on
                  ? Color.lerp(color, Colors.white, t * .27)
                  : color,
              shadows: [
                const Shadow(
                  offset: Offset(0, 3),
                  blurRadius: 4,
                  color: Color(0xff09090b),
                ),
                if (widget.on)
                  Shadow(
                    blurRadius: 10 + t * 9,
                    color: color.withValues(alpha: .66 + .32 * t),
                  ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class _Outcomes extends StatelessWidget {
  const _Outcomes({required this.data, required this.scope});
  final ActivityTotals data;
  final String scope;
  @override
  Widget build(BuildContext context) {
    final outcomes = [
      ('Completed', data.done, _mint),
      ('Missed', data.missed, const Color(0xffff8296)),
      ('Skipped', data.skipped, homeHighlight),
      ('Failed', data.failed, _lavender),
    ];
    final status = _card([
      const Text('Habit breakdown', style: _title),
      Text(
        '$scope · ${data.count} recorded · ${data.small} Small Step',
        style: _soft,
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          SizedBox.square(
            dimension: 105,
            child: CustomPaint(
              painter: _Ring(
                data.count == 0
                    ? [(1.0, _edge)]
                    : [
                        for (final e in outcomes)
                          if (e.$2 > 0) (e.$2 / data.count, e.$3),
                      ],
                -1,
              ),
              child: Center(
                child: Text(_percent(data.done, data.count), style: _title),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              children: [
                for (final entry in outcomes)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Icon(Icons.circle, size: 9, color: entry.$3),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            entry.$1,
                            style: _soft.copyWith(color: hdsInk),
                          ),
                        ),
                        Text(
                          '${entry.$2}',
                          style: _title.copyWith(fontSize: 13),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ]);
    final duration = _card([
      const Text('Duration completion', style: _title),
      Text('$scope · Timed progress', style: _soft),
      const SizedBox(height: 14),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          Text(
            data.measurable == 0
                ? '—'
                : '${_time(data.minutes)} / ${_time(data.measurable)}',
            style: _title.copyWith(fontSize: 21),
          ),
          if (data.measurable > 0)
            Text(
              _percent(data.minutes, data.measurable),
              style: _title.copyWith(color: _mint),
            ),
        ],
      ),
      const SizedBox(height: 10),
      LinearProgressIndicator(
        value: data.measurable == 0 ? 0 : data.minutes / data.measurable,
        minHeight: 7,
        borderRadius: BorderRadius.circular(8),
        backgroundColor: _edge,
        color: _mint,
      ),
      const SizedBox(height: 12),
      Text(
        'Planned: ${data.planned} min · ${data.unmeasured} manual completions without recorded time',
        style: _soft,
      ),
    ]);
    return LayoutBuilder(
      builder: (_, c) => c.maxWidth >= 680
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: status),
                const SizedBox(width: 14),
                Expanded(child: duration),
              ],
            )
          : Column(children: [status, const SizedBox(height: 14), duration]),
    );
  }
}

class _Heatmap extends StatefulWidget {
  const _Heatmap({required this.report});
  final ActivityReport report;
  @override
  State<_Heatmap> createState() => _HeatmapState();
}

class _HeatmapState extends State<_Heatmap> {
  int? selected;
  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final today = report.today;
    final years = report.years.toList()..sort((a, b) => b.compareTo(a));
    final year = years.contains(selected) ? selected! : today.year;
    final start = DateTime.utc(year, 1, 1);
    final monday = start.subtract(Duration(days: start.weekday - 1));
    final weeks = DateTime.utc(year, 12, 31).difference(monday).inDays ~/ 7 + 1;
    const shades = [
      Color(0xff41434c),
      Color(0xffeb8895),
      Color(0xff295749),
      Color(0xff2b8367),
      Color(0xff3db48c),
      _mint,
    ];
    Widget cell(DateTime date) {
      if (date.year != year || date.isAfter(today)) {
        return const SizedBox.square(dimension: 18);
      }
      final day = report.days[date];
      final index = day == null ? 0 : 1 + (4 * day.done / day.count).ceil();
      return Tooltip(
        triggerMode: TooltipTriggerMode.tap,
        message:
            '${_date(date)} · ${day == null ? 'No activity' : '${day.done}/${day.count} done'}',
        child: Container(
          width: 14,
          height: 14,
          margin: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: shades[index],
            borderRadius: BorderRadius.circular(3),
            border: date == today
                ? Border.all(color: Colors.white, width: 1.5)
                : null,
          ),
        ),
      );
    }

    final currentWeek = today.difference(monday).inDays ~/ 7;
    return _card([
      Row(
        children: [
          const Expanded(child: Text('Consistency heatmap', style: _title)),
          DropdownButton<int>(
            value: year,
            underline: const SizedBox(),
            items: [
              for (final y in years)
                DropdownMenuItem(
                  value: y,
                  child: Text('$y', style: _soft.copyWith(color: hdsInk)),
                ),
            ],
            onChanged: (v) => setState(() => selected = v),
          ),
        ],
      ),
      const Text('Daily completion · All categories', style: _soft),
      const SizedBox(height: 12),
      LayoutBuilder(
        builder: (context, c) => Row(
          children: [
            Column(
              children: [
                const SizedBox(height: 24),
                for (final d in [
                  'Mon',
                  'Tue',
                  'Wed',
                  'Thu',
                  'Fri',
                  'Sat',
                  'Sun',
                ])
                  SizedBox(
                    width: 35,
                    height: 18,
                    child: FittedBox(
                      alignment: Alignment.centerLeft,
                      fit: BoxFit.scaleDown,
                      child: Text(d, style: _soft),
                    ),
                  ),
              ],
            ),
            Expanded(
              child: _YearScroll(
                key: ValueKey(year),
                offset: math.max(
                  0,
                  math.min(
                    weeks * 18.0 - (c.maxWidth - 35),
                    currentWeek * 18.0 - (c.maxWidth - 35) + 54,
                  ),
                ),
                child: Row(
                  children: [
                    for (var w = 0; w < weeks; w++)
                      Builder(
                        builder: (_) {
                          final date = monday.add(Duration(days: w * 7));
                          final end = date.add(const Duration(days: 6));
                          return Column(
                            children: [
                              SizedBox(
                                width: 18,
                                height: 24,
                                child:
                                    end.year == year && (end.day <= 7 || w == 0)
                                    ? OverflowBox(
                                        maxWidth: 43,
                                        alignment: Alignment.centerLeft,
                                        child: Text(
                                          _months[end.month - 1],
                                          style: _soft,
                                        ),
                                      )
                                    : null,
                              ),
                              for (var j = 0; j < 7; j++)
                                cell(date.add(Duration(days: j))),
                            ],
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 10,
        runSpacing: 6,
        children: [
          for (int i = 0; i < shades.length; i++)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.square_rounded, color: shades[i], size: 12),
                const SizedBox(width: 4),
                Text(
                  const [
                    'No activity',
                    '0%',
                    '1–25%',
                    '26–50%',
                    '51–75%',
                    '76–100%',
                  ][i],
                  style: _soft.copyWith(fontSize: 11),
                ),
              ],
            ),
        ],
      ),
    ]);
  }
}

class _YearScroll extends StatefulWidget {
  const _YearScroll({super.key, required this.offset, required this.child});
  final double offset;
  final Widget child;
  @override
  State<_YearScroll> createState() => _YearScrollState();
}

class _YearScrollState extends State<_YearScroll> {
  late final controller = ScrollController(
    initialScrollOffset: widget.offset,
    keepScrollOffset: false,
  );
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
    controller: controller,
    thumbVisibility: true,
    child: SingleChildScrollView(
      controller: controller,
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(bottom: 12),
      child: widget.child,
    ),
  );
}
