import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

Future<T> _withClip<T>(
  Stream<Uint8List> blocks,
  String mime,
  Future<T> Function(File file, Future<void> Function() release) use,
) async {
  final dir = await (await getTemporaryDirectory()).createTemp('hds-playback-');
  Future<void> release() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  try {
    final file = File(
      '${dir.path}/clip.${mime == "video/webm" ? "webm" : "mp4"}',
    );
    final sink = file.openWrite();
    try {
      await sink.addStream(blocks);
    } finally {
      await sink.close();
    }
    return await use(file, release);
  } catch (_) {
    await release();
    rethrow;
  }
}

Future<(VideoPlayerController, Future<void> Function())> prepareVideo(
  Stream<Uint8List> blocks,
  String mime,
) => _withClip(
  blocks,
  mime,
  (file, release) async => (VideoPlayerController.file(file), release),
);

Future<Uint8List?> videoFrame(Stream<Uint8List> blocks, String mime, int ms) =>
    _withClip(blocks, mime, (file, release) async {
      try {
        const channel = MethodChannel('hds/journal/poster');
        return await channel.invokeMethod<Uint8List>('preview', {
          'path': file.path,
          'ms': ms,
        });
      } finally {
        await release();
      }
    });
