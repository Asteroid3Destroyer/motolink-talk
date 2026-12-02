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

class AppSettings {
  final String displayName;
  final String roomCode;
  final String serverUrl;
  final bool ttsEnabled;
  final bool autoRejoinOnLaunch;
  final TalkMode talkMode;
  final bool useSpeaker;

  const AppSettings({
    this.displayName = '',
    this.roomCode = '',
    this.serverUrl = 'ws://10.0.2.2:8080',
    this.ttsEnabled = true,
    this.autoRejoinOnLaunch = true,
    this.talkMode = TalkMode.alwaysOn,
    this.useSpeaker = false,
  });

  AppSettings copyWith({
    String? displayName,
    String? roomCode,
    String? serverUrl,
    bool? ttsEnabled,
    bool? autoRejoinOnLaunch,
    TalkMode? talkMode,
    bool? useSpeaker,
  }) {
    return AppSettings(
      displayName: displayName ?? this.displayName,
      roomCode: roomCode ?? this.roomCode,
      serverUrl: serverUrl ?? this.serverUrl,
      ttsEnabled: ttsEnabled ?? this.ttsEnabled,
      autoRejoinOnLaunch: autoRejoinOnLaunch ?? this.autoRejoinOnLaunch,
      talkMode: talkMode ?? this.talkMode,
      useSpeaker: useSpeaker ?? this.useSpeaker,
    );
  }
}
