import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/call_models.dart';

class SettingsStorage {
  static const _keyPeerId = 'motolink_peer_id';
  static const _keyDisplayName = 'motolink_display_name';
  static const _keyRoomCode = 'motolink_room_code';
  static const _keyServerUrl = 'motolink_server_url';
  static const _keyTtsEnabled = 'motolink_tts_enabled';
  static const _keyAutoRejoin = 'motolink_auto_rejoin';
  static const _keyTalkMode = 'motolink_talk_mode';
  static const _keyUseSpeaker = 'motolink_use_speaker';
  static const _keyActiveSession = 'motolink_active_session';
  static const _keyPeerVolumes = 'motolink_peer_volumes';
  static const _keyVoiceGuideFilters = 'motolink_voice_guide_filters';

  Future<String> getOrCreatePeerId() async {
    final prefs = await SharedPreferences.getInstance();
    var id = prefs.getString(_keyPeerId);
    if (id == null || id.isEmpty) {
      id = const Uuid().v4();
      await prefs.setString(_keyPeerId, id);
    }
    return id;
  }

  Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final talkModeRaw = prefs.getString(_keyTalkMode);
    final talkMode = talkModeRaw == TalkMode.pushToTalk.name
        ? TalkMode.pushToTalk
        : TalkMode.alwaysOn;

    return AppSettings(
      displayName: prefs.getString(_keyDisplayName) ?? '',
      roomCode: prefs.getString(_keyRoomCode) ?? '',
      serverUrl: prefs.getString(_keyServerUrl) ?? 'ws://10.0.2.2:8080',
      ttsEnabled: prefs.getBool(_keyTtsEnabled) ?? true,
      autoRejoinOnLaunch: prefs.getBool(_keyAutoRejoin) ?? true,
      talkMode: talkMode,
      useSpeaker: prefs.getBool(_keyUseSpeaker) ?? false,
      voiceGuideFilters: _decodeVoiceGuideFilters(
        prefs.getString(_keyVoiceGuideFilters),
      ),
    );
  }

  Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyDisplayName, settings.displayName);
    await prefs.setString(_keyRoomCode, settings.roomCode);
    await prefs.setString(_keyServerUrl, settings.serverUrl);
    await prefs.setBool(_keyTtsEnabled, settings.ttsEnabled);
    await prefs.setBool(_keyAutoRejoin, settings.autoRejoinOnLaunch);
    await prefs.setString(_keyTalkMode, settings.talkMode.name);
    await prefs.setBool(_keyUseSpeaker, settings.useSpeaker);
    await prefs.setString(
      _keyVoiceGuideFilters,
      _encodeVoiceGuideFilters(settings.resolvedVoiceGuideFilters()),
    );
  }

  Map<VoiceAnnouncementCategory, bool> _decodeVoiceGuideFilters(String? raw) {
    final defaults = defaultVoiceGuideFilters();
    if (raw == null || raw.isEmpty) return defaults;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        for (final category in VoiceAnnouncementCategory.values) {
          final val = decoded[category.name];
          if (val is bool) {
            defaults[category] = val;
          }
        }
      }
    } catch (_) {}
    return defaults;
  }

  String _encodeVoiceGuideFilters(Map<VoiceAnnouncementCategory, bool> filters) {
    final encoded = <String, bool>{
      for (final category in VoiceAnnouncementCategory.values)
        category.name: filters[category] ?? true,
    };
    return jsonEncode(encoded);
  }

  Future<void> setActiveCallSession(bool active) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyActiveSession, active);
  }

  Future<bool> hasActiveCallSession() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyActiveSession) ?? false;
  }

  Future<Map<String, double>> loadPeerVolumes() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_keyPeerVolumes);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final out = <String, double>{};
        for (final entry in decoded.entries) {
          final val = entry.value;
          if (val is num) {
            out[entry.key] = val.toDouble().clamp(0.0, 2.0);
          }
        }
        return out;
      }
    } catch (_) {}
    return {};
  }

  Future<void> savePeerVolumes(Map<String, double> volumes) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyPeerVolumes, jsonEncode(volumes));
  }
}
