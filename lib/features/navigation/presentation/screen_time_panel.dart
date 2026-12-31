import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../home/presentation/widgets/hds_dark_theme.dart';

const _channel = MethodChannel('com.hds.app.hds/screen_time');

class ScreenTimePanel extends StatefulWidget {
  const ScreenTimePanel({super.key});

  @override
  State<ScreenTimePanel> createState() => _ScreenTimePanelState();
}

class _AppUsage {
  const _AppUsage(this.packageName, this.label, this.millis);
  final String packageName, label;
  final int millis;
}

class _ScreenTimePanelState extends State<ScreenTimePanel>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;
  int _day = 0, _limit = 8, _request = 0;
  bool _started = false, _busy = false, _allowed = false, _hasEvents = false;
  String? _error;
  List<_AppUsage> _apps = const [];
  int get _total => _apps.fold(0, (sum, app) => sum + app.millis);
  bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _started && _supported) {
      _load();
    }
  }

  Future<void> _load() async {
    if (!_supported || _busy) return;
    final request = ++_request;
    setState(() {
      _started = true;
      _busy = true;
      _error = null;
      _apps = const [];
      _hasEvents = false;
    });
    bool valid() => mounted && request == _request;
    try {
      final allowed = await _channel.invokeMethod<bool>('allowed') ?? false;
      if (!valid()) return;
      if (!allowed) {
        setState(() => _allowed = false);
        return;
      }
      final data = await _channel.invokeMapMethod<String, dynamic>(
        'read', {'daysAgo': _day},
      );
      if (!valid()) return;
      final apps = <_AppUsage>[];
      for (final item in (data?['apps'] as List? ?? const [])) {
        if (item is! Map) continue;
        final millis = item['millis'];
        final pkg = item['packageName'];
        if (millis is! num || millis <= 0 || pkg is! String) continue;
        final label = item['label'];
        apps.add(_AppUsage(pkg, label is String && label.isNotEmpty ? label : pkg, millis.toInt()));
      }
      apps.sort((a, b) => b.millis.compareTo(a.millis));
      setState(() {
        _allowed = true;
        _hasEvents = data?['hasEvents'] == true;
        _apps = apps;
      });
    } on PlatformException catch (e) {
      if (!valid()) return;
      setState(() {
        _allowed = e.code != 'permission';
        _error = _allowed ? 'Android usage history is unavailable. Try again.' : null;
      });
    } catch (_) {
      if (valid()) setState(() => _error = 'Screen Time is unavailable. Try again.');
    } finally {
      if (valid()) setState(() => _busy = false);
    }
  }

  Future<void> _settings() async {
    try {
      await _channel.invokeMethod<void>('settings');
    } catch (_) {
      if (mounted) setState(() => _error = 'Open Usage Access in Android Settings.');
    }
  }

  String _duration(int millis) {
    if (millis < 60000) return '${millis ~/ 1000}s';
    final minutes = millis ~/ 60000;
    return minutes < 60 ? '${minutes}m' : '${minutes ~/ 60}h ${minutes % 60}m';
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    const title = TextStyle(color: hdsInk, fontSize: 16, fontWeight: FontWeight.w700);
    const muted = TextStyle(color: hdsMuted, fontSize: 12, height: 1.4);
    final max = _apps.isEmpty ? 1 : _apps.first.millis;
    return Container(
      key: const ValueKey('screen-time'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xff202126),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xff33353c)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const Icon(Icons.phone_android, color: homeHighlight, size: 20),
            const SizedBox(width: 8),
            const Expanded(child: Text('Screen time', style: title)),
            IconButton(
              tooltip: 'Refresh screen time',
              onPressed: _started && !_busy && _supported ? _load : null,
              icon: const Icon(Icons.refresh, color: hdsMuted),
            ),
          ]),
          const Text('This device · foreground app usage estimate', style: muted),
          const SizedBox(height: 12),
          if (!_supported)
            const Text('Screen time across apps is available on Android.', style: muted)
          else if (!_started)
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('View time spent in apps using Android Usage Access. Your usage stays on this device.', style: muted),
              const SizedBox(height: 8),
              FilledButton(onPressed: _load, child: const Text('Show screen time')),
            ])
          else if (_busy)
            const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: LinearProgressIndicator())
          else if (_error != null)
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(_error!, style: muted),
              TextButton(onPressed: _load, child: const Text('Retry')),
            ])
          else if (!_allowed)
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('Allow Usage Access in Android Settings to view this device’s app usage.', style: muted),
              const SizedBox(height: 8),
              FilledButton(onPressed: _settings, child: const Text('Open Usage Access')),
              TextButton(onPressed: _load, child: const Text('Check permission')),
            ])
          else ...[
            Wrap(
              spacing: 8,
              children: [
                for (final day in [0, 1])
                  ChoiceChip(
                    label: Text(day == 0 ? 'Today' : 'Yesterday'),
                    selected: day == _day,
                    onSelected: (value) {
                      if (!value || day == _day) return;
                      setState(() { _day = day; _limit = 8; });
                      _load();
                    },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(_duration(_total), style: const TextStyle(color: homeHighlight, fontSize: 30, fontWeight: FontWeight.w800)),
            const Text('Recorded foreground time', style: muted),
            const SizedBox(height: 16),
            if (_apps.isEmpty)
              Text(_hasEvents ? 'No foreground use recorded for this day.' : 'No Android usage history available for this day.', style: muted),
            for (final app in _apps.take(_limit))
              Padding(
                key: ValueKey('usage-${app.packageName}'),
                padding: const EdgeInsets.only(bottom: 13),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(child: Text(app.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: hdsInk, fontSize: 13))),
                    const SizedBox(width: 8),
                    Text(_duration(app.millis), style: const TextStyle(color: hdsInk, fontSize: 13, fontWeight: FontWeight.w600)),
                  ]),
                  const SizedBox(height: 5),
                  ClipRRect(borderRadius: BorderRadius.circular(5), child: LinearProgressIndicator(
                    minHeight: 7, value: app.millis / max,
                    backgroundColor: hdsField, color: homeHighlight,
                  )),
                ]),
              ),
            if (_apps.length > _limit)
              TextButton(
                onPressed: () => setState(() => _limit += 8),
                child: Text('Show more (${_apps.length - _limit})'),
              ),
            const Text('Includes apps with recorded foreground use. Android may retain only recent history; split-screen usage is approximate.', style: muted),
          ],
        ],
      ),
    );
  }
}
