import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

class IntercomAudioService {
  static const _channel = MethodChannel('jp.motolink.motolink_talk/audio_service');
  bool _handlerRegistered = false;
  VoidCallback? onRemoteMuteToggle;

  void _ensureMethodHandler() {
    if (_handlerRegistered) return;
    _handlerRegistered = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onRemoteMuteToggle') {
        onRemoteMuteToggle?.call();
      }
    });
  }

  Future<bool> ensurePermissions() async {
    if (kIsWeb) return true;

    final micStatus = await Permission.microphone.request();
    if (!micStatus.isGranted) {
      return false;
    }

    if (Platform.isAndroid) {
      // Android 12+ Bluetooth intercom routing permission (best-effort)
      await Permission.bluetoothConnect.request();
      // Android 13+ foreground service notification permission (best-effort)
      await Permission.notification.request();
    }
    return true;
  }

  Future<void> startCallService({
    required String roomCode,
    required String statusText,
    required bool useSpeaker,
  }) async {
    if (kIsWeb) return;
    try {
      _ensureMethodHandler();
      if (Platform.isIOS) {
        await Helper.setAppleAudioConfiguration(
          AppleAudioConfiguration(
            appleAudioCategory: AppleAudioCategory.playAndRecord,
            appleAudioCategoryOptions: {
              AppleAudioCategoryOption.allowBluetooth,
              AppleAudioCategoryOption.allowBluetoothA2DP,
            },
            appleAudioMode: AppleAudioMode.voiceChat,
          ),
        );
      }

      await _channel.invokeMethod('startCallService', {
        'roomCode': roomCode,
        'statusText': statusText,
        'useSpeaker': useSpeaker,
      });
      await Helper.setSpeakerphoneOn(useSpeaker);
    } catch (_) {
      // Ignore on unsupported test/desktop targets
    }
  }

  Future<void> updateCallStatus(String statusText, {String? roomCode}) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('updateCallStatus', {
        'statusText': statusText,
        'roomCode': ?roomCode,
      });
    } catch (_) {}
  }

  Future<void> setAudioRoute({required bool useSpeaker}) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('setAudioRoute', {
        'useSpeaker': useSpeaker,
      });
      await Helper.setSpeakerphoneOn(useSpeaker);
    } catch (_) {}
  }

  Future<bool> isBluetoothIntercomConnected() async {
    if (kIsWeb) return false;
    try {
      final result = await _channel.invokeMethod<bool>('isBluetoothIntercomConnected');
      return result ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopCallService() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod('stopCallService');
    } catch (_) {}
  }
}
