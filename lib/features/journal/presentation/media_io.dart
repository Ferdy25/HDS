import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

Future<(VideoPlayerController, Future<void> Function())> prepareVideo(
  Uint8List bytes,
  String mime,
) async {
  final temp = await getTemporaryDirectory();
  final dir = await temp.createTemp('hds-playback-');
  try {
    final file = File(
      '${dir.path}/clip.${mime == "video/webm" ? "webm" : "mp4"}',
    );
    await file.writeAsBytes(bytes, flush: true);
    return (
      VideoPlayerController.file(file),
      () async {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      },
    );
  } catch (_) {
    await dir.delete(recursive: true);
    rethrow;
  }
}
