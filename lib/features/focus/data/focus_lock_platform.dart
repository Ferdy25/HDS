import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/focus_lock_window.dart';

class LockableApp {
  final String packageName;
  final String label;
  final Uint8List? icon;
  const LockableApp({
    required this.packageName,
    required this.label,
    this.icon,
  });
}

class FocusLockPlatform {
  static const _channel = MethodChannel('com.hds.app.hds/focus_lock');
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> consented() async =>
      supported && (await _channel.invokeMethod<bool>('hasConsent') ?? false);
  Future<void> consent() async {
    await _channel.invokeMethod<void>('acceptConsent');
  }

  Future<bool> enabled() async =>
      supported &&
      (await _channel.invokeMethod<bool>('isServiceEnabled') ?? false);
  Future<void> openSettings() async {
    await _channel.invokeMethod<void>('openAccessibilitySettings');
  }

  Future<Set<String>> selected() async =>
      (await _channel.invokeListMethod<String>('getSelected') ?? []).toSet();

  Future<List<LockableApp>> apps() async {
    final rows = await _channel.invokeListMethod<dynamic>('getApps') ?? [];
    return rows
        .whereType<Map>()
        .map(
          (row) => LockableApp(
            packageName: row['packageName'].toString(),
            label: row['label'].toString(),
            icon: row['icon'] is Uint8List ? row['icon'] as Uint8List : null,
          ),
        )
        .toList();
  }

  Future<void> saveSelected(Set<String> packages) async {
    if (await _channel.invokeMethod<bool>('setSelected', {
          'packages': packages.toList(),
        }) !=
        true) {
      throw StateError('Unable to save apps');
    }
  }

  Future<String?> readinessProblem() async {
    if (!supported) return 'App Lock requires Android.';
    if (!await consented()) {
      return 'Open Choose apps & permissions and review the disclosure.';
    }
    if (!await enabled()) {
      return 'Enable HDS Focus Lock in Accessibility Settings first.';
    }
    if ((await selected()).isEmpty) return 'Choose at least one app to lock.';
    return null;
  }

  Future<Map<dynamic, dynamic>?> takeBreakRequest() async {
    if (!supported) return null;
    return _channel.invokeMapMethod<dynamic, dynamic>('takeBreakRequest');
  }

  Future<void> syncIntervention(
    List<Map<String, Object>> windows,
    int activeUntil,
  ) async {
    if (!supported) return;
    await _channel.invokeMethod<void>('setInterventionWindows', {
      'windows': windows,
      'activeUntil': activeUntil,
    });
  }

  Future<Map<dynamic, dynamic>> quietHours() async =>
      await _channel.invokeMapMethod<dynamic, dynamic>('getQuietHours') ?? {};
  Future<void> saveQuietHours(bool enabled, int start, int end) async {
    await _channel.invokeMethod<void>('setQuietHours', {
      'enabled': enabled,
      'start': start,
      'end': end,
    });
  }

  Future<List<dynamic>> interventionEvents() async =>
      await _channel.invokeListMethod<dynamic>('getInterventionEvents') ?? [];
  Future<void> acknowledgeEvents(List<String> ids) async {
    await _channel.invokeMethod<void>('ackInterventionEvents', {'ids': ids});
  }

  Future<void> audio(String mode, {int deadline = 0}) async {
    if (supported) {
      await _channel.invokeMethod<void>('focusAudio', {
        'mode': mode,
        'deadline': deadline,
      });
    }
  }

  Future<bool> takeBannerOpen() async =>
      supported &&
      (await _channel.invokeMethod<bool>('takeBannerOpen') ?? false);
  Future<void> syncBanner(String title, int deadline, int breakUntil) async {
    if (supported) {
      await _channel.invokeMethod<void>('setFocusBanner', {
        'title': title,
        'deadline': deadline,
        'breakUntil': breakUntil,
      });
    }
  }

  Future<void> sync(FocusLockWindow? window) async {
    if (!supported) return;
    final args =
        window?.toArguments() ??
        {'sessionId': '', 'deadline': 0, 'breakUntil': 0};
    if (await _channel.invokeMethod<bool>('setSession', args) != true) {
      throw StateError('App Lock sync failed');
    }
  }
}
