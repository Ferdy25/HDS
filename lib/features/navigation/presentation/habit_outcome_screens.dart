import '../../home/presentation/widgets/hds_dark_theme.dart';
import '../../accountability/presentation/viewmodels/accountability_viewmodel.dart';
import '../../journal/presentation/creative_library.dart';

import 'dart:convert';

import 'analytics_dashboard.dart';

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

bool _inRange(DateTime d, int days) {
  final today = _day(DateTime.now());
  return !_day(d).isBefore(today.subtract(Duration(days: days - 1))) &&
      !_day(d).isAfter(today);
}

Widget _panel(Widget child) => Container(
  margin: const EdgeInsets.only(bottom: 12),
  padding: const EdgeInsets.all(12),
  decoration: BoxDecoration(
    color: const Color(0xff202126),
    borderRadius: BorderRadius.circular(16),
    border: Border.all(color: const Color(0xff33353C)),
  ),
  child: child,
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

class HabitOutcomeAnalytics extends StatelessWidget {
  const HabitOutcomeAnalytics({super.key});
  @override
  Widget build(BuildContext context) => Theme(
    data: hdsDarkTheme(context),
    child: Material(
      color: homeBackground,
      child: SafeArea(
        bottom: false,
        child: DefaultTabController(
          length: 2,
          child: Column(
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Container(
                    margin: const EdgeInsets.fromLTRB(16, 8, 16, 2),
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      color: const Color(0xff24252b),
                    ),
                    child: TabBar(
                      indicatorSize: TabBarIndicatorSize.tab,
                      dividerHeight: 0,
                      labelColor: homeBackground,
                      unselectedLabelColor: hdsInk,
                      indicator: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        gradient: const LinearGradient(
                          colors: [homeHighlight, homeOrange],
                        ),
                      ),
                      labelStyle: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                      labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                      tabs: const [
                        Tab(text: 'Overview', height: 38),
                        Tab(text: 'Habit History', height: 38),
                      ],
                    ),
                  ),
                ),
              ),
              const Expanded(
                child: TabBarView(
                  children: [
                    _Overview(),
                    HabitOutcomeHistory(journalOnly: false),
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

class _Overview extends ConsumerStatefulWidget {
  const _Overview();
  @override
  ConsumerState<_Overview> createState() => _AnalyticsState();
}

class _AnalyticsState extends ConsumerState<_Overview>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final store = ref.watch(habitStorePersistenceProvider).store;
    final outcomes = ref.watch(recordedHabitOutcomesProvider);
    return AnimatedBuilder(
      animation: store,
      builder: (context, _) => outcomes.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, s) => const Center(child: Text('Unable to load analytics.')),
        data: (all) {
          final lifecycle = _Lifecycle.read(store);
          return AnalyticsDashboard(
            rows: all.where((row) => !lifecycle.isDeleted(row)).toList(),
          );
        },
      ),
    );
  }
}

class HabitOutcomeHistory extends ConsumerStatefulWidget {
  const HabitOutcomeHistory({super.key, this.journalOnly = true});
  final bool journalOnly;
  @override
  ConsumerState<HabitOutcomeHistory> createState() => _HistoryState();
}

class _HistoryState extends ConsumerState<HabitOutcomeHistory>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  int _days = 7;
  bool get _journal => widget.journalOnly;

  String _status = 'All';
  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (_journal) {
      final journals = ref.watch(_journalsProvider);
      return Theme(
        data: hdsDarkTheme(context),
        child: Material(
          color: homeBackground,
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Library',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                          color: hdsInk,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Daily Journal',
                              style: TextStyle(
                                color: homeHighlight,
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          _period(_days, (v) {
                            if (v != null) {
                              setState(() => _days = v);
                            }
                          }),
                        ],
                      ),
                    ],
                  ),
                ),
                Expanded(child: _journalBody(journals)),
              ],
            ),
          ),
        ),
      );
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
                        'Habit History',
                        style: TextStyle(
                          color: hdsInk,
                          fontSize: 25,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Row(
                        children: [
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
                    error: (e, s) =>
                        const Center(child: Text('Unable to load history.')),
                    data: (all) {
                      if (_status == 'Events') {
                        final list =
                            events
                                .where((e) => _inRange(e.occurredAt, _days))
                                .toList()
                              ..sort(
                                (a, b) => b.occurredAt.compareTo(a.occurredAt),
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
                                  title: Text(e.eventType.replaceAll('_', ' ')),
                                  subtitle: Text(
                                    '${_date(e.occurredAt)} · ${_decode(e.payloadJson)['occurrenceId'] ?? e.habitId}',
                                  ),
                                  onTap: () => showDialog<void>(
                                    context: context,
                                    builder: (c) => AlertDialog(
                                      title: Text(e.eventType),
                                      content: SingleChildScrollView(
                                        child: Text(
                                          const JsonEncoder.withIndent('  ')
                                              .convert(_decode(e.payloadJson)),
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
                              (a, b) =>
                                  b.occurrenceDate.compareTo(a.occurrenceDate),
                            );
                      final groups = <DateTime, List<HabitOccurrence>>{};
                      for (final r in rows) {
                        groups
                            .putIfAbsent(_day(r.occurrenceDate), () => [])
                            .add(r);
                      }
                      if (rows.isEmpty) {
                        return const Center(
                          child: Text('No recorded outcomes in this period.'),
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
                                color: const Color(0xFF24252B),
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
      tileColor: r.status == 'failed'
          ? const Color(0xFF452B2E)
          : done
          ? const Color(0xFF203B32)
          : homeGlass,
      textColor: hdsInk,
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
          color: r.status == 'failed' ? const Color(0xFFFFB4AB) : hdsMuted,
        ),
      ),
      trailing: Container(
        constraints: const BoxConstraints(maxWidth: 76),
        padding: const EdgeInsets.all(5),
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
