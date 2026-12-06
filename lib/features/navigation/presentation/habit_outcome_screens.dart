import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/hds_database.dart';
import '../../../core/providers/database_providers.dart';

final recordedHabitOutcomesProvider = StreamProvider<List<HabitOccurrence>>((
  ref,
) {
  final db = ref.watch(hdsDatabaseProvider);
  return db.select(db.habitOccurrences).watch();
});
final _eventsProvider = StreamProvider<List<HabitEvent>>((ref) {
  final db = ref.watch(hdsDatabaseProvider);
  return db.select(db.habitEvents).watch();
});
final _journalsProvider = StreamProvider<List<Journal>>((ref) {
  final db = ref.watch(hdsDatabaseProvider);
  return db.select(db.journals).watch();
});
const _orange = Color(0xFFF68B13);
const _background = Color(0xFFFFF8F4);
const _green = Color(0xFF20A643);
const _ink = Color(0xFF17152B);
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

Color _categoryColor(String c) => switch (c) {
  'Health' => const Color(0xFFF26848),
  'Work' || 'Learning' || 'Productivity' => const Color(0xFF1598D7),
  'Personal Growth' => const Color(0xFF159B67),
  _ => const Color(0xFF9D59DC),
};
IconData _categoryIcon(String c) => switch (c) {
  'Health' => Icons.directions_run,
  'Work' || 'Productivity' => Icons.laptop_mac,
  'Learning' => Icons.school_outlined,
  'Personal Growth' => Icons.menu_book_outlined,
  _ => Icons.sports_esports_outlined,
};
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
    color: Colors.white,
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: const Color(0xFFF0E5DD)),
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
              style: const TextStyle(fontSize: 11, color: Colors.black54),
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
  if (!dates.contains(date))
    date = DateTime(date.year, date.month, date.day - 1);
  var n = 0;
  while (dates.contains(date)) {
    n++;
    date = DateTime(date.year, date.month, date.day - 1);
  }
  return n;
}

class HabitOutcomeAnalytics extends ConsumerStatefulWidget {
  const HabitOutcomeAnalytics({super.key});
  @override
  ConsumerState<HabitOutcomeAnalytics> createState() => _AnalyticsState();
}

class _AnalyticsState extends ConsumerState<HabitOutcomeAnalytics> {
  int _days = 30;
  String _categoryFilter = 'All Categories';
  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _background,
    body: SafeArea(
      child: ref
          .watch(recordedHabitOutcomesProvider)
          .when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, s) =>
                const Center(child: Text('Unable to load analytics.')),
            data: (all) {
              final terminal = all.where(_outcome).toList();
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
              ) => Expanded(
                child: _panel(
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, color: color, size: 23),
                      const SizedBox(height: 5),
                      Text(
                        label,
                        style: const TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          value,
                          style: TextStyle(
                            fontSize: 23,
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
              final first = today.subtract(Duration(days: _days - 1));
              final monday = first.subtract(Duration(days: first.weekday - 1));
              final byDay = <DateTime, List<HabitOccurrence>>{};
              for (final row in rows) {
                byDay.putIfAbsent(_day(row.occurrenceDate), () => []).add(row);
              }
              Color heat(DateTime date) {
                if (date.isBefore(first) || date.isAfter(today))
                  return Colors.transparent;
                final day = byDay[date] ?? [];
                if (day.isEmpty) return const Color(0xFFEEEEEE);
                final f = day.where(_done).length / day.length;
                return f == 0
                    ? const Color(0xFFE8E8E8)
                    : Color.lerp(const Color(0xFFD6F0CC), _green, f)!;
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
                                color: Colors.black54,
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
                        _orange,
                      ),
                      const SizedBox(width: 5),
                      stat(
                        'Best streak',
                        '${_streak(terminal, best: true)} days',
                        Icons.emoji_events,
                        Colors.amber.shade800,
                      ),
                      const SizedBox(width: 5),
                      stat(
                        'Weekly completion',
                        _percent(weekly.where(_done).length, weekly.length),
                        Icons.track_changes,
                        _green,
                      ),
                    ],
                  ),
                  _panel(
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _heading(
                          'Consistency Heatmap',
                          subtitle: 'Completed / recorded outcomes each day',
                          icon: Icons.calendar_month,
                        ),
                        const SizedBox(height: 12),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Column(
                                children: [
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
                                      height: 16,
                                      width: 30,
                                      child: Text(
                                        d,
                                        style: const TextStyle(fontSize: 9),
                                      ),
                                    ),
                                ],
                              ),
                              for (
                                var week = 0;
                                week <= (today.difference(monday).inDays ~/ 7);
                                week++
                              )
                                Column(
                                  children: [
                                    for (var day = 0; day < 7; day++)
                                      Tooltip(
                                        message: _date(
                                          monday.add(
                                            Duration(days: week * 7 + day),
                                          ),
                                        ),
                                        child: Container(
                                          width: 13,
                                          height: 13,
                                          margin: const EdgeInsets.only(
                                            right: 3,
                                            bottom: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: heat(
                                              monday.add(
                                                Duration(days: week * 7 + day),
                                              ),
                                            ),
                                            borderRadius: BorderRadius.circular(
                                              3,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Grey: no completion / no activity   ·   Green: higher completion',
                          style: TextStyle(fontSize: 10, color: Colors.black54),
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
                        Row(
                          children: [
                            SizedBox(
                              width: 106,
                              height: 106,
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  SizedBox.expand(
                                    child: CircularProgressIndicator(
                                      value: selected.isEmpty
                                          ? 0
                                          : done / selected.length,
                                      strokeWidth: 10,
                                      color: _green,
                                      backgroundColor: const Color(0xFFE8E8E8),
                                    ),
                                  ),
                                  Text(
                                    _percent(done, selected.length),
                                    style: const TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 18),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '$done Completed',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: _green,
                                    ),
                                  ),
                                  Text(
                                    '${selected.where((r) => r.status == "missed").length} Missed',
                                  ),
                                  Text(
                                    '${selected.where((r) => r.status == "skipped").length} Skipped',
                                  ),
                                  Text(
                                    '${selected.where((r) => r.status == "failed").length} Failed',
                                  ),
                                  Text('${selected.length} Total recorded'),
                                  Text(
                                    '$small Small Step',
                                    style: const TextStyle(color: _orange),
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
                          backgroundColor: const Color(0xFFE8E8E8),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'All recorded targets: $target min · $unmeasured manual completions have unknown actual time.',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Colors.black54,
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
                              return Column(
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        _categoryIcon(c),
                                        color: _categoryColor(c),
                                        size: 21,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          c,
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '$count/${group.length} · ${_percent(count, group.length)}',
                                        style: const TextStyle(fontSize: 11),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 5),
                                  LinearProgressIndicator(
                                    value: group.isEmpty
                                        ? 0
                                        : count / group.length,
                                    color: _green,
                                    backgroundColor: const Color(0xFFE8E8E8),
                                  ),
                                  const SizedBox(height: 5),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          'Duration: $actual / $mt min · ${_percent(actual, mt)}',
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                      Text(
                                        'Target $target min',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          color: Colors.black54,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const Divider(),
                                ],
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
  );
}

class HabitOutcomeHistory extends ConsumerStatefulWidget {
  const HabitOutcomeHistory({super.key});
  @override
  ConsumerState<HabitOutcomeHistory> createState() => _HistoryState();
}

class _HistoryState extends ConsumerState<HabitOutcomeHistory> {
  int _days = 7;
  bool _journal = false;
  bool _grid = true;
  String _status = 'All';
  @override
  Widget build(BuildContext context) {
    final outcomes = ref.watch(recordedHabitOutcomesProvider);
    final events = ref.watch(_eventsProvider).asData?.value ?? [];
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
                    'History',
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: _ink,
                    ),
                  ),
                  const Text(
                    'View your past habits and journal entries.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: _journal ? Colors.white : _orange,
                            foregroundColor: _journal ? _ink : Colors.white,
                          ),
                          onPressed: () => setState(() => _journal = false),
                          icon: const Icon(
                            Icons.check_circle_outline,
                            size: 17,
                          ),
                          label: const Text(
                            'Habit History',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: _journal ? _orange : Colors.white,
                            foregroundColor: _journal ? Colors.white : _ink,
                          ),
                          onPressed: () => setState(() => _journal = true),
                          icon: const Icon(Icons.menu_book_outlined, size: 17),
                          label: const Text(
                            'Daily Journal',
                            style: TextStyle(fontSize: 11),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      _period(_days, (v) {
                        if (v != null) setState(() => _days = v);
                      }),
                      const Spacer(),
                      if (_journal) ...[
                        IconButton(
                          tooltip: 'Grid view',
                          onPressed: () => setState(() => _grid = true),
                          icon: Icon(
                            Icons.grid_view,
                            color: _grid ? _orange : Colors.grey,
                          ),
                        ),
                        IconButton(
                          tooltip: 'List view',
                          onPressed: () => setState(() => _grid = false),
                          icon: Icon(
                            Icons.list,
                            color: !_grid ? _orange : Colors.grey,
                          ),
                        ),
                      ] else
                        DropdownButton<String>(
                          value: _status,
                          items: [
                            for (final s in [
                              'All',
                              'Done',
                              'Missed',
                              'Skipped',
                              'Failed',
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
              child: _journal
                  ? _journalBody()
                  : outcomes.when(
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (e, s) =>
                          const Center(child: Text('Unable to load history.')),
                      data: (all) {
                        if (_status == 'Events') {
                          final list =
                              events
                                  .where((e) => _inRange(e.occurredAt, _days))
                                  .toList()
                                ..sort(
                                  (a, b) =>
                                      b.occurredAt.compareTo(a.occurredAt),
                                );
                          if (list.isEmpty)
                            return const Center(
                              child: Text('No recorded events.'),
                            );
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
                                            ).convert(_decode(e.payloadJson)),
                                          ),
                                        ),
                                        actions: [
                                          TextButton(
                                            onPressed: () => Navigator.pop(c),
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
                                          (_status == 'Done'
                                              ? _done(r)
                                              : r.status ==
                                                    _status.toLowerCase())),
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
                        if (rows.isEmpty)
                          return const Center(
                            child: Text('No recorded outcomes in this period.'),
                          );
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
                                  color: const Color(0xFFEAE7E4),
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
                                      _historyRow(r, events),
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
  }

  Widget _historyRow(HabitOccurrence r, List<HabitEvent> events) {
    final s = _snapshot(r),
        cat = _category(r),
        done = _done(r),
        actual = _actual(r),
        target = _planned(r);
    final label = done
        ? (s['completionType'] == 'small_step'
              ? 'Small Step · Done'
              : 'Completed')
        : r.status;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            done ? Icons.check_circle : Icons.radio_button_unchecked,
            color: done ? _green : Colors.grey,
          ),
          const SizedBox(width: 6),
          CircleAvatar(
            radius: 17,
            backgroundColor: _categoryColor(cat).withValues(alpha: .12),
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
          color: done ? _green : Colors.red.shade600,
        ),
      ),
      trailing: Container(
        padding: const EdgeInsets.all(5),
        decoration: BoxDecoration(
          color: _categoryColor(cat).withValues(alpha: .10),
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

  Widget _journalBody() => ref
      .watch(_journalsProvider)
      .when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, s) => const Center(child: Text('Unable to load journals.')),
        data: (data) {
          final entries =
              data.where((j) => _inRange(j.journalDate, _days)).toList()
                ..sort((a, b) => b.journalDate.compareTo(a.journalDate));
          if (entries.isEmpty)
            return const Center(
              child: Text('No journal entries in this period.'),
            );
          const colors = [
            Color(0xFFFFECD4),
            Color(0xFFE0F1E2),
            Color(0xFFEAE2FA),
            Color(0xFFDFEFF9),
            Color(0xFFFCE3E9),
            Color(0xFFFFF0CE),
          ];
          Widget entry(Journal j, int i) => InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => showDialog<void>(
              context: context,
              builder: (c) => AlertDialog(
                title: Text('Journal · ${_date(j.journalDate)}'),
                content: const Text(
                  'Journal reader is not connected to the approved encryption layer yet.',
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
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors[i % colors.length],
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white, width: 2),
              ),
              child: Stack(
                children: [
                  const Align(
                    alignment: Alignment.topRight,
                    child: Icon(Icons.bookmark, color: _orange, size: 20),
                  ),
                  Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'Journal',
                          style: TextStyle(color: Colors.black54),
                        ),
                        Text(
                          _date(j.journalDate),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 12),
                        const Icon(
                          Icons.menu_book_outlined,
                          color: Colors.black38,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
          return _grid
              ? GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 9,
                    mainAxisSpacing: 12,
                    childAspectRatio: .76,
                  ),
                  itemCount: entries.length,
                  itemBuilder: (c, i) => entry(entries[i], i),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: entries.length,
                  itemBuilder: (c, i) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SizedBox(height: 105, child: entry(entries[i], i)),
                  ),
                );
        },
      );
}
