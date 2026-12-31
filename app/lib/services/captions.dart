import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Live captions: turns the teacher's speech into text on their phone, which the
/// class room then sends to everyone. Keeps listening until [stop] is called.
class LiveCaptions {
  final _stt = SpeechToText();
  bool _on = false;
  Timer? _restart;

  /// Called with the words heard so far and whether the sentence is finished.
  void Function(String text, bool done)? onText;

  bool get isOn => _on;

  Future<bool> start() async {
    try {
      final ok = await _stt.initialize(
        onStatus: (s) {
          if (_on && (s == 'done' || s == 'notListening')) _again();
        },
        onError: (e) {
          debugPrint('Captions: ${e.errorMsg}');
          if (_on) _again();
        },
      );
      if (!ok) return false;
      _on = true;
      await _listen();
      return true;
    } catch (e) {
      debugPrint('Captions start: $e');
      return false;
    }
  }

  void _again() {
    _restart?.cancel();
    _restart = Timer(const Duration(milliseconds: 400), () {
      if (_on && !_stt.isListening) _listen();
    });
  }

  Future<void> _listen() => _stt.listen(
        onResult: (r) => onText?.call(r.recognizedWords, r.finalResult),
        listenOptions: SpeechListenOptions(
          partialResults: true,
          cancelOnError: false,
          listenMode: ListenMode.dictation,
          listenFor: const Duration(minutes: 10),
          pauseFor: const Duration(seconds: 8),
        ),
      );

  Future<void> stop() async {
    _on = false;
    _restart?.cancel();
    try {
      await _stt.stop();
    } catch (_) {}
  }
}
