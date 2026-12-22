import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;

Future<Uint8List?> encodeImage(Uint8List source, {required bool paper}) async {
  final bmp = await web.window
      .createImageBitmap(web.Blob([source.toJS].toJS))
      .toDart;
  try {
    final factor = paper
        ? 1.0
        : math.min(1.0, 1920 / math.max(bmp.width, bmp.height));
    final canvas = web.HTMLCanvasElement()
      ..width = math.max(1, (bmp.width * factor).round())
      ..height = math.max(1, (bmp.height * factor).round());
    final ctx = canvas.getContext('2d') as web.CanvasRenderingContext2D;
    ctx.drawImage(bmp, 0, 0, canvas.width, canvas.height);
    final ready = Completer<web.Blob?>();
    canvas.toBlob(
      ((web.Blob? blob) => ready.complete(blob)).toJS,
      paper ? 'image/png' : 'image/webp',
      .80.toJS,
    );
    final blob = await ready.future;
    if (blob == null || blob.size >= source.length) return null;
    return (await blob.arrayBuffer().toDart).toDart.asUint8List();
  } finally {
    bmp.close();
  }
}

// Use playback capture only for short local imports. Stop on stalls or hidden
// tabs: background frame throttling can otherwise silently damage a recording.
Future<(Uint8List, String)?> encodeVideo(String path, int length) async {
  final mime = [
    'video/mp4;codecs=avc1.42E01E,mp4a.40.2',
    'video/webm;codecs=vp8,opus',
  ].where((value) => web.MediaRecorder.isTypeSupported(value)).firstOrNull;
  if (mime == null || !path.startsWith('blob:') || web.document.hidden) {
    return null;
  }
  final player = web.HTMLVideoElement()
    ..muted = true
    ..playsInline = true
    ..preload = 'auto';
  web.MediaStream? capture;
  web.MediaStream? output;
  web.MediaRecorder? rec;
  Timer? timer;
  try {
    final loaded = player.onLoadedData.first;
    player.src = path;
    await loaded.timeout(const Duration(seconds: 6));
    final seconds = player.duration.toDouble();
    if (!seconds.isFinite ||
        seconds <= 0 ||
        seconds > 60 ||
        length * 8 / seconds < 1900000) {
      return null;
    }
    final w = player.videoWidth, h = player.videoHeight;
    if (w == 0 || h == 0) return null;
    final k = math.min(1.0, 1280 / math.max(w, h));
    final surface = web.HTMLCanvasElement()
      ..width = (w * k / 2).round() * 2
      ..height = (h * k / 2).round() * 2;
    final ctx = surface.getContext('2d') as web.CanvasRenderingContext2D;
    void frame() => ctx.drawImage(player, 0, 0, surface.width, surface.height);
    frame();
    capture = player.captureStream();
    output = surface.captureStream(30);
    final audio = capture.getAudioTracks().toDart;
    if (audio.length != 1) return null;
    output.addTrack(audio.first);
    final recorder = web.MediaRecorder(
      output,
      web.MediaRecorderOptions(
        mimeType: mime,
        videoBitsPerSecond: 1400000,
        audioBitsPerSecond: 96000,
      ),
    );
    rec = recorder;
    final chunks = <JSAny>[];
    final finished = Completer<bool>();
    void finish(bool ok) {
      if (!finished.isCompleted) finished.complete(ok);
    }

    recorder.ondataavailable = ((web.BlobEvent ev) {
      if (ev.data.size > 0) chunks.add(ev.data);
    }).toJS;
    recorder.onstop = ((web.Event e) => finish(player.ended)).toJS;
    recorder.onerror = ((web.Event e) => finish(false)).toJS;
    player.onended = ((web.Event e) {
      if (recorder.state != 'inactive') recorder.stop();
    }).toJS;
    player.onerror = ((web.Event e) => finish(false)).toJS;
    player.onwaiting = ((web.Event e) => finish(false)).toJS;
    recorder.start();
    await player.play().toDart.timeout(const Duration(seconds: 3));
    timer = Timer.periodic(const Duration(milliseconds: 33), (_) {
      if (web.document.hidden) {
        finish(false);
      } else {
        frame();
      }
    });
    if (!await finished.future.timeout(Duration(seconds: seconds.ceil() + 4)) ||
        chunks.isEmpty) {
      return null;
    }
    final type = mime.split(';').first;
    final clip = web.Blob(chunks.toJS, web.BlobPropertyBag(type: type));
    if (clip.size >= length || clip.size < 1024) return null;
    return ((await clip.arrayBuffer().toDart).toDart.asUint8List(), type);
  } finally {
    timer?.cancel();
    if (rec != null && rec.state != 'inactive') rec.stop();
    player.pause();
    for (final stream in [output, capture]) {
      if (stream != null) {
        for (final track in stream.getTracks().toDart) {
          track.stop();
        }
      }
    }
    player.removeAttribute('src');
    player.load();
  }
}
