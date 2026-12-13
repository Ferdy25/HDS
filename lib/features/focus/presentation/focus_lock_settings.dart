import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/material.dart';

import '../data/focus_lock_platform.dart';

Future<void> showFocusLockSettings(BuildContext context) async {
  final platform = ProviderScope.containerOf(
    context,
    listen: false,
  ).read(focusLockPlatformProvider);
  try {
    if (!await platform.consented()) {
      if (!context.mounted) return;
      final agreed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('App Lock permission'),
          content: const Text(
            'HDS uses Android Accessibility to detect the foreground app package and show a blocking screen over apps you choose during focus or prompt you about pending habits when you enable Anti-Intervention. It does not read screen contents, messages, or passwords. App selection and the focus deadline are stored locally; no app activity is uploaded. You can disable the service anytime in Android Settings.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Not now'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Agree & continue'),
            ),
          ],
        ),
      );
      if (agreed != true) return;
      await platform.consent();
    }
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const FocusLockSettingsScreen()),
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
  Set<String> _selected = {};
  bool _loading = true;
  bool _enabled = false;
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
      if (mounted) {
        setState(() {
          _apps = apps;
          _selected = selected.intersection(
            apps.map((a) => a.packageName).toSet(),
          );
          _enabled = enabled;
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
      if (mounted) setState(() => _enabled = enabled);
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
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    appBar: AppBar(
      title: const Text('App Lock'),
      backgroundColor: Colors.white,
    ),
    body: SafeArea(
      child: _loading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        _enabled
                            ? 'Accessibility service enabled'
                            : 'Accessibility service is off',
                        style: TextStyle(
                          color: _enabled
                              ? Colors.green
                              : Colors.orange.shade900,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: () async {
                          try {
                            await _platform.openSettings();
                          } catch (_) {
                            if (mounted) {
                              setState(
                                () =>
                                    _error = 'Unable to open Android Settings.',
                              );
                            }
                          }
                        },
                        icon: const Icon(Icons.settings_outlined),
                        label: const Text('Accessibility settings'),
                      ),
                      OutlinedButton.icon(
                        onPressed: _quietHours,
                        icon: const Icon(Icons.bedtime_outlined),
                        label: const Text('Quiet hours'),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Choose distracting apps · ${_selected.length} selected',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      const Text(
                        'Your app selection is shared across habits. Essential system controls, dialer and launcher are excluded. Other built-in apps can be selected.',
                      ),
                      if (_error != null)
                        Text(
                          _error!,
                          style: const TextStyle(color: Colors.red),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: _apps.isEmpty
                      ? const Center(child: Text('No eligible installed apps.'))
                      : GridView.builder(
                          padding: const EdgeInsets.all(20),
                          itemCount: _apps.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 4,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 10,
                                childAspectRatio: .9,
                              ),
                          itemBuilder: (context, index) {
                            final app = _apps[index];
                            final selected = _selected.contains(
                              app.packageName,
                            );
                            return InkWell(
                              borderRadius: BorderRadius.circular(16),
                              onTap: _saving
                                  ? null
                                  : () => setState(() {
                                      if (selected) {
                                        _selected.remove(app.packageName);
                                      } else {
                                        _selected.add(app.packageName);
                                      }
                                    }),
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: selected
                                      ? const Color(0xFFFFDBA6)
                                      : Colors.white,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: selected
                                        ? const Color(0xFFC44F00)
                                        : Colors.grey.shade300,
                                  ),
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        if (app.icon != null)
                                          Image.memory(
                                            app.icon!,
                                            width: 44,
                                            height: 44,
                                          )
                                        else
                                          const Icon(Icons.apps, size: 44),
                                        if (selected)
                                          const Positioned(
                                            right: -4,
                                            bottom: -4,
                                            child: CircleAvatar(
                                              radius: 11,
                                              backgroundColor: Color(
                                                0xFFC44F00,
                                              ),
                                              child: Icon(
                                                Icons.lock,
                                                size: 12,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      app.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(_saving ? 'Saving...' : 'Save selection'),
                    ),
                  ),
                ),
              ],
            ),
    ),
  );
}
