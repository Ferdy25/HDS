import 'package:flutter_riverpod/flutter_riverpod.dart';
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

final focusLockPlatformProvider = Provider<FocusLockPlatform>((ref) {
  throw StateError('No active native workspace');
}, dependencies: []);

class FocusLockPlatform {
  const FocusLockPlatform({this.lease});
  final String? lease;

  Map<String, Object?> _args([Map<String, Object?> args = const {}]) => {
    ...args,
    'workspaceLease': lease,
  };

  Future<bool> usageAllowed() async =>
      await _invoke<bool>('usageAllowed') ?? false;
  Future<void> openUsageSettings() async {
    await _invoke<bool>('usageSettings');
  }

  Future<T?> _invoke<T>(
    String method, [
    Map<String, Object?> args = const {},
  ]) => _channel.invokeMethod<T>(method, _args(args));
  Future<List<T>?> _list<T>(String method) =>
      _channel.invokeListMethod<T>(method, _args());
  Future<Map<K, V>?> _map<K, V>(String method) =>
      _channel.invokeMapMethod<K, V>(method, _args());

  static Future<void> selectWorkspace(String? owner, String lease) async {
    if (supported) {
      await _channel.invokeMethod<void>('selectWorkspace', {
        'owner': owner,
        'lease': lease,
      });
    }
  }

  Future<void> importGuestSettings() async {
    if (supported) await _invoke<void>('importGuestSettings');
  }

  static const _channel = MethodChannel('com.hds.app.hds/focus_lock');
  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<bool> consented() async =>
      supported && (await _invoke<bool>('hasConsent') ?? false);
  Future<void> consent() async {
    await _invoke<void>('acceptConsent');
  }

  Future<bool> enabled() async =>
      supported && (await _invoke<bool>('isServiceEnabled') ?? false);
  Future<void> openNotificationSettings() async {
    await _invoke<void>('openNotificationSettings');
  }

  Future<void> openSettings() async {
    await _invoke<void>('openAccessibilitySettings');
  }

  Future<Set<String>> selected() async =>
      (await _list<String>('getSelected') ?? []).toSet();

  Future<List<LockableApp>> apps() async {
    final rows = await _list<dynamic>('getApps') ?? [];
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
    if (await _invoke<bool>('setSelected', {'packages': packages.toList()}) !=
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
    return _map<dynamic, dynamic>('takeBreakRequest');
  }

  Future<void> syncAutoHigh(List<Map<String, Object>> windows) async {
    if (supported) {
      await _invoke<void>('setAutoHighWindows', {'windows': windows});
    }
  }

  Future<List<dynamic>> autoHighCompleted() async =>
      supported ? (await _list<dynamic>('getAutoHighCompleted') ?? []) : [];
  Future<void> acknowledgeAutoHigh(List<String> ids) async {
    if (supported && ids.isNotEmpty) {
      await _invoke<void>('ackAutoHighCompleted', {'ids': ids});
    }
  }

  Future<Map<dynamic, dynamic>> standaloneLock() async =>
      await _map<dynamic, dynamic>('getStandaloneLock') ?? {};

  Future<void> saveStandaloneLock(int start, int end) async {
    if (!supported) throw StateError('App Lock requires Android.');
    await _invoke<void>('setStandaloneLock', {'start': start, 'end': end});
  }

  Future<void> syncIntervention(
    List<Map<String, Object>> windows,
    int activeUntil,
  ) async {
    if (!supported) return;
    await _invoke<void>('setInterventionWindows', {
      'windows': windows,
      'activeUntil': activeUntil,
    });
  }

  Future<Map<dynamic, dynamic>> quietHours() async =>
      await _map<dynamic, dynamic>('getQuietHours') ?? {};
  Future<void> saveQuietHours(bool enabled, int start, int end) async {
    await _invoke<void>('setQuietHours', {
      'enabled': enabled,
      'start': start,
      'end': end,
    });
  }

  Future<List<dynamic>> interventionEvents() async =>
      await _list<dynamic>('getInterventionEvents') ?? [];
  Future<void> acknowledgeEvents(List<String> ids) async {
    await _invoke<void>('ackInterventionEvents', {'ids': ids});
  }

  Future<void> audio(String mode, {int deadline = 0}) async {
    if (supported) {
      await _invoke<void>('focusAudio', {'mode': mode, 'deadline': deadline});
    }
  }

  Future<bool> bannerReady() async =>
      supported && (await _invoke<bool>('focusBannerReady') ?? false);
  Future<void> openBannerSettings() async {
    if (supported) await _invoke<void>('focusBannerSettings');
  }

  Future<bool> takeBannerOpen() async =>
      supported && (await _invoke<bool>('takeBannerOpen') ?? false);
  Future<void> syncBanner(String title, int deadline, int breakUntil) async {
    if (supported) {
      await _invoke<void>('setFocusBanner', {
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
    if (await _invoke<bool>('setSession', args) != true) {
      throw StateError('App Lock sync failed');
    }
  }
}
