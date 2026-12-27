import 'package:flutter_tts/flutter_tts.dart';
import 'package:linguaflow/features/learning/domain/models.dart';

/// Offline audio pronunciation helper powered by `flutter_tts`.
class PronunciationService {
  PronunciationService();

  FlutterTts? _tts;

  Future<void> speak(String text, TargetLanguage language) async {
    try {
      _tts ??= FlutterTts();
      await _tts!.stop();
      await _tts!.setSpeechRate(0.45);
      await _tts!.setLanguage(language.ttsLocale);
      await _tts!.speak(text);
    } catch (_) {
      // Safe no-op in headless widget tests or emulators without TTS voices.
    }
  }

  Future<void> stop() async {
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}
