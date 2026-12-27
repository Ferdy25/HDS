import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class JournalSpeech {
  static bool get supported => defaultTargetPlatform == TargetPlatform.android;
  static const _bridge = MethodChannel('hds/journal/voice');
  static JournalSpeech? _owner;
  final void Function(int, String, String) event;
  JournalSpeech(this.event) {
    _owner = this;
    _bridge.setMethodCallHandler((call) async {
      if (call.method == 'event') {
        final m = call.arguments as Map;
        event(m['id'] as int, m['kind'] as String, m['text'] as String? ?? '');
      } else if (call.method == 'progress') {
        event(0, 'progress', call.arguments.toString());
      }
    });
  }
  Future<String> setting(String action) async =>
      await _bridge.invokeMethod<String>(action, <String, dynamic>{}) ??
      'system';
  Future<void> start(int id) => _bridge.invokeMethod<void>('start', {'id': id});
  Future<void> stop(int id) => _bridge.invokeMethod<void>('stop', {'id': id});
  void cancel(int id) {
    unawaited(
      _bridge
          .invokeMethod<void>('cancel', {'id': id})
          .catchError((Object _) {}),
    );
  }

  void dispose() {
    if (_owner != this) return;
    _owner = null;
    _bridge.setMethodCallHandler(null);
  }
}
