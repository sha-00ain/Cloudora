import 'package:flutter_tts/flutter_tts.dart';

/// Reads text aloud with the phone's own text-to-speech voice (nothing is sent
/// to a server by Cloudora; the voice engine belongs to the operating system).
abstract interface class TextReader {
  /// Speaks [text]; returns false when the device has no usable voice.
  Future<bool> speak(String text, String languageCode);
  Future<void> stop();
}

class SystemTextReader implements TextReader {
  FlutterTts? _tts;

  static String localeFor(String languageCode) =>
      languageCode == 'bn' ? 'bn-BD' : 'en-US';

  @override
  Future<bool> speak(String text, String languageCode) async {
    try {
      final tts = _tts ??= FlutterTts();
      final locale = localeFor(languageCode);
      final available = await tts.isLanguageAvailable(locale);
      if (available == false || available == 0) return false;
      await tts.setLanguage(locale);
      await tts.stop();
      await tts.speak(text);
      return true;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _tts?.stop();
    } on Object {
      // Nothing was speaking.
    }
  }
}
