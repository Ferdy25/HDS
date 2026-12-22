import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';

/// Local storage only. No change to sync records, vault keys or asset bytes.
const _habitPrefix = 'hds:gz1:';

Uint8List compactJsonBytes(Uint8List bytes) {
  if (bytes.length < 1024) return bytes;
  final packed = const GZipEncoder().encodeBytes(bytes, level: 3);
  return packed.length < bytes.length ? packed : bytes;
}

Uint8List expandJsonBytes(List<int> bytes) {
  // A legacy UTF-8 JSON document cannot start with the gzip signature.
  if (bytes.length >= 3 && bytes[0] == 31 && bytes[1] == 139 && bytes[2] == 8) {
    return const GZipDecoder().decodeBytes(bytes, verify: true);
  }
  return bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
}

Future<Uint8List> compactDocument(Uint8List bytes) => bytes.length >= 65536
    ? compute(compactJsonBytes, bytes)
    : Future.value(compactJsonBytes(bytes));

String packHabit(String json) {
  if (json.length < 2048) return json;
  final bytes = utf8.encode(json);
  final packed = compactJsonBytes(bytes);
  if (packed.length * 4 ~/ 3 + _habitPrefix.length + 4 >= bytes.length) {
    return json;
  }
  return _habitPrefix + base64Encode(packed);
}

String unpackHabit(String stored) => stored.startsWith(_habitPrefix)
    ? utf8.decode(
        const GZipDecoder().decodeBytes(
          base64Decode(stored.substring(_habitPrefix.length)),
          verify: true,
        ),
      )
    : stored;
