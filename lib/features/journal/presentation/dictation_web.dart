import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

class JournalSpeech {
  static JSFunction? get _factory =>
      globalContext.getProperty<JSFunction?>('SpeechRecognition'.toJS) ??
      globalContext.getProperty<JSFunction?>('webkitSpeechRecognition'.toJS);
  static bool get supported => _factory != null;
  final void Function(int, String, String) event;
  JournalSpeech(this.event);
  web.SpeechRecognition? _session;
  int? _id;
  Future<String> setting(String action) async => 'browser';

  Future<void> start(int id) async {
    final api = _factory;
    if (api == null) throw PlatformException(code: 'unavailable');
    final session = api.callAsConstructor<web.SpeechRecognition>();
    _id = id;
    _session = session;
    var delivered = 0;
    var problem = '';
    session
      ..lang = web.window.navigator.language
      ..continuous = true
      ..interimResults = true
      ..maxAlternatives = 1
      ..onstart = ((web.Event _) {
        event(id, 'ready', '');
      }).toJS
      ..onresult = ((web.SpeechRecognitionEvent e) {
        if (_id != id) return;
        final pending = <String>[];
        for (int i = delivered; i < e.results.length; ++i) {
          final result = e.results.item(i);
          if (result.length == 0) continue;
          final text = result.item(0).transcript.trim();
          if (result.isFinal) {
            delivered = i + 1;
            event(id, 'final', text);
          } else {
            pending.add(text);
          }
        }
        event(id, 'partial', pending.join(' '));
      }).toJS
      ..onerror = ((web.SpeechRecognitionErrorEvent e) {
        if (e.error != 'no-speech' && e.error != 'aborted') problem = e.error;
      }).toJS
      ..onend = ((web.Event _) {
        if (_id != id) return;
        _detach();
        event(id, problem.isEmpty ? 'end' : 'error', problem);
      }).toJS;
    session.start();
  }

  Future<void> stop(int id) async {
    if (id == _id) _session?.stop();
  }

  void _detach() {
    _session
      ?..onstart = null
      ..onresult = null
      ..onerror = null
      ..onend = null;
    _session = null;
    _id = null;
  }

  void cancel(int id) {
    if (id != _id) return;
    final session = _session;
    _detach();
    session?.abort();
  }

  void dispose() {
    if (_id != null) cancel(_id!);
  }
}
