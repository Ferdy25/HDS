import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../home/presentation/widgets/hds_dark_theme.dart';

const _channel = MethodChannel('com.hds.app.hds/screen_time');
const _orange = Color(0xffff951c), _track = Color(0xff303135);
const _sub = TextStyle(color: Color(0xffb9b9be), fontSize: 12);
const _head = TextStyle(
  color: Color(0xfffaf9f7),
  fontSize: 16,
  fontWeight: FontWeight.w700,
);
Color _categoryColor(String value) => switch (value) {
  'Social' => const Color(0xff9677ff),
  'Entertainment' => const Color(0xff70bdeb),
  'Productivity' => const Color(0xffffca47),
  _ => const Color(0xffd2e47f),
};
String _duration(int ms) {
  if (ms < 60000) return '${ms ~/ 1000}s';
  final m = ms ~/ 60000;
  return m < 60 ? '${m}m' : '${m ~/ 60}h ${m % 60}m';
}

String _date(DateTime d) =>
    '${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]}';
DateTime _dayDate(int day) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day - day);
}

class _AppUsage {
  const _AppUsage(
    this.packageName,
    this.label,
    this.millis,
    this.category,
    this.hours,
    this.icon,
  );
  final String packageName, label, category;
  final int millis;
  final List<int>? hours;
  final Uint8List? icon;
  _AppUsage withMillis(int v) =>
      _AppUsage(packageName, label, v, category, hours, icon);
}

class _DayData {
  const _DayData(this.apps, this.available);
  final List<_AppUsage> apps;
  final bool available;
  int get total => apps.fold(0, (n, a) => n + a.millis);
  bool get hourly => available && apps.every((a) => a.hours != null);
  List<int?> get hourlyValues => List.generate(
    24,
    (i) => hourly ? apps.fold<int>(0, (n, a) => n + a.hours![i]) : null,
  );
}

class ScreenTimePanel extends StatefulWidget {
  const ScreenTimePanel({super.key});
  @override
  State<ScreenTimePanel> createState() => _ScreenTimePanelState();
}

class _ScreenTimePanelState extends State<ScreenTimePanel>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  int _day = 0, _limit = 8, _request = 0;
  int? _hour;
  bool _week = false, _busy = false, _allowed = false;
  String? _error;
  final Map<int, _DayData> _days = {};
  bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (_supported) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load();
      });
    }
  }

  @override
  void dispose() {
    _request++;
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _supported) _load();
  }

  Future<void> _load() async {
    if (!_supported) return;
    final request = ++_request;
    bool valid() => mounted && request == _request;
    setState(() {
      _busy = true;
      _error = null;
      _days.clear();
    });
    try {
      final allowed = await _channel.invokeMethod<bool>('allowed') ?? false;
      if (!valid()) return;
      setState(() => _allowed = allowed);
      if (!allowed) return;
      for (final day in [0, 1, 2, 3, 4, 5, 6]) {
        try {
          final data = await _channel.invokeMapMethod<String, dynamic>('read', {
            'daysAgo': day,
          });
          if (!valid()) return;
          final apps = <_AppUsage>[];
          for (final item in (data?['apps'] as List? ?? const [])) {
            if (item is! Map) continue;
            final millis = item['millis'],
                pkg = item['packageName'],
                label = item['label'],
                hours = item['hours'];
            if (millis is! num || millis <= 0 || pkg is! String) continue;
            final validHours =
                hours is List &&
                hours.length == 24 &&
                hours.every((v) => v is num && v >= 0);
            apps.add(
              _AppUsage(
                pkg,
                label is String && label.isNotEmpty ? label : pkg,
                millis.toInt(),
                item['category'] is String
                    ? item['category'] as String
                    : 'Other',
                validHours
                    ? hours.map((v) => (v as num).toInt()).toList()
                    : null,
                item['icon'] is Uint8List ? item['icon'] as Uint8List : null,
              ),
            );
          }
          apps.sort((a, b) => b.millis.compareTo(a.millis));
          setState(
            () => _days[day] = _DayData(
              apps,
              data?['hasEvents'] == true || apps.isNotEmpty,
            ),
          );
        } on PlatformException catch (e) {
          if (e.code == 'permission') rethrow;
          if (!valid()) return;
          setState(() => _days[day] = const _DayData([], false));
        }
      }
    } on PlatformException catch (e) {
      if (valid()) {
        setState(() {
          _days.clear();
          _allowed = e.code != 'permission';
          _error = _allowed
              ? 'Android usage history is unavailable. Try again.'
              : null;
        });
      }
    } catch (_) {
      if (valid()) {
        setState(() => _error = 'App Usage is unavailable. Try again.');
      }
    } finally {
      if (valid()) setState(() => _busy = false);
    }
  }

  Future<void> _settings() async {
    try {
      await _channel.invokeMethod<void>('settings');
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Open Usage Access in Android Settings.');
      }
    }
  }

  List<_AppUsage> _aggregate(Iterable<_DayData> days) {
    final all = <String, _AppUsage>{};
    for (final day in days.where((d) => d.available)) {
      for (final app in day.apps) {
        all[app.packageName] = app.withMillis(
          (all[app.packageName]?.millis ?? 0) + app.millis,
        );
      }
    }
    return all.values.toList()..sort((a, b) => b.millis.compareTo(a.millis));
  }

  Widget _card(List<Widget> children) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xff252629),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: children,
    ),
  );
  Widget _switch(bool week, ValueChanged<bool> change) => Material(
    color: _track,
    borderRadius: BorderRadius.circular(24),
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final v in [false, true])
            InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => change(v),
              child: AnimatedContainer(
                duration: homeReducedMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 250),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: week == v ? _orange : null,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  v ? 'Week' : 'Day',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: week == v ? Colors.black : hdsMuted,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
  Widget _icon(_AppUsage app) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: SizedBox.square(
      dimension: 38,
      child: app.icon != null
          ? Image.memory(
              app.icon!,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) =>
                  Icon(Icons.apps, color: _categoryColor(app.category)),
            )
          : ColoredBox(
              color: _categoryColor(app.category),
              child: const Icon(Icons.apps, color: Colors.black87),
            ),
    ),
  );
  Widget _bars(
    List<int?> values, {
    required int? selected,
    required ValueChanged<int> onTap,
    required bool week,
  }) {
    final max = math.max(1, values.whereType<int>().fold(0, math.max));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (int i = 0; i < values.length; i++)
          Expanded(
            child: Semantics(
              button: true,
              label: week
                  ? _date(_dayDate(6 - i))
                  : '${i.toString().padLeft(2, '0')}:00',
              value: values[i] == null ? 'Unavailable' : _duration(values[i]!),
              selected: selected == i,
              child: GestureDetector(
                key: ValueKey('usage-bar-${week ? 'week' : 'day'}-$i'),
                behavior: HitTestBehavior.opaque,
                onTap: values[i] == null ? null : () => onTap(i),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: week ? 4 : 1),
                  child: Column(
                    children: [
                      SizedBox(
                        height: 90,
                        child: Stack(
                          alignment: Alignment.bottomCenter,
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                color: _track,
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            if (values[i] != null)
                              AnimatedContainer(
                                duration: homeReducedMotion(context)
                                    ? Duration.zero
                                    : const Duration(milliseconds: 180),
                                height: math.max(3, 90 * values[i]! / max),
                                decoration: BoxDecoration(
                                  color: selected == i || selected == null
                                      ? _orange
                                      : const Color(0xff77787b),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 5),
                      if (week || i % 6 == 0)
                        FittedBox(
                          child: Text(
                            week
                                ? '${_dayDate(6 - i).day}'
                                : i.toString().padLeft(2, '0'),
                            style: _sub,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _ribbon(List<_AppUsage> apps) {
    final cats = <String, int>{};
    for (final app in apps) {
      cats[app.category] = (cats[app.category] ?? 0) + app.millis;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (cats.isNotEmpty)
          Row(
            children: [
              for (final e in cats.entries)
                Expanded(
                  flex: e.value,
                  child: Container(
                    height: 12,
                    margin: const EdgeInsets.only(right: 2),
                    decoration: BoxDecoration(
                      color: _categoryColor(e.key),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 12,
          runSpacing: 6,
          children: [
            for (final e in cats.entries)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.circle, size: 8, color: _categoryColor(e.key)),
                  const SizedBox(width: 5),
                  Text('${e.key}  ${_duration(e.value)}', style: _sub),
                ],
              ),
          ],
        ),
      ],
    );
  }

  void _detail(_AppUsage app) {
    bool week = _week;
    int day = _day;
    int? hour;
    Widget detail(BuildContext c) => StatefulBuilder(
      builder: (c, update) {
        final found = _days[day]?.apps
            .where((a) => a.packageName == app.packageName)
            .firstOrNull;
        final values = week
            ? List<int?>.generate(
                7,
                (i) => _days[6 - i]?.available == true
                    ? (_days[6 - i]!.apps
                              .where((a) => a.packageName == app.packageName)
                              .firstOrNull
                              ?.millis ??
                          0)
                    : null,
              )
            : (_days[day]?.hourly == true
                  ? List<int?>.generate(24, (i) => found?.hours?[i] ?? 0)
                  : List<int?>.filled(24, null));
        final count = _days.values.where((d) => d.available).length;
        final total = week
            ? values.whereType<int>().fold(0, (a, b) => a + b)
            : found?.millis ?? 0;
        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  _icon(app),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(app.label, style: _head),
                        Text(app.category, style: _sub),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(c),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: _switch(
                  week,
                  (v) => update(() {
                    week = v;
                    hour = null;
                  }),
                ),
              ),
              Text(week ? 'Last 7 days' : _date(_dayDate(day)), style: _sub),
              Text(
                week && count == 0 || !week && _days[day]?.available != true
                    ? 'Unavailable'
                    : _duration(total),
                style: const TextStyle(
                  color: _orange,
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (week && count > 0)
                Text(
                  'Average of $count available days: ${_duration(total ~/ count)}',
                  style: _sub,
                ),
              if (!week)
                Wrap(
                  spacing: 5,
                  children: [
                    for (int i = 6; i >= 0; i--)
                      ChoiceChip(
                        label: Text('${_dayDate(i).day}'),
                        selected: day == i,
                        onSelected: (_) => update(() {
                          day = i;
                          hour = null;
                        }),
                      ),
                  ],
                ),
              const SizedBox(height: 12),
              _bars(
                values,
                selected: hour,
                week: week,
                onTap: (i) => update(() {
                  if (week) {
                    day = 6 - i;
                    week = false;
                    hour = null;
                  } else {
                    hour = hour == i ? null : i;
                  }
                }),
              ),
              if (hour != null)
                Text(
                  'Hour $hour:00 · ${_duration(values[hour!] ?? 0)}',
                  style: _sub,
                ),
            ],
          ),
        );
      },
    );
    if (MediaQuery.sizeOf(context).width >= 760) {
      showDialog<void>(
        context: context,
        builder: (c) => Dialog(
          backgroundColor: const Color(0xff252629),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: detail(c),
          ),
        ),
      );
    } else {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        backgroundColor: const Color(0xff252629),
        builder: (c) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(c).height * .8,
            ),
            child: detail(c),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final day = _days[_day];
    final available = _days.values.where((d) => d.available).length;
    final apps = _week
        ? _aggregate(_days.values)
        : _hour == null
        ? day?.apps ?? []
        : [
            for (final a in day?.apps ?? <_AppUsage>[])
              if ((a.hours?[_hour!] ?? 0) > 0) a.withMillis(a.hours![_hour!]),
          ];
    final sorted = apps.toList()..sort((a, b) => b.millis.compareTo(a.millis));
    final total = sorted.fold<int>(0, (n, a) => n + a.millis);
    final valid = _week
        ? available > 0
        : day?.available == true && (_hour == null || day?.hourly == true);
    final range = _week
        ? '${_date(_dayDate(6))} – ${_date(_dayDate(0))}'
        : _hour == null
        ? _date(_dayDate(_day))
        : '${_hour.toString().padLeft(2, '0')}:00 – ${(_hour! + 1).toString().padLeft(2, '0')}:00';
    final summary = _card([
      Text(range, style: _sub),
      Text(
        valid ? _duration(total) : 'Unavailable',
        style: const TextStyle(
          color: _orange,
          fontSize: 29,
          fontWeight: FontWeight.w800,
        ),
      ),
      if (_week && available > 0)
        Text(
          'Daily average · ${_duration(total ~/ available)} ($available/7 days available)',
          style: _sub,
        ),
      if (!valid)
        const Text('No usage history available for this period.', style: _sub),
      const SizedBox(height: 12),
      _ribbon(sorted),
    ]);
    final chart = _card([
      Text(_week ? 'Daily usage' : 'Hourly usage', style: _head),
      const SizedBox(height: 8),
      if (!_week)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          reverse: true,
          child: Row(
            children: [
              for (int i = 6; i >= 0; i--)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: ChoiceChip(
                    label: Text(
                      i == 0
                          ? 'Today'
                          : i == 1
                          ? 'Yesterday'
                          : '${_dayDate(i).day}',
                    ),
                    selected: _day == i,
                    onSelected: (_) => setState(() {
                      _day = i;
                      _hour = null;
                      _limit = 8;
                    }),
                  ),
                ),
            ],
          ),
        ),
      const SizedBox(height: 12),
      _bars(
        _week
            ? List.generate(
                7,
                (i) => _days[6 - i]?.available == true
                    ? _days[6 - i]!.total
                    : null,
              )
            : day?.hourlyValues ?? List<int?>.filled(24, null),
        selected: _hour,
        week: _week,
        onTap: (i) => setState(() {
          if (_week) {
            _week = false;
            _day = 6 - i;
            _hour = null;
          } else {
            _hour = _hour == i ? null : i;
          }
          _limit = 8;
        }),
      ),
      const SizedBox(height: 8),
      Text(
        _week
            ? 'Tap a day to view hourly usage'
            : day?.hourly == true
            ? 'Tap an hour to filter apps'
            : 'Hourly history unavailable',
        style: _sub,
      ),
    ]);
    final list = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Most Used Apps', style: _head),
        Text(range, style: _sub),
        if (sorted.isEmpty)
          Text(
            valid
                ? 'No foreground use recorded.'
                : 'Usage history unavailable.',
            style: _sub,
          ),
        for (final app in sorted.take(_limit))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: InkWell(
              key: ValueKey('usage-${app.packageName}'),
              onTap: () => _detail(app),
              child: Row(
                children: [
                  _icon(app),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                app.label,
                                style: _head.copyWith(fontSize: 13),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(_duration(app.millis), style: _sub),
                          ],
                        ),
                        const SizedBox(height: 6),
                        LinearProgressIndicator(
                          value: app.millis / sorted.first.millis,
                          minHeight: 4,
                          borderRadius: BorderRadius.circular(5),
                          backgroundColor: _track,
                          color: _categoryColor(app.category),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, size: 18, color: hdsMuted),
                ],
              ),
            ),
          ),
        if (sorted.length > _limit)
          TextButton(
            onPressed: () => setState(() => _limit += 8),
            child: Text('Show more (${sorted.length - _limit})'),
          ),
        const Text(
          'This device only. Android foreground use estimates; history retention and split-screen usage may vary.',
          style: _sub,
        ),
      ],
    );
    return Column(
      key: const ValueKey('screen-time'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('App Usage', style: _head),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _switch(
                  _week,
                  (v) => setState(() {
                    _week = v;
                    _hour = null;
                    _limit = 8;
                  }),
                ),
                IconButton(
                  tooltip: 'Refresh screen time',
                  onPressed: _supported && !_busy ? _load : null,
                  icon: const Icon(Icons.refresh, color: hdsMuted),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (!_supported)
          const Text(
            'App usage across apps is available on Android. This platform does not provide HDS with usage history.',
            style: _sub,
          )
        else if (_busy)
          const LinearProgressIndicator()
        else if (_error != null) ...[
          Text(_error!, style: _sub),
          TextButton(onPressed: _load, child: const Text('Retry')),
        ] else if (!_allowed) ...[
          const Text(
            'Allow Usage Access in Android Settings to view this device’s app usage. Usage stays on this device.',
            style: _sub,
          ),
          FilledButton(
            onPressed: _settings,
            child: const Text('Open Usage Access'),
          ),
          TextButton(onPressed: _load, child: const Text('Check permission')),
        ] else
          LayoutBuilder(
            builder: (_, c) =>
                c.maxWidth >= 760 &&
                    MediaQuery.textScalerOf(context).scale(14) <= 20
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            summary,
                            const SizedBox(height: 12),
                            chart,
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(child: list),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      summary,
                      const SizedBox(height: 12),
                      chart,
                      const SizedBox(height: 14),
                      list,
                    ],
                  ),
          ),
      ],
    );
  }
}
