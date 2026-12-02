import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

class VoiceAnnouncer {
  static const double defaultVolume = 0.45;

  final FlutterTts _tts = FlutterTts();
  final Map<String, DateTime> _lastSpokenByKey = {};
  bool _initialized = false;
  bool enabled = true;
  Future<void> _speakQueue = Future.value();

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      if (!kIsWeb && Platform.isIOS) {
        // Keep shared AVAudioSession active in playAndRecord/voiceChat using
        // Bluetooth HFP + mixWithOthers (avoid A2DP route gain jumps mid-call).
        await _tts.setSharedInstance(true);
        await _tts.autoStopSharedSession(false);
        await _tts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playAndRecord,
          [
            IosTextToSpeechAudioCategoryOptions.allowBluetooth,
            IosTextToSpeechAudioCategoryOptions.mixWithOthers,
          ],
          IosTextToSpeechAudioMode.voiceChat,
        );
      } else if (!kIsWeb && Platform.isAndroid) {
        await _tts.setAudioAttributesForNavigation();
      }
      await _tts.setLanguage('ja-JP');
      await _tts.setSpeechRate(0.52);
      await _tts.setVolume(defaultVolume);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(true);
    } catch (_) {
      // Ignore TTS init failures on headless/test devices
    }
  }

  /// Speaks [message] in Japanese to the rider's intercom, suppressing repeats
  /// for the same [categoryKey] within [cooldown] and serializing utterances
  /// at a fixed volume so announcements never spike unexpectedly.
  Future<void> announce(
    String message, {
    String? categoryKey,
    Duration cooldown = const Duration(seconds: 6),
  }) async {
    if (!enabled) return;
    if (categoryKey != null) {
      final now = DateTime.now();
      final last = _lastSpokenByKey[categoryKey];
      if (last != null && now.difference(last) < cooldown) {
        return;
      }
      _lastSpokenByKey[categoryKey] = now;
    }

    _speakQueue = _speakQueue.then((_) async {
      if (!enabled) return;
      try {
        await init();
        await _tts.setVolume(defaultVolume);
        await _tts.speak(message).timeout(const Duration(seconds: 5));
      } catch (_) {
        // Ignore TTS runtime errors or timeouts
      }
    });
    return _speakQueue;
  }

  Future<void> dispose() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
