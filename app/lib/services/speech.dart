import 'package:flutter_tts/flutter_tts.dart';

/// Reads questions, answers and notes aloud (Access > Read questions aloud).
abstract final class Speech {
  static final _tts = FlutterTts();

  static const _locales = {
    'en': 'en-ZA',
    'zu': 'zu-ZA',
    'xh': 'xh-ZA',
    'af': 'af-ZA',
    'st': 'st-ZA',
    'tn': 'tn-ZA',
  };

  static Future<void> say(String text, [String? language]) async {
    await _tts.stop();
    final locale = _locales[language] ?? 'en-ZA';
    // Fall back to English if the phone has no voice for this language.
    final ok = await _tts.isLanguageAvailable(locale);
    await _tts.setLanguage(ok == true ? locale : 'en-ZA');
    await _tts.setSpeechRate(0.45);
    await _tts.speak(text);
  }

  static Future<void> stop() => _tts.stop();
}
