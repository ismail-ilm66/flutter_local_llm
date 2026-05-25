import 'package:flutter_tts/flutter_tts.dart';
import 'dart:io' show Platform;

class TextToSpeechService {
  final FlutterTts _flutterTts = FlutterTts();

  /// Rewrites numeric runs so the engine does not expand them as cardinals
  /// ("300" → "three hundred") or scale words ("…billion"). Spacing digits
  /// (`3 0 0`) yields per-digit speech ("three zero zero"), which matches
  /// typical client preference for notifications and short UI strings.
  static String normalizeNumbersForSpeech(String text) {
    return text.replaceAllMapped(
      RegExp(r'\d[\d,]*(?:\.\d+)?|\d+\.\d+'),
      (match) {
        final s = match.group(0)!;
        if (s.contains('.')) {
          final idx = s.indexOf('.');
          final intPart = s.substring(0, idx).replaceAll(',', '');
          final decPart = s.substring(idx + 1);
          if (intPart.isEmpty) {
            return 'point ${decPart.split('').join(' ')}';
          }
          return '${intPart.split('').join(' ')} point ${decPart.split('').join(' ')}';
        }
        return s.replaceAll(',', '').split('').join(' ');
      },
    );
  }

  /// Detects the BCP-47 language code from the script/diacritics in [text].
  /// Covers all languages supported by the app's l10n.
  static String detectLanguage(String text) {
    if (RegExp(r'[一-龥]').hasMatch(text)) return 'zh-CN';
    if (RegExp(r'[가-힣ᄀ-ᇿ㄰-㆏]').hasMatch(text)) {
      return 'ko-KR';
    }
    if (RegExp(r'[぀-ゟ゠-ヿ]').hasMatch(text)) return 'ja-JP';
    if (RegExp(r'[؀-ۿ]').hasMatch(text)) return 'ar-SA';
    // Latin-script languages detected via distinctive characters.
    if (RegExp(r'[ßäöüÄÖÜ]').hasMatch(text)) return 'de-DE';
    if (RegExp(r'[ñ¡¿áéíóúü]', caseSensitive: false).hasMatch(text)) {
      return 'es-ES';
    }
    if (RegExp(r'[àâçèéêëîïôùûœæ]', caseSensitive: false).hasMatch(text)) {
      return 'fr-FR';
    }
    return 'en-US';
  }

  Future<void> initTts() async {
    await _flutterTts.setSpeechRate(0.5);
    await _flutterTts.setVolume(1.0);
    await _flutterTts.setPitch(1.0);

    if (Platform.isIOS) {
      // awaitSpeakCompletion can deadlock on iOS when audio is already active;
      // keep it only for Android where it works reliably.
      await _flutterTts.setSharedInstance(true);
      await _flutterTts.setIosAudioCategory(
        IosTextToSpeechAudioCategory.playback,
        [
          IosTextToSpeechAudioCategoryOptions.allowBluetooth,
          IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
          IosTextToSpeechAudioCategoryOptions.mixWithOthers,
          IosTextToSpeechAudioCategoryOptions.defaultToSpeaker,
        ],
      );
    } else {
      await _flutterTts.awaitSpeakCompletion(true);
    }
  }

  /// Detects language from the text content and speaks accordingly.
  Future<void> speak(String text) async {
    if (text.isEmpty) return;
    final languageCode = detectLanguage(text);
    final toSpeak = normalizeNumbersForSpeech(text);
    await _flutterTts.setLanguage(languageCode);
    await _flutterTts.speak(toSpeak);
  }

  Future<void> stop() async {
    await _flutterTts.stop();
  }

  Future<void> pause() async {
    await _flutterTts.pause();
  }

  Future<void> setRate(double rate) async {
    await _flutterTts.setSpeechRate(rate);
  }
}
