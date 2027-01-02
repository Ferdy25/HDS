import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/database/hds_database.dart';
import '../../home/presentation/widgets/hds_dark_theme.dart';
import 'analytics_data.dart';
import 'screen_time_panel.dart';

part 'analytics_charts.dart';

const _orangeV3 = Color(0xffff951c);
const _limeV3 = Color(0xffd2e47f);
const _surface = Color(0xff252629);
const _edge = Color(0xff303135);
const _cool = Color(0xff70bdeb);
const _mint = Color(0xff63e3ac);
const _lavender = Color(0xff9677ff);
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
Color _accent(String? c) => switch (c) {
  'Work' => _cool,
  'Health' => const Color(0xffff859e),
  'Learning' => _lavender,
  'Personal Growth' => const Color(0xffd2e47f),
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
  ),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: items,
  ),
);

class AnalyticsDashboard extends StatefulWidget {
  const AnalyticsDashboard({super.key, required this.rows, this.onHistory});
  final List<HabitOccurrence> rows;
  final VoidCallback? onHistory;
  @override
  State<AnalyticsDashboard> createState() => _AnalyticsDashboardState();
}

class _AnalyticsDashboardState extends State<AnalyticsDashboard>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  int length = 30, metric = 0;
  String? filter, habitFilter;
  int habitLength = 30;
  late final TabController tabs;
  int activeTab = 0;
  late ActivityReport report;
  Timer? midnight;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    tabs = TabController(
      length: 4,
      vsync: this,
      animationDuration: const Duration(milliseconds: 280),
    );
    tabs.addListener(() {
      if (mounted && activeTab != tabs.index) {
        setState(() => activeTab = tabs.index);
      }
    });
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
    tabs.dispose();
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
    final habits = ActivityPeriod(report, habitLength, habitFilter);
    final cats = habits.categories.keys.toList()..sort();
    final habitScope = cats.contains(habitFilter) ? habitFilter : null;
    final habitData = ActivityPeriod(report, habitLength, habitScope);
    Widget periodPicker(int selected, ValueChanged<int> change) => _SwitchRow(
      labels: const ['7D', '30D', '90D'],
      index: const [7, 30, 90].indexOf(selected),
      onChange: (i) => change(const [7, 30, 90][i]),
    );
    final overview = Column(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: periodPicker(length, (v) => setState(() => length = v)),
        ),
        const SizedBox(height: 7),
        _Streak(report: report, visible: activeTab == 0),
        const SizedBox(height: 20),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                children: [
                  const Text(
                    'Goal Progress',
                    style: _title,
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  TweenAnimationBuilder<double>(
                    tween: Tween(
                      end: week.count == 0 ? 0 : week.done / week.count,
                    ),
                    duration: homeReducedMotion(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 500),
                    builder: (_, x, _) => Text(
                      week.count == 0 ? 'N/A' : '${(x * 100).round()}%',
                      style: const TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w800,
                        color: _limeV3,
                      ),
                    ),
                  ),
                  const Text('Last 7 days', style: _soft),
                ],
              ),
            ),
            Expanded(
              child: _Categories(key: ValueKey(length), period: period),
            ),
          ],
        ),
      ],
    );
    final trend = _Trend(
      key: ValueKey((length, filter, metric)),
      metric: metric,
      onMetric: (i) => setState(() => metric = i),
      period: period,
      category: filter,
      onCategory: (v) => setState(() => filter = v),
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1200),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Analytics',
                          style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            color: hdsInk,
                          ),
                        ),
                        Text(
                          activeTab == 1
                              ? '${_date(habitData.start)} – ${_date(now)}, ${now.year}'
                              : range,
                          style: _soft,
                        ),
                      ],
                    ),
                  ),
                  if (widget.onHistory != null)
                    Material(
                      color: _surface,
                      shape: const CircleBorder(),
                      child: IconButton(
                        tooltip: 'Habit History',
                        onPressed: widget.onHistory,
                        icon: const Icon(Icons.history, color: _orangeV3),
                      ),
                    ),
                ],
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TabBar(
                controller: tabs,
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                dividerHeight: 0,
                labelPadding: const EdgeInsets.symmetric(horizontal: 13),
                labelColor: _orangeV3,
                unselectedLabelColor: hdsMuted,
                labelStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  color: _edge,
                  borderRadius: BorderRadius.circular(24),
                ),
                tabs: [
                  for (final name in [
                    'Overview',
                    'Habits',
                    'Consistency',
                    'App Usage',
                  ])
                    Tab(text: name, height: 42),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                controller: tabs,
                children: [
                  _AnalyticsPage(
                    key: const ValueKey('overview-page'),
                    child: LayoutBuilder(
                      builder: (_, box) =>
                          box.maxWidth >= 760 &&
                              MediaQuery.textScalerOf(context).scale(14) <= 20
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: overview),
                                const SizedBox(width: 18),
                                Expanded(child: trend),
                              ],
                            )
                          : Column(
                              children: [
                                overview,
                                const SizedBox(height: 14),
                                trend,
                              ],
                            ),
                    ),
                  ),
                  _AnalyticsPage(
                    key: const ValueKey('habits-page'),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.end,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 10,
                          children: [
                            DropdownButton<String>(
                              value: habitScope ?? '',
                              underline: const SizedBox(),
                              items: [
                                for (final category in ['', ...cats])
                                  DropdownMenuItem(
                                    value: category,
                                    child: Text(
                                      category.isEmpty
                                          ? 'All Categories'
                                          : category,
                                      style: _soft,
                                    ),
                                  ),
                              ],
                              onChanged: (v) => setState(
                                () => habitFilter = v == '' ? null : v,
                              ),
                            ),
                            periodPicker(
                              habitLength,
                              (v) => setState(() => habitLength = v),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        _Outcomes(
                          data: habitData.selected,
                          scope: habitScope ?? 'All categories',
                        ),
                      ],
                    ),
                  ),
                  _AnalyticsPage(
                    key: const ValueKey('consistency-page'),
                    child: _Heatmap(report: report),
                  ),
                  const _AnalyticsPage(
                    key: ValueKey('usage-page'),
                    child: ScreenTimePanel(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AnalyticsPage extends StatefulWidget {
  const _AnalyticsPage({super.key, required this.child});
  final Widget child;
  @override
  State<_AnalyticsPage> createState() => _AnalyticsPageState();
}

class _AnalyticsPageState extends State<_AnalyticsPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [widget.child],
    );
  }
}

class _Streak extends StatelessWidget {
  const _Streak({required this.report, required this.visible});
  final ActivityReport report;
  final bool visible;
  @override
  Widget build(BuildContext context) {
    final active = report.current > 0;
    final monday = report.today.subtract(
      Duration(days: report.today.weekday - 1),
    );
    return Column(
      children: [
        _Glow(
          key: ValueKey('Current streak-${active ? 'on' : 'off'}'),
          icon: Icons.local_fire_department_rounded,
          color: _orangeV3,
          on: active && visible,
          active: active,
        ),
        Text(
          '${report.current}',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 38,
            height: 1.1,
            color: active ? _orangeV3 : hdsMuted,
          ),
        ),
        const Text('Day streak', style: _title),
        const SizedBox(height: 10),
        Row(
          children: [
            for (var i = 0; i < 7; i++)
              Expanded(
                child: Builder(
                  builder: (_) {
                    final date = monday.add(Duration(days: i));
                    final done = (report.days[date]?.done ?? 0) > 0;
                    return Column(
                      children: [
                        Text(
                          const ['M', 'T', 'W', 'T', 'F', 'S', 'S'][i],
                          style: _soft,
                        ),
                        const SizedBox(height: 4),
                        Semantics(
                          label:
                              '${_date(date)} ${done
                                  ? 'completed'
                                  : date.isAfter(report.today)
                                  ? 'future'
                                  : 'no completion'}',
                          child: CircleAvatar(
                            radius: 15,
                            backgroundColor: done ? _orangeV3 : _edge,
                            child: done
                                ? const Icon(
                                    Icons.check,
                                    size: 16,
                                    color: Colors.black87,
                                  )
                                : Text('${date.day}', style: _soft),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
          ],
        ),
      ],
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
    color: _edge,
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
                    minHeight: 34,
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  decoration: BoxDecoration(
                    color: index == i ? _orangeV3 : _edge,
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

class _Glow extends StatefulWidget {
  const _Glow({
    super.key,
    required this.icon,
    required this.color,
    required this.on,
    required this.active,
  });
  final Color color;
  final IconData icon;
  final bool on, active;
  @override
  State<_Glow> createState() => _GlowState();
}

class _GlowState extends State<_Glow> with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  void sync() {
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
  void didChangeDependencies() {
    super.didChangeDependencies();
    sync();
  }

  @override
  void didUpdateWidget(_Glow oldWidget) {
    super.didUpdateWidget(oldWidget);
    sync();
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
      builder: (_, _) => Transform.scale(
        scale: 1 + .03 * pulse.value,
        child: Icon(
          widget.icon,
          size: 46,
          color: widget.active
              ? Color.lerp(widget.color, Colors.white, .10 * pulse.value)
              : hdsMuted,
        ),
      ),
    ),
  );
}

class _Outcomes extends StatefulWidget {
  const _Outcomes({required this.data, required this.scope});
  final ActivityTotals data;
  final String scope;
  @override
  State<_Outcomes> createState() => _OutcomesState();
}

class _OutcomesState extends State<_Outcomes> {
  int active = -1;
  @override
  Widget build(BuildContext context) {
    final data = widget.data, scope = widget.scope;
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
          GestureDetector(
            onTapUp: (e) {
              final v = e.localPosition - const Offset(52.5, 52.5);
              var fraction = ((v.direction + math.pi / 2) / (math.pi * 2)) % 1;
              if (data.count == 0) return;
              for (var i = 0; i < outcomes.length; i++) {
                fraction -= outcomes[i].$2 / data.count;
                if (fraction < 0) {
                  setState(() => active = active == i ? -1 : i);
                  break;
                }
              }
            },
            child: SizedBox.square(
              dimension: 105,
              child: CustomPaint(
                painter: _Ring(
                  data.count == 0
                      ? [(1.0, _edge)]
                      : [
                          for (final e in outcomes)
                            if (e.$2 > 0) (e.$2 / data.count, e.$3),
                        ],
                  active < 0
                      ? -1
                      : outcomes.take(active).where((e) => e.$2 > 0).length,
                ),
                child: Center(
                  child: Text(
                    active < 0
                        ? _percent(data.done, data.count)
                        : _percent(outcomes[active].$2, data.count),
                    style: _title,
                  ),
                ),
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
      if (active >= 0)
        Text(
          '${outcomes[active].$1}: ${outcomes[active].$2} · ${_percent(outcomes[active].$2, data.count)}',
          style: _soft,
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
      TweenAnimationBuilder<double>(
        tween: Tween(
          end: data.measurable == 0
              ? 0
              : (data.minutes / data.measurable).clamp(0.0, 1.0),
        ),
        duration: homeReducedMotion(context)
            ? Duration.zero
            : const Duration(milliseconds: 300),
        builder: (_, v, _) => LinearProgressIndicator(
          value: v,
          minHeight: 7,
          borderRadius: BorderRadius.circular(8),
          backgroundColor: _edge,
          color: _limeV3,
        ),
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
        child: GestureDetector(
          onTap: () => showDialog<void>(
            context: context,
            builder: (c) => AlertDialog(
              title: Text('${_date(date)}, ${date.year}'),
              content: Text(
                day == null
                    ? 'No activity'
                    : '${day.done}/${day.count} completed · ${_percent(day.done, day.count)}',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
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
