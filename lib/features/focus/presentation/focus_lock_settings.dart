import '../../home/presentation/widgets/hds_dark_theme.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';

import '../data/focus_lock_platform.dart';
import '../../auth/presentation/feature_permissions.dart';

Future<void> showFocusLockSettings(BuildContext context) async {
  final platform = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(focusLockPlatformProvider);
  try {
    if (!FocusLockPlatform.supported) return;
    await requestAppLockAccess(context, platform);
    if (!context.mounted) return;
    if (!await platform.consented()) return;
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (c) => Theme(
          data: hdsDarkTheme(c),
          child: const FocusLockSettingsScreen(),
        ),
      ),
    );
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Unable to open App Lock settings.')),
      );
    }
  }
}

class FocusLockSettingsScreen extends ConsumerStatefulWidget {
  const FocusLockSettingsScreen({super.key});
  @override
  ConsumerState<FocusLockSettingsScreen> createState() =>
      _FocusLockSettingsScreenState();
}

class _FocusLockSettingsScreenState
    extends ConsumerState<FocusLockSettingsScreen>
    with WidgetsBindingObserver {
  late final FocusLockPlatform _platform;
  List<LockableApp> _apps = [];
  String _query = '';
  Set<String> _selected = {};
  bool _loading = true;
  bool _enabled = false;
  bool _usage = false;
  bool _saving = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _platform = ref.read(focusLockPlatformProvider);
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  Future<void> _load() async {
    try {
      final apps = await _platform.apps();
      final selected = await _platform.selected();
      final enabled = await _platform.enabled();
      final usage = await _platform.usageAllowed();
      if (mounted) {
        setState(() {
          _apps = [...apps]
            ..sort(
              (a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
            );
          _selected = selected.intersection(
            apps.map((a) => a.packageName).toSet(),
          );
          _enabled = enabled;
          _usage = usage;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Unable to load applications.';
        });
      }
    }
  }

  Future<void> _refreshPermission() async {
    try {
      final enabled = await _platform.enabled();
      final usage = await _platform.usageAllowed();
      if (mounted) {
        setState(() {
          _enabled = enabled;
          _usage = usage;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = 'Unable to check permission.');
    }
  }

  Future<void> _quietHours() async {
    try {
      final v = await _platform.quietHours();
      if (!mounted) return;
      var enabled = v['enabled'] == true;
      var start = v['start'] as int? ?? 1320;
      var end = v['end'] as int? ?? 420;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => StatefulBuilder(
          builder: (c, update) {
            TimeOfDay time(int m) => TimeOfDay(hour: m ~/ 60, minute: m % 60);
            Future<void> pick(bool first) async {
              final value = await showTimePicker(
                context: c,
                initialTime: time(first ? start : end),
              );
              if (value != null && c.mounted) {
                update(() {
                  if (first) {
                    start = value.hour * 60 + value.minute;
                  } else {
                    end = value.hour * 60 + value.minute;
                  }
                });
              }
            }

            return AlertDialog(
              title: const Text('Quiet hours'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SwitchListTile(
                    title: const Text('Enable'),
                    value: enabled,
                    onChanged: (x) => update(() => enabled = x),
                  ),
                  ListTile(
                    title: const Text('Start'),
                    trailing: Text(time(start).format(c)),
                    onTap: () => pick(true),
                  ),
                  ListTile(
                    title: const Text('End'),
                    trailing: Text(time(end).format(c)),
                    onTap: () => pick(false),
                  ),
                  const Text(
                    'Suppress intervention prompts and follow-up notifications during this interval.',
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('Save'),
                ),
              ],
            );
          },
        ),
      );
      if (ok == true) await _platform.saveQuietHours(enabled, start, end);
    } catch (e) {
      if (mounted) setState(() => _error = 'Unable to save quiet hours.');
    }
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _platform.saveSelected(_selected);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Unable to save selection.';
        });
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshPermission();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final visible = filterLockableApps(_apps, _query);
    return Scaffold(
      backgroundColor: homeBackground,
      appBar: AppBar(
        title: const Text('App Lock'),
        backgroundColor: homeBackground,
      ),
      body: SafeArea(
        bottom: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Card(
                            color: homeGlass,
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        _enabled
                                            ? Icons.verified_user_outlined
                                            : Icons.info_outline,
                                        color: _enabled
                                            ? Colors.green
                                            : homeHighlight,
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          _enabled
                                              ? 'Accessibility service enabled'
                                              : 'Accessibility service is off',
                                          style: const TextStyle(
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  Wrap(
                                    spacing: 8,
                                    children: [
                                      TextButton.icon(
                                        onPressed: () async {
                                          await requestAppLockAccess(
                                            context,
                                            _platform,
                                          );
                                          if (mounted) {
                                            await _refreshPermission();
                                          }
                                        },
                                        icon: const Icon(
                                          Icons.settings_outlined,
                                        ),
                                        label: const Text('Permissions'),
                                      ),
                                      TextButton.icon(
                                        onPressed: _quietHours,
                                        icon: const Icon(
                                          Icons.bedtime_outlined,
                                        ),
                                        label: const Text('Quiet hours'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Card(
                            color: homeGlass,
                            child: ListTile(
                              leading: Icon(
                                _usage
                                    ? Icons.verified_user_outlined
                                    : Icons.shield_outlined,
                              ),
                              title: Text(
                                _usage
                                    ? 'Usage access enabled'
                                    : 'Check apps after Overview',
                              ),
                              subtitle: const Text(
                                'Optional Android usage access checks recent app switches during App Lock. HDS keeps only the latest app in memory. Tap to manage.',
                              ),
                              trailing: const Icon(Icons.open_in_new),
                              onTap: () async {
                                try {
                                  await _platform.openUsageSettings();
                                } catch (_) {
                                  if (mounted) {
                                    setState(
                                      () => _error = 'Open Usage access in Android Settings.',
                                    );
                                  }
                                }
                              },
                            ),
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            onChanged: (value) =>
                                setState(() => _query = value),
                            decoration: InputDecoration(
                              hintText: 'Search apps',
                              prefixIcon: const Icon(Icons.search),
                              filled: true,
                              fillColor: hdsField,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '${_selected.length} selected · ${visible.length} apps',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          const Text(
                            'Your app selection is shared across habits in this workspace. Essential system controls, dialer and launcher are excluded.',
                          ),
                          if (_error != null)
                            Text(
                              _error!,
                              style: const TextStyle(color: Colors.red),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (visible.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Center(
                          child: Text(
                            _apps.isEmpty
                                ? 'No eligible installed apps.'
                                : 'No matching apps.',
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                      sliver: SliverList.builder(
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final app = visible[index];
                          final selected = _selected.contains(app.packageName);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Material(
                              color: selected ? hdsSelected : homeGlass,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                                side: BorderSide(
                                  color: selected ? homeHighlight : hdsLine,
                                ),
                              ),
                              child: CheckboxListTile(
                                key: ValueKey(app.packageName),
                                value: selected,
                                activeColor: homeHighlight,
                                secondary: app.icon == null
                                    ? const Icon(Icons.apps, size: 40)
                                    : Image.memory(
                                        app.icon!,
                                        width: 40,
                                        height: 40,
                                        errorBuilder: (_, _, _) =>
                                            const Icon(Icons.apps, size: 40),
                                      ),
                                title: Text(
                                  app.label,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  app.packageName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                onChanged: _saving
                                    ? null
                                    : (value) => setState(() {
                                        if (value == true) {
                                          _selected.add(app.packageName);
                                        } else {
                                          _selected.remove(app.packageName);
                                        }
                                      }),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
      ),
      bottomNavigationBar: _loading
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_saving ? 'Saving...' : 'Save selection'),
                ),
              ),
            ),
    );
  }
}

List<LockableApp> filterLockableApps(List<LockableApp> apps, String query) {
  final needle = query.trim().toLowerCase();
  return apps
      .where(
        (app) =>
            app.label.toLowerCase().contains(needle) ||
            app.packageName.toLowerCase().contains(needle),
      )
      .toList();
}
