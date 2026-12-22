import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as image;
import 'package:video_compress/video_compress.dart';

Uint8List _encode((Uint8List, int, int, bool) job) {
  final (rgba, width, height, paper) = job;
  final frame = image.Image.fromBytes(
    width: width,
    height: height,
    bytes: rgba.buffer,
    bytesOffset: rgba.offsetInBytes,
    numChannels: 4,
    order: image.ChannelOrder.rgba,
  );
  if (paper) return image.encodePng(frame, level: 8);
  for (int i = 3; i < rgba.length; i += 4) {
    if (rgba[i] != 255) return image.encodePng(frame, level: 7);
  }
  return image.encodeJpg(frame, quality: 80);
}

Future<Uint8List?> encodeImage(Uint8List source, {required bool paper}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(source);
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      final factor = paper
          ? 1.0
          : math.min(1.0, 1920 / math.max(descriptor.width, descriptor.height));
      final codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (descriptor.width * factor).round()),
        targetHeight: math.max(1, (descriptor.height * factor).round()),
      );
      try {
        if (codec.frameCount != 1) return null;
        final frame = (await codec.getNextFrame()).image;
        try {
          final data = await frame.toByteData(
            format: ui.ImageByteFormat.rawStraightRgba,
          );
          if (data == null) return null;
          return await compute(_encode, (
            Uint8List.sublistView(data),
            frame.width,
            frame.height,
            paper,
          ));
        } finally {
          frame.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

Future<(Uint8List, String)?> encodeVideo(String path, int length) async {
  if (!Platform.isAndroid && !Platform.isIOS && !Platform.isMacOS) return null;
  final info = await VideoCompress.getMediaInfo(path);
  final originalMs = info.duration;
  if (originalMs == null ||
      originalMs <= 0 ||
      length * 8000 / originalMs < 1100000) {
    return null;
  }
  final result = await VideoCompress.compressVideo(
    path,
    quality: VideoQuality.Res1280x720Quality,
    includeAudio: true,
    deleteOrigin: false,
  );
  final file = result?.file;
  if (file == null ||
      !await file.exists() ||
      await FileSystemEntity.identical(path, file.path)) {
    return null;
  }
  try {
    final size = await file.length();
    if (result?.isCancel == true ||
        size <= 0 ||
        size >= length ||
        ((result?.duration ?? 0) - originalMs).abs() >
            math.max(250, originalMs * .005)) {
      return null;
    }
    return (await file.readAsBytes(), 'video/mp4');
  } finally {
    try {
      await file.delete();
    } on FileSystemException {
      /* Temporary cache may have been cleared. */
    }
  }
}
