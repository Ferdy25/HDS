import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart' as web;
import 'package:video_player/video_player.dart';

Future<String> _source(Stream<Uint8List> blocks, String mime) async {
  final parts = <JSAny>[];
  await for (final block in blocks) {
    parts.add(block.toJS);
  }
  return web.URL.createObjectURL(
    web.Blob(parts.toJS, web.BlobPropertyBag(type: mime)),
  );
}

Future<(VideoPlayerController, Future<void> Function())> prepareVideo(
  Stream<Uint8List> blocks,
  String mime,
) async {
  final url = await _source(blocks, mime);
  return (
    VideoPlayerController.networkUrl(Uri.parse(url)),
    () async {
      web.URL.revokeObjectURL(url);
    },
  );
}

Future<Uint8List?> videoFrame(
  Stream<Uint8List> blocks,
  String mime,
  int ms,
) async {
  final url = await _source(blocks, mime);
  final v = web.HTMLVideoElement()
    ..muted = true
    ..playsInline = true
    ..preload = 'auto';
  const timeout = Duration(seconds: 8);
  try {
    final ready = v.onLoadedData.first;
    v.src = url;
    await ready.timeout(timeout);
    if (ms > 0 && v.duration.isFinite && v.duration > .08) {
      final seek = v.onSeeked.first;
      v.currentTime = math.min(ms / 1000, v.duration - .05);
      await seek.timeout(timeout);
    }
    if (v.videoWidth <= 0 || v.videoHeight <= 0) return null;
    final k = math.min(1, 512 / math.max(v.videoWidth, v.videoHeight));
    final c = web.HTMLCanvasElement()
      ..width = math.max(1, (v.videoWidth * k).round())
      ..height = math.max(1, (v.videoHeight * k).round());
    (c.getContext('2d') as web.CanvasRenderingContext2D).drawImage(
      v,
      0,
      0,
      c.width,
      c.height,
    );
    final result = Completer<web.Blob?>();
    c.toBlob(
      ((web.Blob? data) => result.complete(data)).toJS,
      'image/jpeg',
      .78.toJS,
    );
    final blob = await result.future.timeout(timeout);
    return blob == null
        ? null
        : (await blob.arrayBuffer().toDart).toDart.asUint8List();
  } finally {
    v.pause();
    v.removeAttribute('src');
    v.load();
    web.URL.revokeObjectURL(url);
  }
}
