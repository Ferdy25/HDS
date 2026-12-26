import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

class JournalSpeech {
  static JSFunction? get _factory =>
      globalContext.getProperty<JSFunction?>('SpeechRecognition'.toJS) ??
      globalContext.getProperty<JSFunction?>('webkitSpeechRecognition'.toJS);
  static bool get supported => _factory != null;
  web.SpeechRecognition? _session;
  Completer<String?>? _reply;

  Future<String?> listen(String language) async {
    final api = _factory;
    if (api == null) throw PlatformException(code: 'unavailable');
    final session = api.callAsConstructor<web.SpeechRecognition>();
    final reply = Completer<String?>();
    _reply = reply;
    _session = session;
    session
      ..lang = language
      ..continuous = false
      ..interimResults = false
      ..maxAlternatives = 1
      ..onresult = ((web.SpeechRecognitionEvent event) {
        if (reply.isCompleted || event.results.length == 0) return;
        final result = event.results.item(0);
        if (result.length > 0) reply.complete(result.item(0).transcript);
      }).toJS
      ..onerror = ((web.SpeechRecognitionErrorEvent event) {
        if (!reply.isCompleted) {
          reply.completeError(PlatformException(code: event.error));
        }
      }).toJS
      ..onend = ((web.Event _) {
        if (!reply.isCompleted) reply.complete(null);
      }).toJS;
    try {
      session.start();
      return await reply.future.timeout(const Duration(seconds: 60));
    } finally {
      dispose();
    }
  }

  void dispose() {
    final session = _session;
    _session = null;
    if (session == null) return;
    final reply = _reply;
    _reply = null;
    if (reply != null && !reply.isCompleted) reply.complete(null);
    session
      ..onresult = null
      ..onerror = null
      ..onend = null;
    session.abort();
  }
}
