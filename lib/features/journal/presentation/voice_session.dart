import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'dictation_io.dart' if (dart.library.js_interop) 'dictation_web.dart';

/// A user's recording may span many end-of-speech callbacks from the OS.
/// Recognition callbacks only update the draft. Only Apply changes the editor.
class VoiceSession extends ChangeNotifier with WidgetsBindingObserver {
  VoiceSession() {
    WidgetsBinding.instance.addObserver(this);
    speech = JournalSpeech(receive);
    unawaited(setting('status'));
  }
  late final JournalSpeech speech;
  static int _serial = 0;
  int? _turn;
  int _retries = 0, _settings = 0;
  Timer? _restart, _watchdog;
  bool _closed = false;
  bool recording = false, locked = false, paused = false, finishing = false;
  bool ready = false, hasRun = false, downloading = false;
  String engine = 'system', draft = '', partial = '';
  String? error;
  int progress = 0;
  final elapsed = Stopwatch();
  double drag = 0;
  String _prior = '';
  bool discarded = false;
  bool get local => engine == 'local';
  String get transcript => _join(draft, partial);

  String _join(String left, String right) {
    if (right.trim().isEmpty) return left;
    if (left.isEmpty) return right.trim();
    final gap =
        RegExp(r'\s$').hasMatch(left) ||
            RegExp(r'^[,.;:!?]').hasMatch(right.trim())
        ? ''
        : ' ';
    return left + gap + right.trim();
  }

  Future<void> setting(String action) async {
    if (_closed ||
        downloading ||
        (action != 'status' && (recording || finishing))) {
      return;
    }
    final token = ++_settings;
    if (action != 'status') {
      downloading = true;
      progress = 0;
      error = null;
      notifyListeners();
    }
    try {
      final result = await speech.setting(action);
      if (!_closed && _settings == token) engine = result;
    } catch (_) {
      if (action != 'status' && !_closed && token == _settings) {
        error = action == 'download'
            ? 'Download interrupted. Check your connection and storage, then retry.'
            : 'Could not remove the language pack.';
      }
    } finally {
      if (!_closed && token == _settings) {
        downloading = false;
        notifyListeners();
      }
    }
  }

  void begin({bool handsFree = false}) {
    if (_closed || recording || finishing || downloading) return;
    discarded = false;
    _prior = draft;
    recording = true;
    hasRun = true;
    paused = false;
    locked = handsFree;
    drag = 0;
    error = null;
    _retries = 0;
    _startTurn();
    notifyListeners();
  }

  void move(double distance, [double left = 0]) {
    if (!recording || locked) return;
    if (left >= 84 && left > distance.abs()) {
      final id = _turn;
      _turn = null;
      _watchdog?.cancel();
      _restart?.cancel();
      if (id != null) speech.cancel(id);
      elapsed.stop();
      discarded = true;
      ready = recording = false;
      drag = 0;
      draft = _prior;
      partial = '';
      hasRun = draft.trim().isNotEmpty;
      if (!hasRun) elapsed.reset();
      notifyListeners();
      return;
    }
    drag = (distance / 68).clamp(0.0, 1.0);
    if (drag >= 1) {
      locked = true;
      HapticFeedback.selectionClick();
    }
    notifyListeners();
  }

  void release() {
    if (recording && !locked) finish();
  }

  void _startTurn() {
    if (!recording || _closed) return;
    final id = _turn = ++_serial;
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 25), () {
      if (_turn == id && !ready) {
        speech.cancel(id);
        receive(id, 'error', 'timeout');
      }
    });
    unawaited(
      speech.start(id).catchError((Object e) {
        if (_turn != id || _closed) return;
        speech.cancel(id);
        receive(id, 'error', e is PlatformException ? e.code : 'unavailable');
      }),
    );
  }

  void receive(int id, String kind, String value) {
    if (_closed) return;
    if (kind == 'progress') {
      if (downloading) {
        progress = int.tryParse(value) ?? progress;
        notifyListeners();
      }
      return;
    }
    if (id != _turn) return;
    switch (kind) {
      case 'draining':
        finish();
        return;
      case 'background':
        finish(pause: locked);
        return;
      case 'fallback':
        engine = 'system';
      case 'ready':
        if (recording) {
          ready = true;
          elapsed.start();
        }
      case 'partial':
        partial = value;
        _retries = 0;
      case 'final':
        draft = _join(draft, value);
        partial = '';
        _retries = 0;
      case 'end':
      case 'error':
        _watchdog?.cancel();
        _turn = null;
        ready = false;
        draft = transcript;
        partial = '';
        if (recording && kind == 'end' && !local) {
          _restart = Timer(const Duration(milliseconds: 180), _startTurn);
        } else if (recording &&
            kind == 'error' &&
            const {'network', 'busy', 'service'}.contains(value) &&
            _retries++ < 3) {
          _restart = Timer(Duration(milliseconds: 480 * _retries), _startTurn);
        } else {
          if (kind == 'error') {
            error = switch (value) {
              'not-allowed' ||
              'service-not-allowed' => 'Allow microphone access to dictate.',
              'network' =>
                'Connection lost. Check your network or use the offline pack.',
              'model' || 'memory' => 'Could not run the offline model. Free memory or remove the pack to use device speech.',
              'backlog' => 'Transcription could not keep up. Review your text and continue.',
              'microphone' || 'audio-capture' =>
                'Microphone unavailable. Close other recording apps and retry.',
              'timeout' =>
                'Speech service timed out. Review the draft and try again.',
              _ => 'Speech service unavailable. Check device speech settings or try the offline pack.',
            };
          }
          _review();
          return;
        }
      default:
        return;
    }
    notifyListeners();
  }

  void finish({bool pause = false}) {
    if (_closed || finishing) return;
    if (paused && !pause) {
      paused = false;
      notifyListeners();
      return;
    }
    if (!recording) return;
    paused = pause;
    recording = false;
    elapsed.stop();
    _restart?.cancel();
    _watchdog?.cancel();
    final id = _turn;
    if (id == null) {
      _review();
      return;
    }
    finishing = true;
    notifyListeners();
    _watchdog = Timer(Duration(seconds: local ? 120 : 4), () {
      if (_turn == id) {
        speech.cancel(id);
        receive(id, 'error', 'timeout');
      }
    });
    unawaited(
      speech.stop(id).catchError((Object e) {
        if (_closed || _turn != id) return;
        speech.cancel(id);
        receive(id, 'error', 'service');
      }),
    );
  }

  void _review() {
    elapsed.stop();
    ready = false;
    recording = false;
    finishing = false;
    locked = false;
    drag = 0;
    if (draft.trim().isEmpty && !paused) {
      error ??= 'No speech detected. Hold the mic and try again.';
    }
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      if (recording) finish(pause: locked);
    }
  }

  @override
  void dispose() {
    _closed = true;
    WidgetsBinding.instance.removeObserver(this);
    _restart?.cancel();
    _watchdog?.cancel();
    if (_turn != null) speech.cancel(_turn!);
    if (downloading) {
      unawaited(speech.setting('cancelDownload').catchError((Object _) => ''));
    }
    speech.dispose();
    super.dispose();
  }
}
