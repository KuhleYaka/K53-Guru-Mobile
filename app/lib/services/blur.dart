import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Background blur for the camera (Android, native ML Kit processor).
class BackgroundBlurService {
  static const _channel = MethodChannel('k53guru/blur');

  static bool get supported => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Turns blur on or off for a local camera track (its WebRTC track id).
  static Future<bool> set(String trackId, bool on) async {
    if (!supported) return false;
    try {
      await _channel.invokeMethod<bool>(on ? 'enable' : 'disable', {'trackId': trackId});
      return true;
    } catch (e) {
      debugPrint('Background blur: $e');
      return false;
    }
  }
}
