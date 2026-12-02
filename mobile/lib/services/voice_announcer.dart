import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

class VoiceAnnouncer {
  final FlutterTts _tts = FlutterTts();
  final Map<String, DateTime> _lastSpokenByKey = {};
  bool _initialized = false;
  bool enabled = true;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      if (!kIsWeb && Platform.isIOS) {
        // Keep shared AVAudioSession active and in playAndRecord/voiceChat so
        // TTS announcements never deactivate WebRTC's mic/audio on iOS.
        await _tts.setSharedInstance(true);
        await _tts.autoStopSharedSession(false);
        await _tts.setIosAudioCategory(
          IosTextToSpeechAudioCategory.playAndRecord,
          [
            IosTextToSpeechAudioCategoryOptions.allowBluetooth,
            IosTextToSpeechAudioCategoryOptions.allowBluetoothA2DP,
            IosTextToSpeechAudioCategoryOptions.mixWithOthers,
          ],
          IosTextToSpeechAudioMode.voiceChat,
        );
      }
      await _tts.setLanguage('ja-JP');
      await _tts.setSpeechRate(0.52);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      await _tts.awaitSpeakCompletion(false);
    } catch (_) {
      // Ignore TTS init failures on headless/test devices
    }
  }

  /// Speaks [message] in Japanese to the rider's intercom, suppressing repeats
  /// for the same [categoryKey] within [cooldown].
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

    try {
      await init();
      await _tts.stop();
      await _tts.speak(message);
    } catch (_) {
      // Ignore TTS runtime errors
    }
  }

  Future<void> dispose() async {
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
