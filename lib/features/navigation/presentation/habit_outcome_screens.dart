import '../../home/presentation/widgets/hds_dark_theme.dart';
import '../../accountability/presentation/viewmodels/accountability_viewmodel.dart';
import '../../journal/presentation/creative_library.dart';

import 'dart:convert';
import 'dart:math' as math;

import '../../habits/data/habit_store.dart';
import '../../habits/presentation/widgets/habit_palette.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/hds_database.dart';
import '../../../core/providers/database_providers.dart';

final recordedHabitOutcomesProvider = StreamProvider<List<HabitOccurrence>>((
  ref,
) {
  final db = ref.watch(hdsDatabaseProvider);
  return db.select(db.habitOccurrences).watch();
}, dependencies: [hdsDatabaseProvider]);
final _eventsProvider = StreamProvider<List<HabitEvent>>((ref) {
  final db = ref.watch(hdsDatabaseProvider);
  return db.select(db.habitEvents).watch();
}, dependencies: [hdsDatabaseProvider]);
final _journalsProvider = StreamProvider<List<Journal>>((ref) {
  final db = ref.watch(hdsDatabaseProvider);
  return db.select(db.journals).watch();
}, dependencies: [hdsDatabaseProvider]);
const _orange = homeHighlight;
const _background = homeBackground;
const _green = Color(0xFF58E695);
const _ink = hdsInk;
Map<String, dynamic> _decode(String? raw) {
  try {
    final j = jsonDecode(raw ?? '{}');
    return j is Map<String, dynamic> ? j : {};
  } catch (_) {
    return {};
  }
}

Map<String, dynamic> _snapshot(HabitOccurrence r) => _decode(r.snapshotJson);
bool _done(HabitOccurrence r) =>
    r.status == 'completed' ||
    (['inProgress', 'recovery'].contains(r.status) &&
        (_snapshot(r)['creditedMinutes'] as int? ?? 0) > 0);
bool _outcome(HabitOccurrence r) =>
    _done(r) || ['missed', 'skipped', 'failed'].contains(r.status);
DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
String _date(DateTime d) =>
    '${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.year}';
String _category(HabitOccurrence r) =>
    _snapshot(r)['category']?.toString() ?? 'Other';
int _planned(HabitOccurrence r) {
  final s = _snapshot(r);
  final n = s['originalDurationMinutes'] ?? s['duration'];
  return n is int && n > 0 ? n : 0;
}

int? _actual(HabitOccurrence r) {
  final s = _snapshot(r);
  final n = s['actualDurationMinutes'];
  if (n is int && n >= 0) return n.clamp(0, _planned(r)).toInt();
  if (!_done(r)) return 0;
  return null;
}

Color _categoryColor(String c) => HabitPalette.foreground(c);
IconData _categoryIcon(String c) => switch (c) {
  'Health' => Icons.directions_run,
  'Work' || 'Productivity' => Icons.laptop_mac,
  'Learning' => Icons.school_outlined,
  'Personal Growth' => Icons.menu_book_outlined,
  _ => Icons.sports_esports_outlined,
};

// The existing store retains archived/converted definitions and per-occurrence exceptions.
// Only consult persisted lifecycle information; do not delete historical DB rows.
class _Lifecycle {
  final Set<String> ids;
  final Set<String> deleted;
  final Set<String> archived;
  _Lifecycle(this.ids, this.deleted, this.archived);
  factory _Lifecycle.read(HabitStore habitStore) {
    final s = habitStore.exportPersistenceSnapshot();
    final ids = <String>{}, deleted = <String>{}, archived = <String>{};
    void scan(dynamic value, {bool isArchived = false}) {
      if (value is List) {
        for (final h in value.whereType<Map>()) {
          final id = h['id']?.toString();
          if (id == null || id.isEmpty) continue;
          ids.add(id);
          if (isArchived &&
              !h['archiveType'].toString().startsWith('converted')) {
            archived.add(id);
          }
        }
      }
    }

    final days = s['habitsByDate'];
    if (days is Map) {
      for (final list in days.values) {
        scan(list);
      }
    }
    scan(s['recurringHabits']);
    scan(s['archivedHabits'], isArchived: true);
    scan(s['archivedOccurrences'], isArchived: true);
    scan(s['archivedRecurringHabits'], isArchived: true);
    final exceptions = s['occurrenceExceptions'];
    if (exceptions is Map) {
      exceptions.forEach((k, v) {
        if (v == 'deleted') deleted.add(k.toString());
        if (v == 'archived') archived.add(k.toString());
      });
    }
    return _Lifecycle(ids, deleted, archived);
  }
  bool isDeleted(HabitOccurrence r) {
    if (deleted.contains(r.id) || deleted.contains(r.habitId)) return true;
    // Missing definition is treated as removed from the current product dataset.
    return !ids.contains(r.id) && !ids.contains(r.habitId);
  }

  bool isArchived(HabitOccurrence r) =>
      archived.contains(r.id) || archived.contains(r.habitId);
}

Widget _metricBar(double fraction, Color color) => ClipRRect(
  borderRadius: BorderRadius.circular(4),
  child: LinearProgressIndicator(
    value: fraction.clamp(0.0, 1.0).toDouble(),
    minHeight: 8,
    color: color,
    backgroundColor: const Color(0xFF49484C),
  ),
);
double _ratio(int a, int b) => b <= 0 ? 0 : a / b;

class _OutcomePie extends CustomPainter {
  final List<int> counts;
  final List<Color> colors;
  _OutcomePie(this.counts, this.colors);
  @override
  void paint(Canvas canvas, Size size) {
    final total = counts.fold<int>(0, (a, b) => a + b);
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) / 2 - 2;
    if (radius <= 0) return;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    if (total == 0) {
      canvas.drawCircle(center, radius, paint..color = hdsLine);
      return;
    }
    double start = -math.pi / 2;
    for (var i = 0; i < counts.length; i++) {
      if (counts[i] == 0) continue;
      final sweep = 2 * math.pi * counts[i] / total;
      canvas.drawArc(rect, start, sweep, true, paint..color = colors[i]);
      start += sweep;
    }
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = hdsLine,
    );
    if (counts.where((n) => n > 0).length > 1) {
      start = -math.pi / 2;
      for (final n in counts) {
        if (n == 0) continue;
        canvas.drawLine(
          center,
          center + Offset(math.cos(start) * radius, math.sin(start) * radius),
          Paint()
            ..color = const Color(0xFFB6B6B6)
            ..strokeWidth = 1,
        );
        start += 2 * math.pi * n / total;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _OutcomePie old) => true;
}

String _percent(int n, int d) => d == 0 ? '—' : '${(100 * n / d).round()}%';
bool _inRange(DateTime d, int days) {
  final today = _day(DateTime.now());
  return !_day(d).isBefore(today.subtract(Duration(days: days - 1))) &&
      !_day(d).isAfter(today);
}

Widget _panel(Widget child) => Container(
  margin: const EdgeInsets.only(bottom: 12),
  padding: const EdgeInsets.all(12),
  decoration: BoxDecoration(
    gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
      colors:[Color(0xFF343235),Color(0xFF232325)]),
    boxShadow: const [BoxShadow(color:Color(0xFF070709),blurRadius:9,offset:Offset(0,5))],
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: hdsLine),
  ),
  child: child,
);
Widget _heading(String text, {String? subtitle, IconData? icon}) => Row(
  crossAxisAlignment: CrossAxisAlignment.start,
  children: [
    if (icon != null) ...[Icon(icon, color: _orange), const SizedBox(width: 8)],
    Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: _ink,
            ),
          ),
          if (subtitle != null)
            Text(
              subtitle,
              style: const TextStyle(fontSize: 11, color: hdsMuted),
            ),
        ],
      ),
    ),
  ],
);
Widget _period(int days, ValueChanged<int?> onChanged) => DropdownButton<int>(
  value: days,
  isDense: true,
  underline: const SizedBox.shrink(),
  items: [
    for (final d in [7, 30, 90])
      DropdownMenuItem(
        value: d,
        child: Text('Last $d Days', style: const TextStyle(fontSize: 12)),
      ),
  ],
  onChanged: onChanged,
);
int _streak(List<HabitOccurrence> rows, {required bool best}) {
  final dates = rows.where(_done).map((r) => _day(r.occurrenceDate)).toSet();
  if (dates.isEmpty) return 0;
  final ordered = dates.toList()..sort();
  if (best) {
    var run = 1, max = 1;
    for (var i = 1; i < ordered.length; i++) {
      run =
          DateTime(
                ordered[i - 1].year,
                ordered[i - 1].month,
                ordered[i - 1].day + 1,
              ) ==
              ordered[i]
          ? run + 1
          : 1;
      if (run > max) max = run;
    }
    return max;
  }
  var date = _day(DateTime.now());
  if (!dates.contains(date)) {
    date = DateTime(date.year, date.month, date.day - 1);
  }
  var n = 0;
  while (dates.contains(date)) {
    n++;
    date = DateTime(date.year, date.month, date.day - 1);
  }
  return n;
}

class HabitOutcomeAnalytics extends StatelessWidget {
  const HabitOutcomeAnalytics({super.key});
  @override
  Widget build(BuildContext context)=>Theme(data:hdsDarkTheme(context),child:Material(
    color:homeBackground,child:SafeArea(bottom:false,child:DefaultTabController(length:2,
    child:Column(children:[
      Container(margin:const EdgeInsets.fromLTRB(14,10,14,4),padding:const EdgeInsets.all(4),
        decoration:BoxDecoration(borderRadius:BorderRadius.circular(24),
          gradient:const LinearGradient(colors:[Color(0xFF44372F),homeGlass]),
          boxShadow:const [BoxShadow(color:Colors.black,offset:Offset(0,4),blurRadius:8)]),
        child:TabBar(indicatorSize:TabBarIndicatorSize.tab,dividerHeight:0,labelColor:homeBackground,
          unselectedLabelColor:hdsInk,indicator:BoxDecoration(borderRadius:BorderRadius.circular(22),
          gradient:const LinearGradient(colors:[homeHighlight,homeOrange])),
          labelPadding:const EdgeInsets.symmetric(horizontal:4),
          tabs:const [Tab(text:'Overview'),Tab(text:'Habit History')])) ,
      const Expanded(child:TabBarView(children:[_Overview(),HabitOutcomeHistory(journalOnly:false)])),
    ])))));
}

class _Overview extends ConsumerStatefulWidget {
  const _Overview();
  @override
  ConsumerState<_Overview> createState() => _AnalyticsState();
}

class _AnalyticsState extends ConsumerState<_Overview> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive=>true;
  int _days = 30;
  String _categoryFilter = 'All Categories';
  int _year = DateTime.now().year;
  @override
  Widget build(BuildContext context) {
    super.build(context);
    final habitStore = ref.watch(habitStorePersistenceProvider).store;
    final outcomes = ref.watch(recordedHabitOutcomesProvider);
    return Scaffold(
      backgroundColor: _background,
      body: SafeArea(
        child: AnimatedBuilder(
          animation: habitStore,
          builder: (context, _) => outcomes.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, s) =>
                const Center(child: Text('Unable to load analytics.')),
            data: (all) {
              final lifecycle = _Lifecycle.read(habitStore);
              final terminal = all
                  .where((r) => _outcome(r) && !lifecycle.isDeleted(r))
                  .toList();
              final rows = terminal
                  .where((r) => _inRange(r.occurrenceDate, _days))
                  .toList();
              final weekly = terminal
                  .where((r) => _inRange(r.occurrenceDate, 7))
                  .toList();
              final categories = rows.map(_category).toSet().toList()..sort();
              final category = categories.contains(_categoryFilter)
                  ? _categoryFilter
                  : 'All Categories';
              final selected = rows
                  .where(
                    (r) =>
                        category == 'All Categories' ||
                        _category(r) == category,
                  )
                  .toList();
              final done = selected.where(_done).length;
              final target = selected.fold<int>(0, (n, r) => n + _planned(r));
              final measuredRows = selected
                  .where((r) => _actual(r) != null && _planned(r) > 0)
                  .toList();
              final actual = measuredRows.fold<int>(
                0,
                (n, r) => n + (_actual(r) ?? 0),
              );
              final measuredTarget = measuredRows.fold<int>(
                0,
                (n, r) => n + _planned(r),
              );
              final unmeasured = selected
                  .where((r) => _done(r) && _actual(r) == null)
                  .length;
              final small = selected
                  .where(
                    (r) =>
                        _done(r) &&
                        _snapshot(r)['completionType'] == 'small_step',
                  )
                  .length;
              Widget stat(
                String label,
                String value,
                IconData icon,
                Color color,
                Color fill,
              ) => Expanded(
                child: Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    gradient:LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[fill,homeGlass]),
                    boxShadow:const [BoxShadow(color:Color(0xFF08080B),blurRadius:7,offset:Offset(0,4))],
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _LitMetric(icon, color, value),
                      const SizedBox(height: 8),
                      Text(
                        label,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: hdsInk,
                        ),
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          value,
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: color,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
              final today = _day(DateTime.now());
              final first = DateTime(_year, 1, 1);
              final last = DateTime(_year, 12, 31);
              final monday = DateTime(_year, 1, 2 - first.weekday);
              final weeks =
                  ((DateTime.utc(_year, 12, 31)
                          .difference(
                            DateTime.utc(monday.year, monday.month, monday.day),
                          )
                          .inDays) ~/
                      7) +
                  1;
              final years = <int>{
                today.year,
                _year,
                ...terminal.map((r) => r.occurrenceDate.year),
              }.toList()..sort((a, b) => b.compareTo(a));
              final missed = selected.where((r) => r.status == 'missed').length;
              final skipped = selected
                  .where((r) => r.status == 'skipped')
                  .length;
              final failed = selected.where((r) => r.status == 'failed').length;
              const pieColors = [
                Color(0xFF22C55E),
                Colors.white,
                Color(0xFFFFB52C),
                Color(0xFFE64C52),
              ];
              final byDay = <DateTime, List<HabitOccurrence>>{};
              for (final row in terminal.where(
                (r) => r.occurrenceDate.year == _year,
              )) {
                byDay.putIfAbsent(_day(row.occurrenceDate), () => []).add(row);
              }
              Color heat(DateTime date) {
                if (date.isBefore(first) ||
                    date.isAfter(last) ||
                    date.isAfter(today)) {
                  return const Color(0xFF222124);
                }
                final day = byDay[date] ?? [];
                if (day.isEmpty) return const Color(0xFF414044);
                final f = day.where(_done).length / day.length;
                return f == 0
                    ? Colors.white
                    : f <= .25
                    ? const Color(0xFF30533F)
                    : f <= .5
                    ? const Color(0xFF31704D)
                    : f <= .75
                    ? const Color(0xFF34A662)
                    : _green;
              }

              return ListView(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Analytics',
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.w800,
                                color: _ink,
                              ),
                            ),
                            Text(
                              'Track your habit progress and consistency.',
                              style: TextStyle(
                                fontSize: 11,
                                color: hdsMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      _period(_days, (v) {
                        if (v != null) setState(() => _days = v);
                      }),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      stat(
                        'Current streak',
                        '${_streak(terminal, best: false)} days',
                        Icons.local_fire_department,
                        const Color(0xFFFFB65F),
                        const Color(0xFF513921),
                      ),
                      const SizedBox(width: 5),
                      stat(
                        'Best streak',
                        '${_streak(terminal, best: true)} days',
                        Icons.emoji_events,
                        const Color(0xFFFFA8BE),
                        const Color(0xFF50313F),
                      ),
                      const SizedBox(width: 5),
                      stat(
                        'Weekly completion',
                        _percent(weekly.where(_done).length, weekly.length),
                        Icons.track_changes,
                        const Color(0xFF80E3AE),
                        const Color(0xFF224638),
                      ),
                    ],
                  ),
                  _panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _heading(
                                'Consistency Heatmap',
                                subtitle: 'Calendar year · daily completion',
                                icon: Icons.calendar_month,
                              ),
                            ),
                            DropdownButton<int>(
                              value: _year,
                              underline: const SizedBox.shrink(),
                              items: [
                                for (final y in years)
                                  DropdownMenuItem(value: y, child: Text('$y')),
                              ],
                              onChanged: (v) {
                                if (v != null) setState(() => _year = v);
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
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
                                      height: 19,
                                      width: 33,
                                      child: Text(
                                        d,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          color: hdsMuted,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                              for (var week = 0; week < weeks; week++)
                                Column(
                                  children: [
                                    SizedBox(
                                      width: 19,
                                      height: 24,
                                      child: Builder(
                                        builder: (_) {
                                          final date = DateTime(
                                            monday.year,
                                            monday.month,
                                            monday.day + week * 7,
                                          );
                                          final weekEnd = DateTime(
                                            date.year,
                                            date.month,
                                            date.day + 6,
                                          );
                                          final month = week == 0
                                              ? 1
                                              : weekEnd.month;
                                          final monthStart = DateTime(
                                            _year,
                                            month,
                                            1,
                                          );
                                          final show =
                                              week == 0 ||
                                              (!monthStart.isBefore(date) &&
                                                  !monthStart.isAfter(
                                                    weekEnd,
                                                  ) &&
                                                  !monthStart.isAfter(last));
                                          return show
                                              ? OverflowBox(
                                                  maxWidth: 34,
                                                  alignment:
                                                      Alignment.centerLeft,
                                                  child: Text(
                                                    const [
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
                                                    ][month - 1],
                                                    style: const TextStyle(
                                                      fontSize: 10,
                                                    ),
                                                  ),
                                                )
                                              : const SizedBox.shrink();
                                        },
                                      ),
                                    ),
                                    for (var day = 0; day < 7; day++)
                                      Builder(
                                        builder: (_) {
                                          final d = DateTime(
                                            monday.year,
                                            monday.month,
                                            monday.day + week * 7 + day,
                                          );
                                          final list = byDay[d] ?? [];
                                          return Tooltip(
                                            message:
                                                '${_date(d)} · ${list.where(_done).length}/${list.length} Done',
                                            child: Container(
                                              width: 15,
                                              height: 15,
                                              margin: const EdgeInsets.only(
                                                right: 4,
                                                bottom: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: heat(d),
                                                borderRadius:
                                                    BorderRadius.circular(2),
                                                border: Border.all(
                                                  color: hdsLine,
                                                  width: .5,
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 12,
                          runSpacing: 6,
                          children: [
                            for (final entry in <(Color, String)>[
                              (const Color(0xFF414044), 'No activity'),
                              (Colors.white, '0%'),
                              (const Color(0xFF30533F), '1–25%'),
                              (const Color(0xFF31704D), '26–50%'),
                              (const Color(0xFF34A662), '51–75%'),
                              (_green, '76–100%'),
                            ])
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      color: entry.$1,
                                      border: Border.all(
                                        color: hdsLine,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    entry.$2,
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  _panel(
                    Column(
                      children: [
                        _heading(
                          'Habit Breakdown',
                          subtitle:
                              'Recorded outcomes, not future scheduled habits',
                          icon: Icons.pie_chart_outline,
                        ),
                        DropdownButton<String>(
                          isExpanded: true,
                          value: category,
                          items: [
                            for (final c in ['All Categories', ...categories])
                              DropdownMenuItem(value: c, child: Text(c)),
                          ],
                          onChanged: (v) {
                            if (v != null) setState(() => _categoryFilter = v);
                          },
                        ),
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 112,
                              height: 112,
                              child: CustomPaint(
                                painter: _OutcomePie([
                                  done,
                                  missed,
                                  skipped,
                                  failed,
                                ], pieColors),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${_percent(done, selected.length)} completion',
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 7),
                                  for (final e in <(String, int, Color)>[
                                    ('Completed', done, pieColors[0]),
                                    ('Missed', missed, pieColors[1]),
                                    ('Skipped', skipped, pieColors[2]),
                                    ('Failed', failed, pieColors[3]),
                                  ])
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 5),
                                      child: Row(
                                        children: [
                                          Container(
                                            width: 12,
                                            height: 12,
                                            decoration: BoxDecoration(
                                              color: e.$3,
                                              border: Border.all(
                                                color: hdsLine,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              e.$1,
                                              style: const TextStyle(
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            '${e.$2}',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  Text(
                                    '${selected.length} recorded · $small Small Step',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: hdsMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  _panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _heading(
                          'Duration Completion',
                          subtitle:
                              'Recorded timed progress vs measurable target',
                          icon: Icons.timer_outlined,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '$actual / $measuredTarget min · ${_percent(actual, measuredTarget)}',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 20,
                            color: _green,
                          ),
                        ),
                        const SizedBox(height: 8),
                        LinearProgressIndicator(
                          value: measuredTarget == 0
                              ? 0
                              : (actual / measuredTarget)
                                    .clamp(0.0, 1.0)
                                    .toDouble(),
                          color: _green,
                          backgroundColor: const Color(0xFF454447),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'All recorded targets: $target min · $unmeasured manual completions have unknown actual time.',
                          style: const TextStyle(
                            fontSize: 11,
                            color: hdsMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _heading(
                          'Category Details',
                          subtitle:
                              'Habit completion and actual / target minutes',
                        ),
                        const SizedBox(height: 10),
                        if (categories.isEmpty)
                          const Text('No recorded outcomes in this period.'),
                        for (final c in categories.where(
                          (c) => category == 'All Categories' || c == category,
                        )) ...[
                          Builder(
                            builder: (_) {
                              final group = rows
                                  .where((r) => _category(r) == c)
                                  .toList();
                              final count = group.where(_done).length;
                              final target = group.fold<int>(
                                0,
                                (n, r) => n + _planned(r),
                              );
                              final measured = group
                                  .where(
                                    (r) =>
                                        _actual(r) != null && _planned(r) > 0,
                                  )
                                  .toList();
                              final actual = measured.fold<int>(
                                0,
                                (n, r) => n + (_actual(r) ?? 0),
                              );
                              final mt = measured.fold<int>(
                                0,
                                (n, r) => n + _planned(r),
                              );
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(
                                          _categoryIcon(c),
                                          color: HabitPalette.fill(c),
                                          size: 22,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            c,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 14,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        const Expanded(
                                          child: Text(
                                            'Habit completion',
                                            style: TextStyle(fontSize: 12),
                                          ),
                                        ),
                                        Text(
                                          '$count/${group.length} · ${_percent(count, group.length)}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 5),
                                    _metricBar(
                                      _ratio(count, group.length),
                                      HabitPalette.fill(c),
                                    ),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        const Expanded(
                                          child: Text(
                                            'Duration completion',
                                            style: TextStyle(fontSize: 12),
                                          ),
                                        ),
                                        Text(
                                          '$actual/$mt min · ${_percent(actual, mt)}',
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 5),
                                    _metricBar(
                                      _ratio(actual, mt),
                                      HabitPalette.fill(c),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'All planned: $target min · Timed target: $mt min',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: hdsMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    const Divider(
                                      height: 1,
                                      color: hdsLine,
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class HabitOutcomeHistory extends ConsumerStatefulWidget {
  const HabitOutcomeHistory({super.key,this.journalOnly=true});
  final bool journalOnly;
  @override
  ConsumerState<HabitOutcomeHistory> createState() => _HistoryState();
}

class _HistoryState extends ConsumerState<HabitOutcomeHistory> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive=>true;
  int _days = 7;
  bool get _journal => widget.journalOnly;

  String _status = 'All';
  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_journal){
      final journals=ref.watch(_journalsProvider);
      return Theme(data:hdsDarkTheme(context),child:Material(color:homeBackground,
        child:SafeArea(bottom:false,child:Column(children:[
          Padding(padding:const EdgeInsets.fromLTRB(14,12,14,6),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('Library',style:TextStyle(fontSize:26,fontWeight:FontWeight.w800,color:hdsInk)),
            const SizedBox(height:4),
            Row(children:[const Expanded(child:Text('Daily Journal',style:TextStyle(color:homeHighlight,fontSize:17,fontWeight:FontWeight.bold))),
              _period(_days,(v){if(v!=null){setState(()=>_days=v);}})]),
          ])),
          Expanded(child:_journalBody(journals)),
        ]))));
    }
    final habitStore = ref.watch(habitStorePersistenceProvider).store;
    final outcomes = ref.watch(recordedHabitOutcomesProvider);
    final events = ref.watch(_eventsProvider).asData?.value ?? [];
    return AnimatedBuilder(
      animation: habitStore,
      builder: (context, _) {
        final lifecycle = _Lifecycle.read(habitStore);
        return Scaffold(
          backgroundColor: _background,
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Habit History',style:TextStyle(color:hdsInk,fontSize:24,fontWeight:FontWeight.w800)),
                      Row(children:[
                          _period(_days, (v) {
                            if (v != null) setState(() => _days = v);
                          }),
                          const Spacer(),

                            DropdownButton<String>(
                              value: _status,
                              items: [
                                for (final s in [
                                  'All',
                                  'Done',
                                  'Missed',
                                  'Skipped',
                                  'Failed',
                                  'Deleted',
                                  'Archived',
                                  'Events',
                                ])
                                  DropdownMenuItem(value: s, child: Text(s)),
                              ],
                              onChanged: (v) {
                                if (v != null) setState(() => _status = v);
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: outcomes.when(
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                          error: (e, s) => const Center(
                            child: Text('Unable to load history.'),
                          ),
                          data: (all) {
                            if (_status == 'Events') {
                              final list =
                                  events
                                      .where(
                                        (e) => _inRange(e.occurredAt, _days),
                                      )
                                      .toList()
                                    ..sort(
                                      (a, b) =>
                                          b.occurredAt.compareTo(a.occurredAt),
                                    );
                              if (list.isEmpty) {
                                return const Center(
                                  child: Text('No recorded events.'),
                                );
                              }
                              return ListView(
                                padding: const EdgeInsets.all(12),
                                children: [
                                  for (final e in list)
                                    _panel(
                                      ListTile(
                                        leading: const Icon(
                                          Icons.history,
                                          color: _orange,
                                        ),
                                        title: Text(
                                          e.eventType.replaceAll('_', ' '),
                                        ),
                                        subtitle: Text(
                                          '${_date(e.occurredAt)} · ${_decode(e.payloadJson)['occurrenceId'] ?? e.habitId}',
                                        ),
                                        onTap: () => showDialog<void>(
                                          context: context,
                                          builder: (c) => AlertDialog(
                                            title: Text(e.eventType),
                                            content: SingleChildScrollView(
                                              child: Text(
                                                const JsonEncoder.withIndent(
                                                  '  ',
                                                ).convert(
                                                  _decode(e.payloadJson),
                                                ),
                                              ),
                                            ),
                                            actions: [
                                              TextButton(
                                                onPressed: () =>
                                                    Navigator.pop(c),
                                                child: const Text('Close'),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            }
                            final rows =
                                all
                                    .where(
                                      (r) =>
                                          _outcome(r) &&
                                          _inRange(r.occurrenceDate, _days) &&
                                          (_status == 'All' ||
                                              (_status == 'Deleted'
                                                  ? lifecycle.isDeleted(r)
                                                  : _status == 'Archived'
                                                  ? lifecycle.isArchived(r) &&
                                                        !lifecycle.isDeleted(r)
                                                  : !lifecycle.isDeleted(r) &&
                                                        (_status == 'Done'
                                                            ? _done(r)
                                                            : r.status ==
                                                                  _status
                                                                      .toLowerCase()))),
                                    )
                                    .toList()
                                  ..sort(
                                    (a, b) => b.occurrenceDate.compareTo(
                                      a.occurrenceDate,
                                    ),
                                  );
                            final groups = <DateTime, List<HabitOccurrence>>{};
                            for (final r in rows) {
                              groups
                                  .putIfAbsent(_day(r.occurrenceDate), () => [])
                                  .add(r);
                            }
                            if (rows.isEmpty) {
                              return const Center(
                                child: Text(
                                  'No recorded outcomes in this period.',
                                ),
                              );
                            }
                            return ListView(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                              children: [
                                for (final day in groups.keys) ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF443327),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      _date(day),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 5),
                                  _panel(
                                    Column(
                                      children: [
                                        for (final r in groups[day]!)
                                          _historyRow(r, events, lifecycle),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _historyRow(
    HabitOccurrence r,
    List<HabitEvent> events,
    _Lifecycle lifecycle,
  ) {
    final s = _snapshot(r),
        cat = _category(r),
        done = _done(r),
        actual = _actual(r),
        target = _planned(r);
    final outcome = done
        ? (s['completionType'] == 'small_step'
              ? 'Small Step · Done'
              : 'Completed')
        : r.status;
    final label = lifecycle.isDeleted(r)
        ? '${lifecycle.deleted.contains(r.id) || lifecycle.deleted.contains(r.habitId) ? 'Deleted' : 'Removed'} · $outcome'
        : lifecycle.isArchived(r)
        ? 'Archived · $outcome'
        : outcome;
    return ListTile(
      tileColor: r.status=='failed'?const Color(0xFF452B2E):done?const Color(0xFF203B32):homeGlass,
      textColor:hdsInk,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            done ? Icons.check_circle : Icons.radio_button_unchecked,
            color: done ? _green : hdsMuted,
          ),
          const SizedBox(width: 6),
          CircleAvatar(
            radius: 17,
            backgroundColor: HabitPalette.fill(cat),
            child: Icon(
              _categoryIcon(cat),
              color: _categoryColor(cat),
              size: 19,
            ),
          ),
        ],
      ),
      title: Text(
        s['title']?.toString() ?? 'Habit',
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
      ),
      subtitle: Text(
        '$label · ${actual == null ? "Unmeasured" : "$actual/$target min"}',
        style: TextStyle(
          fontSize: 11,
          color: r.status == 'failed'
              ? const Color(0xFFFFB4AB)
              : hdsMuted,
        ),
      ),
      trailing: Container(
        constraints:const BoxConstraints(maxWidth:76),padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: HabitPalette.fill(cat),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          cat,
          style: TextStyle(fontSize: 10, color: _categoryColor(cat)),
        ),
      ),
      onTap: () {
        final related =
            events
                .where((e) => _decode(e.payloadJson)['occurrenceId'] == r.id)
                .toList()
              ..sort((a, b) => a.occurredAt.compareTo(b.occurredAt));
        showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(s['title']?.toString() ?? 'Habit'),
            content: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Date: ${_date(r.occurrenceDate)}'),
                  Text('Status: $label'),
                  Text('Category: $cat'),
                  Text('Priority: ${s["priority"] ?? "—"}'),
                  Text('Target: $target min'),
                  Text('Actual: ${actual ?? "Unmeasured"}'),
                  const Divider(),
                  const Text(
                    'Activity events',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  for (final e in related)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        '${e.occurredAt.hour.toString().padLeft(2, "0")}:${e.occurredAt.minute.toString().padLeft(2, "0")} · ${e.eventType.replaceAll("_", " ")}',
                      ),
                    ),
                  if (related.isEmpty) const Text('No linked events recorded.'),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Close'),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _journalBody(AsyncValue<List<Journal>> journals) => journals.when(
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (error, stack) =>
        const Center(child: Text('Unable to load journals.')),
    data: (data) => JournalHistoryPanel(days: _days, grid: true, legacy: data),
  );
}

class _LitMetric extends StatelessWidget {
  const _LitMetric(this.icon, this.color, this.value);
  final IconData icon;
  final Color color;
  final String value;
  @override
  Widget build(BuildContext context) {
    final reduced = homeReducedMotion(context);
    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        key: ValueKey(value),
        duration: reduced ? Duration.zero : const Duration(milliseconds: 2100),
        tween: Tween(begin: 0, end: 1),
        builder: (context, t, _) {
          final pulse = math.sin(t * 3 * math.pi) * (1 - t);
          return Transform.scale(
            scale: 1 + pulse * .2,
            child: Transform.rotate(
              angle: pulse * .16,
              child: Icon(icon, size: 24, color: color, shadows: [
                Shadow(color: color.withValues(alpha: .58 + pulse * .34),
                    blurRadius: 10 + pulse * 8),
              ]),
            ),
          );
        },
      ),
    );
  }
}
