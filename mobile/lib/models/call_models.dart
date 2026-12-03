enum ConnectionPhase {
  idle,
  connecting,
  connected,
  reconnecting,
  offlineWaiting,
}

enum TalkMode {
  alwaysOn,
  pushToTalk,
}

class RiderPeer {
  final String peerId;
  final String displayName;
  final bool isMuted;
  final String connectionLabel;
  final bool isConnected;
  final bool isSpeaking;
  final int joinedAt;
  final double volume;

  const RiderPeer({
    required this.peerId,
    required this.displayName,
    this.isMuted = false,
    this.connectionLabel = '接続準備中',
    this.isConnected = false,
    this.isSpeaking = false,
    this.joinedAt = 0,
    this.volume = 1.0,
  });

  RiderPeer copyWith({
    String? displayName,
    bool? isMuted,
    String? connectionLabel,
    bool? isConnected,
    bool? isSpeaking,
    int? joinedAt,
    double? volume,
  }) {
    return RiderPeer(
      peerId: peerId,
      displayName: displayName ?? this.displayName,
      isMuted: isMuted ?? this.isMuted,
      connectionLabel: connectionLabel ?? this.connectionLabel,
      isConnected: isConnected ?? this.isConnected,
      isSpeaking: isSpeaking ?? this.isSpeaking,
      joinedAt: joinedAt ?? this.joinedAt,
      volume: volume ?? this.volume,
    );
  }
}

enum VoiceAnnouncementCategory {
  roomSelfJoin,
  selfConnectionLost,
  selfReconnected,
  peerJoin,
  peerRejoin,
  peerLeave,
  controlsFeedback,
}

extension VoiceAnnouncementCategoryInfo on VoiceAnnouncementCategory {
  String get label {
    switch (this) {
      case VoiceAnnouncementCategory.roomSelfJoin:
        return '自分の入室';
      case VoiceAnnouncementCategory.selfConnectionLost:
        return '自分の切断・圏外';
      case VoiceAnnouncementCategory.selfReconnected:
        return '自分の再接続';
      case VoiceAnnouncementCategory.peerJoin:
        return '他メンバーの入室';
      case VoiceAnnouncementCategory.peerRejoin:
        return '他メンバーの再接続';
      case VoiceAnnouncementCategory.peerLeave:
        return '他メンバーの退出・切断';
      case VoiceAnnouncementCategory.controlsFeedback:
        return '自分の操作ガイド（ミュート等）';
    }
  }

  String get example {
    switch (this) {
      case VoiceAnnouncementCategory.roomSelfJoin:
        return '例：「ルーム〇〇に参加しました」';
      case VoiceAnnouncementCategory.selfConnectionLost:
        return '例：「圏外になりました」「通信が切れました」';
      case VoiceAnnouncementCategory.selfReconnected:
        return '例：「回線が復帰し、通話に再接続しました」';
      case VoiceAnnouncementCategory.peerJoin:
        return '例：「〇〇さんが参加しました」';
      case VoiceAnnouncementCategory.peerRejoin:
        return '例：「〇〇さんが再接続しました」';
      case VoiceAnnouncementCategory.peerLeave:
        return '例：「〇〇さんが通話を終了しました／接続が切れました」';
      case VoiceAnnouncementCategory.controlsFeedback:
        return '例：「マイクをミュートしました」「PTT切替」';
    }
  }

  bool get isEssentialPreset =>
      this == VoiceAnnouncementCategory.selfConnectionLost ||
      this == VoiceAnnouncementCategory.peerLeave;
}

Map<VoiceAnnouncementCategory, bool> defaultVoiceGuideFilters() => {
      for (final category in VoiceAnnouncementCategory.values) category: true,
    };

class AppSettings {
  final String displayName;
  final String roomCode;
  final String serverUrl;
  final bool ttsEnabled;
  final bool autoRejoinOnLaunch;
  final TalkMode talkMode;
  final bool useSpeaker;
  final Map<VoiceAnnouncementCategory, bool> voiceGuideFilters;

  const AppSettings({
    this.displayName = '',
    this.roomCode = '',
    this.serverUrl = 'ws://10.0.2.2:8080',
    this.ttsEnabled = true,
    this.autoRejoinOnLaunch = true,
    this.talkMode = TalkMode.alwaysOn,
    this.useSpeaker = false,
    this.voiceGuideFilters = const {},
  });

  bool isVoiceCategoryEnabled(VoiceAnnouncementCategory category) =>
      voiceGuideFilters[category] ?? true;

  Map<VoiceAnnouncementCategory, bool> resolvedVoiceGuideFilters() => {
        for (final category in VoiceAnnouncementCategory.values)
          category: voiceGuideFilters[category] ?? true,
      };

  AppSettings copyWith({
    String? displayName,
    String? roomCode,
    String? serverUrl,
    bool? ttsEnabled,
    bool? autoRejoinOnLaunch,
    TalkMode? talkMode,
    bool? useSpeaker,
    Map<VoiceAnnouncementCategory, bool>? voiceGuideFilters,
  }) {
    return AppSettings(
      displayName: displayName ?? this.displayName,
      roomCode: roomCode ?? this.roomCode,
      serverUrl: serverUrl ?? this.serverUrl,
      ttsEnabled: ttsEnabled ?? this.ttsEnabled,
      autoRejoinOnLaunch: autoRejoinOnLaunch ?? this.autoRejoinOnLaunch,
      talkMode: talkMode ?? this.talkMode,
      useSpeaker: useSpeaker ?? this.useSpeaker,
      voiceGuideFilters: voiceGuideFilters ?? this.voiceGuideFilters,
    );
  }
}
