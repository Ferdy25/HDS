import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class JournalSpeech {
  static bool get supported => defaultTargetPlatform == TargetPlatform.android;
  Future<String?> listen(String language) =>
      const MethodChannel('hds/journal/input')
          .invokeMethod<String>('speak', {'lang': language});

  // Android's recognition activity owns recording and handles Back/cancel.
  void dispose() {}
}
