import 'dart:typed_data';

import 'package:image_picker/image_picker.dart' show XFile;

import 'import_io.dart'
    if (dart.library.js_interop) 'import_web.dart'
    as platform;

/// Only imports pass through this path. Reopening, syncing and copying use
/// the exact stored bytes, so a file is never transcoded repeatedly.
Future<Uint8List> prepareImage(Uint8List source, {bool paper = false}) async {
  if (source.length < 48 * 1024) return source;
  final jpeg = source[0] == 255 && source[1] == 216;
  final png =
      source[0] == 137 && source[1] == 80 && source[2] == 78 && source[3] == 71;
  if (!jpeg && !png) return source;
  if (png) {
    final data = ByteData.sublistView(source);
    for (int i = 8; i + 12 <= source.length;) {
      final type = data.getUint32(i + 4);
      if (type == 0x6163544c) return source; // Animated PNG
      if (type == 0x49444154) break;
      i += data.getUint32(i) + 12;
    }
  }
  try {
    final smaller = await platform.encodeImage(source, paper: paper);
    if (smaller != null &&
        smaller.isNotEmpty &&
        smaller.length < source.length) {
      return smaller;
    }
  } catch (_) {
    // Retain the original if the codec is unavailable or the image is invalid.
  }
  return source;
}

Future<(Uint8List, String)> prepareImport(
  XFile file, {
  required bool video,
}) async {
  if (!video) {
    final data = await prepareImage(await file.readAsBytes());
    final mime = data.length < 12
        ? null
        : switch (data.first) {
            255 => 'image/jpeg',
            137 => 'image/png',
            82 => 'image/webp',
            _ => null,
          };
    return (data, mime ?? file.mimeType ?? 'application/octet-stream');
  }
  final length = await file.length();
  if (length >= 512 * 1024) {
    try {
      final encoded = await platform.encodeVideo(file.path, length);
      if (encoded != null &&
          encoded.$1.isNotEmpty &&
          encoded.$1.length < length) {
        return encoded;
      }
    } catch (_) {
      // Never lose the original clip when a device rejects its codec.
    }
  }
  return (
    await file.readAsBytes(),
    file.mimeType ??
        (file.name.toLowerCase().endsWith('.webm')
            ? 'video/webm'
            : 'video/mp4'),
  );
}
