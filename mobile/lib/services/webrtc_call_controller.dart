import 'dart:async';
import 'dart:convert';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:http/http.dart' as http;
import '../models/call_models.dart';
import 'intercom_audio_service.dart';
import 'reconnection_policy.dart';
import 'settings_storage.dart';
import 'signaling_client.dart';
import 'voice_announcer.dart';

class _PeerSession {
  final String peerId;
  RiderPeer info;
  RTCPeerConnection? pc;
  MediaStream? remoteStream;
  bool polite;
  bool makingOffer = false;
  bool ignoreOffer = false;
  bool isSettingRemoteAnswerPending = false;
  bool remoteDescriptionSet = false;
  final List<RTCIceCandidate> pendingCandidates = [];
  Timer? iceRecoveryTimer;

  _PeerSession({
    required this.peerId,
    required this.info,
    required this.polite,
  });
}

class WebRtcCallController extends ChangeNotifier with WidgetsBindingObserver {
  final SettingsStorage _storage;
  final IntercomAudioService _audioService;
  final VoiceAnnouncer _announcer;
  final SignalingClient _signaling = SignalingClient();
  final ReconnectionPolicy _reconnectionPolicy = const ReconnectionPolicy();

  final Map<String, _PeerSession> _peers = {};
  final Map<String, double> _peerVolumes = {};
  MediaStream? _localStream;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  Timer? _reconnectTimer;
  Timer? _joinAckTimer;
  Timer? _recoveryWatchdogTimer;
  Timer? _statsTimer;
  Timer? _btPollTimer;

  ConnectionPhase _phase = ConnectionPhase.idle;
  TalkMode _talkMode = TalkMode.alwaysOn;
  bool _isMuted = false;
  bool _isPttPressed = false;
  bool _useSpeaker = false;
  bool _ttsEnabled = true;
  Map<VoiceAnnouncementCategory, bool> _voiceGuideFilters =
      defaultVoiceGuideFilters();
  bool _bluetoothConnected = false;
  bool _isSelfSpeaking = false;
  bool _isCallActive = false;
  bool _isConnectingAttempt = false;
  bool _pendingImmediateReconnect = false;
  bool _hasCompletedInitialJoin = false;
  int _connectEpoch = 0;
  int _reconnectAttempt = 0;
  int _reconnectCount = 0;
  String? _lastError;

  String _peerId = '';
  String _displayName = '';
  String _roomCode = '';
  String _serverUrl = '';
  Future<void> _signalingQueue = Future.value();

  List<Map<String, dynamic>> _iceServers = const [
    {
      'urls': [
        'stun:stun.l.google.com:19302',
        'stun:stun1.l.google.com:19302',
        'stun:stun.cloudflare.com:3478',
      ],
    },
  ];

  WebRtcCallController({
    required this._storage,
    required this._audioService,
    required this._announcer,
  }) {
    _signaling.onMessage = _handleSignalingMessage;
    _signaling.onDisconnected = _handleSignalingDisconnected;
    _audioService.onRemoteMuteToggle = () {
      if (_isCallActive) {
        unawaited(toggleMute());
      }
    };
  }

  Future<void> _syncCallStatusNotification() async {
    if (!_isCallActive) return;
    final micLabel = isTransmitting ? 'マイクON' : 'ミュート中';
    final count = _peers.length + 1;
    final String text;
    switch (_phase) {
      case ConnectionPhase.connected:
        text = '通話中（$count人）・$micLabel';
        break;
      case ConnectionPhase.reconnecting:
        text = '自動再接続中...';
        break;
      case ConnectionPhase.offlineWaiting:
        text = '圏外待機中（自動復帰ON）';
        break;
      case ConnectionPhase.connecting:
        text = '接続準備中...';
        break;
      case ConnectionPhase.idle:
        text = '待機中';
        break;
    }
    await _audioService.updateCallStatus(text, roomCode: _roomCode);
  }

  ConnectionPhase get phase => _phase;
  TalkMode get talkMode => _talkMode;
  bool get isMuted => _isMuted;
  bool get isPttPressed => _isPttPressed;
  bool get isTransmitting =>
      _talkMode == TalkMode.alwaysOn ? !_isMuted : _isPttPressed;
  bool get isSelfSpeaking => isTransmitting && _isSelfSpeaking;
  bool get useSpeaker => _useSpeaker;
  bool get ttsEnabled => _ttsEnabled;
  Map<VoiceAnnouncementCategory, bool> get voiceGuideFilters =>
      Map<VoiceAnnouncementCategory, bool>.unmodifiable(_voiceGuideFilters);
  bool isVoiceCategoryEnabled(VoiceAnnouncementCategory category) =>
      _voiceGuideFilters[category] ?? true;
  int get enabledVoiceFilterCount =>
      VoiceAnnouncementCategory.values.where(isVoiceCategoryEnabled).length;
  bool get bluetoothConnected => _bluetoothConnected;
  bool get isCallActive => _isCallActive;
  bool get hasTurnServer {
    for (final server in _iceServers) {
      final urls = server['urls'];
      if (urls is String && (urls.startsWith('turn:') || urls.startsWith('turns:'))) {
        return true;
      }
      if (urls is List) {
        for (final u in urls) {
          if (u is String && (u.startsWith('turn:') || u.startsWith('turns:'))) {
            return true;
          }
        }
      }
    }
    return false;
  }

  int get reconnectAttempt => _reconnectAttempt;
  int get reconnectCount => _reconnectCount;
  int? get latencyMs => _signaling.lastLatencyMs;
  String? get lastError => _lastError;
  String get peerId => _peerId;
  String get displayName => _displayName;
  String get roomCode => _roomCode;
  String get serverUrl => _serverUrl;

  List<RiderPeer> get peers {
    final list = _peers.values.map((s) => s.info).toList();
    list.sort((a, b) => a.joinedAt.compareTo(b.joinedAt));
    return list;
  }

  @visibleForTesting
  void upsertPeerForTest(RiderPeer info) {
    final vol = _peerVolumes[info.peerId] ?? info.volume;
    _peers[info.peerId] = _PeerSession(
      peerId: info.peerId,
      info: info.copyWith(volume: vol),
      polite: false,
    );
    notifyListeners();
  }

  @visibleForTesting
  void setCallStateForTest({
    required bool isCallActive,
    String? roomCode,
    ConnectionPhase? phase,
  }) {
    _isCallActive = isCallActive;
    if (roomCode != null) _roomCode = roomCode;
    if (phase != null) _phase = phase;
    notifyListeners();
  }

  double getPeerVolume(String remotePeerId) => _peerVolumes[remotePeerId] ?? 1.0;

  Future<void> setPeerVolume(String remotePeerId, double volume) async {
    final clamped = volume.clamp(0.0, 2.0);
    _peerVolumes[remotePeerId] = clamped;
    final session = _peers[remotePeerId];
    if (session != null) {
      session.info = session.info.copyWith(volume: clamped);
      notifyListeners();
      await _applyPeerVolume(session);
    } else {
      notifyListeners();
    }
    try {
      await _storage.savePeerVolumes(_peerVolumes);
    } catch (_) {}
  }

  Future<void> _applyPeerVolume(_PeerSession session) async {
    final active = session.info.isConnected && _phase != ConnectionPhase.offlineWaiting;
    final vol = active ? session.info.volume.clamp(0.0, 2.0) : 0.0;
    final tracks = <MediaStreamTrack>{};
    if (session.remoteStream != null) {
      tracks.addAll(session.remoteStream!.getAudioTracks());
    }
    final pc = session.pc;
    if (pc != null) {
      try {
        final receivers = await pc.getReceivers();
        for (final r in receivers) {
          final t = r.track;
          if (t != null && t.kind == 'audio') {
            tracks.add(t);
          }
        }
      } catch (_) {}
    }
    for (final track in tracks) {
      try {
        track.enabled = active;
      } catch (_) {}
      try {
        await Helper.setVolume(vol, track);
      } catch (_) {}
    }
  }

  Future<bool> startCall({
    required String displayName,
    required String roomCode,
    required String serverUrl,
    required TalkMode talkMode,
    required bool useSpeaker,
    required bool ttsEnabled,
    Map<VoiceAnnouncementCategory, bool>? voiceGuideFilters,
    bool isAutoResumeOnLaunch = false,
  }) async {
    final hasPermissions = await _audioService.ensurePermissions();
    if (!hasPermissions) {
      _lastError = 'マイクの権限が許可されていません。設定からマイクを許可してください。';
      notifyListeners();
      return false;
    }

    _peerId = await _storage.getOrCreatePeerId();
    _peerVolumes
      ..clear()
      ..addAll(await _storage.loadPeerVolumes());
    final resolvedFilters = voiceGuideFilters != null
        ? {
            for (final c in VoiceAnnouncementCategory.values)
              c: voiceGuideFilters[c] ?? true,
          }
        : (await _storage.loadSettings()).resolvedVoiceGuideFilters();
    _voiceGuideFilters = resolvedFilters;
    _displayName = displayName.trim().isEmpty ? 'Rider' : displayName.trim();
    _roomCode = RoomCodeUtils.normalize(roomCode);
    _serverUrl = serverUrl.trim();
    _talkMode = talkMode;
    _useSpeaker = useSpeaker;
    _ttsEnabled = ttsEnabled;
    _announcer.enabled = ttsEnabled;
    _announcer.applyFilters(_voiceGuideFilters);

    _isMuted = false;
    _isPttPressed = false;
    _isSelfSpeaking = false;
    _isCallActive = true;
    _pendingImmediateReconnect = false;
    _hasCompletedInitialJoin = false;
    _reconnectAttempt = 0;
    _reconnectCount = 0;
    _lastError = null;
    _phase = ConnectionPhase.connecting;
    notifyListeners();

    await _storage.setActiveCallSession(true);
    WidgetsBinding.instance.addObserver(this);

    await _announcer.init();
    await _audioService.startCallService(
      roomCode: _roomCode,
      statusText: 'ルーム $_roomCode に接続中...',
      useSpeaker: _useSpeaker,
    );
    _bluetoothConnected = await _audioService.isBluetoothIntercomConnected();

    await _ensureLocalAudioStream();
    _applyMicTrackState();
    await _audioService.setAudioRoute(useSpeaker: _useSpeaker);

    _startConnectivityWatcher();
    _startRecoveryWatchdog();
    _startStatsAndBluetoothPolling();

    await _connectAndJoin(isReconnect: isAutoResumeOnLaunch);
    return true;
  }

  Future<void> leaveCall() async {
    _isCallActive = false;
    _connectEpoch++;
    _pendingImmediateReconnect = false;
    _isSelfSpeaking = false;
    WidgetsBinding.instance.removeObserver(this);
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _joinAckTimer?.cancel();
    _joinAckTimer = null;
    _recoveryWatchdogTimer?.cancel();
    _recoveryWatchdogTimer = null;
    _connectivitySub?.cancel();
    _connectivitySub = null;
    _statsTimer?.cancel();
    _statsTimer = null;
    _btPollTimer?.cancel();
    _btPollTimer = null;

    await _storage.setActiveCallSession(false);

    if (_signaling.isConnected) {
      _signaling.send({'type': 'leave'});
    }
    await _signaling.disconnect(notify: false);

    await _disposeAllPeers();
    await _disposeLocalStream();
    await _audioService.stopCallService();

    _phase = ConnectionPhase.idle;
    _lastError = null;
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_isCallActive) return;
    if (state == AppLifecycleState.resumed) {
      unawaited(_probeAndRecoverIfNeeded());
    }
  }

  Future<void> setTalkMode(TalkMode mode) async {
    if (_talkMode == mode) return;
    _talkMode = mode;
    _isPttPressed = false;
    _applyMicTrackState();
    _sendPeerState();
    notifyListeners();
    unawaited(_syncCallStatusNotification());

    final current = await _storage.loadSettings();
    await _storage.saveSettings(current.copyWith(talkMode: mode));

    unawaited(
      _announcer.announce(
        mode == TalkMode.pushToTalk
            ? 'トランシーバーモードに切り替えました'
            : '常時通話モードに切り替えました',
        category: VoiceAnnouncementCategory.controlsFeedback,
        categoryKey: 'talk_mode',
        cooldown: const Duration(seconds: 2),
      ),
    );
  }

  void setPttPressed(bool pressed) {
    if (_talkMode != TalkMode.pushToTalk || _isPttPressed == pressed) return;
    _isPttPressed = pressed;
    _applyMicTrackState();
    _sendPeerState();
    notifyListeners();
    unawaited(_syncCallStatusNotification());
  }

  Future<void> toggleMute() async {
    if (_talkMode == TalkMode.pushToTalk) {
      await setTalkMode(TalkMode.alwaysOn);
      return;
    }
    _isMuted = !_isMuted;
    _applyMicTrackState();
    _sendPeerState();
    notifyListeners();
    unawaited(_syncCallStatusNotification());

    unawaited(
      _announcer.announce(
        _isMuted ? 'マイクをミュートしました' : 'マイクをオンにしました',
        category: VoiceAnnouncementCategory.controlsFeedback,
        categoryKey: 'mute_toggle',
        cooldown: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> toggleAudioRoute() async {
    _useSpeaker = !_useSpeaker;
    await _audioService.setAudioRoute(useSpeaker: _useSpeaker);
    _bluetoothConnected = await _audioService.isBluetoothIntercomConnected();
    notifyListeners();

    final current = await _storage.loadSettings();
    await _storage.saveSettings(current.copyWith(useSpeaker: _useSpeaker));
  }

  Future<void> toggleTts() async {
    _ttsEnabled = !_ttsEnabled;
    _announcer.enabled = _ttsEnabled;
    notifyListeners();

    final current = await _storage.loadSettings();
    await _storage.saveSettings(current.copyWith(ttsEnabled: _ttsEnabled));

    if (_ttsEnabled) {
      await _announcer.announce(
        '音声通知をオンにしました',
        categoryKey: 'tts_toggle',
        cooldown: const Duration(seconds: 1),
      );
    }
  }

  Future<void> setVoiceGuideCategory(
    VoiceAnnouncementCategory category,
    bool enabled,
  ) async {
    final next = Map<VoiceAnnouncementCategory, bool>.from(_voiceGuideFilters)
      ..[category] = enabled;
    await setAllVoiceGuideCategories(next);
  }

  Future<void> setAllVoiceGuideCategories(
    Map<VoiceAnnouncementCategory, bool> filters,
  ) async {
    _voiceGuideFilters = {
      for (final category in VoiceAnnouncementCategory.values)
        category: filters[category] ?? true,
    };
    _announcer.applyFilters(_voiceGuideFilters);
    notifyListeners();

    try {
      final current = await _storage.loadSettings();
      await _storage.saveSettings(
        current.copyWith(voiceGuideFilters: _voiceGuideFilters),
      );
    } catch (_) {}
  }

  Future<void> forceReconnectNow() async {
    if (!_isCallActive) return;
    _connectEpoch++;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _joinAckTimer?.cancel();
    _joinAckTimer = null;
    _reconnectAttempt = 0;
    await _signaling.disconnect(notify: false);
    if (_isConnectingAttempt) {
      _pendingImmediateReconnect = true;
      return;
    }
    _phase = ConnectionPhase.reconnecting;
    notifyListeners();
    await _connectAndJoin(isReconnect: true);
  }

  Future<void> _ensureLocalAudioStream() async {
    if (_localStream != null) return;
    final constraints = <String, dynamic>{
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
        'googEchoCancellation': true,
        'googNoiseSuppression': true,
        'googAutoGainControl': true,
        'googHighpassFilter': true,
      },
      'video': false,
    };
    _localStream = await navigator.mediaDevices.getUserMedia(constraints);
  }

  void _applyMicTrackState() {
    final active = isTransmitting;
    final tracks = _localStream?.getAudioTracks() ?? const [];
    for (final track in tracks) {
      track.enabled = active;
    }
    if (!active && _isSelfSpeaking) {
      _isSelfSpeaking = false;
    }
  }

  void _sendPeerState() {
    if (_signaling.isConnected) {
      _signaling.send({
        'type': 'peer-state',
        'isMuted': !isTransmitting,
      });
    }
  }

  Future<void> _fetchIceConfig() async {
    try {
      final httpUri = ServerUrlUtils.toHttpBaseUri(_serverUrl).replace(path: '/ice-config');
      final res = await http.get(httpUri).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is Map<String, dynamic> && decoded['iceServers'] is List) {
          final parsed = (decoded['iceServers'] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
          if (parsed.isNotEmpty) {
            _iceServers = parsed;
          }
        }
      }
    } catch (_) {
      // Keep cached or default STUN servers
    }
  }

  Future<void> _connectAndJoin({required bool isReconnect}) async {
    if (!_isCallActive) return;
    if (_isConnectingAttempt) {
      _pendingImmediateReconnect = true;
      return;
    }
    _isConnectingAttempt = true;
    final epoch = ++_connectEpoch;

    try {
      final connectivity = await Connectivity().checkConnectivity();
      if (!_isCallActive || epoch != _connectEpoch) return;
      final isOffline = connectivity.every((r) => r == ConnectivityResult.none);
      if (isOffline) {
        await _signaling.disconnect(notify: false);
        _phase = ConnectionPhase.offlineWaiting;
        _lastError = '圏外です。電波復帰を待機しています。';
        await _audioService.updateCallStatus('圏外待機中（自動再接続します）');
        notifyListeners();
        return;
      }

      _phase = _hasCompletedInitialJoin || isReconnect
          ? ConnectionPhase.reconnecting
          : ConnectionPhase.connecting;
      notifyListeners();

      await _fetchIceConfig();
      if (!_isCallActive || epoch != _connectEpoch) return;

      final wsUri = ServerUrlUtils.toWebSocketUri(_serverUrl);
      await _signaling.connect(wsUri);
      if (!_isCallActive || epoch != _connectEpoch) {
        await _signaling.disconnect(notify: false);
        return;
      }

      _startJoinAckTimer();
      _signaling.send({
        'type': 'join',
        'roomCode': _roomCode,
        'peerId': _peerId,
        'displayName': _displayName,
        'isMuted': !isTransmitting,
        'reconnect': _hasCompletedInitialJoin || isReconnect,
      });
    } catch (e) {
      _joinAckTimer?.cancel();
      _joinAckTimer = null;
      _lastError = 'サーバー接続待機中...';
      if (_isCallActive && epoch == _connectEpoch) {
        _scheduleReconnect();
      }
    } finally {
      _isConnectingAttempt = false;
      if (_pendingImmediateReconnect && _isCallActive) {
        _pendingImmediateReconnect = false;
        if (!_signaling.isConnected || _phase != ConnectionPhase.connected) {
          unawaited(_connectAndJoin(isReconnect: true));
        }
      }
    }
  }

  void _startJoinAckTimer() {
    _joinAckTimer?.cancel();
    _joinAckTimer = Timer(const Duration(seconds: 5), () {
      _joinAckTimer = null;
      if (_isCallActive && _phase != ConnectionPhase.connected) {
        unawaited(forceReconnectNow());
      }
    });
  }

  void _handleSignalingDisconnected(String reason) {
    if (!_isCallActive) return;
    _joinAckTimer?.cancel();
    _joinAckTimer = null;
    _phase = ConnectionPhase.reconnecting;
    _lastError = '通信が不安定です。自動再接続しています...';
    notifyListeners();
    unawaited(_syncCallStatusNotification());

    if (_hasCompletedInitialJoin) {
      unawaited(
        _announcer.announce(
          '通信が切れました。自動で再接続を待機します。',
          category: VoiceAnnouncementCategory.selfConnectionLost,
          categoryKey: 'signal_lost',
          cooldown: const Duration(seconds: 15),
        ),
      );
    }

    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (!_isCallActive) return;
    _reconnectTimer?.cancel();
    final delay = _reconnectionPolicy.delayForAttempt(_reconnectAttempt);
    _reconnectAttempt++;

    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      if (_isCallActive &&
          (!_signaling.isConnected || _phase != ConnectionPhase.connected)) {
        unawaited(_connectAndJoin(isReconnect: true));
      }
    });
  }

  void _startConnectivityWatcher() {
    _connectivitySub?.cancel();
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      if (!_isCallActive) return;
      final isOffline = results.every((r) => r == ConnectivityResult.none);
      if (isOffline) {
        _connectEpoch++;
        _pendingImmediateReconnect = false;
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
        _joinAckTimer?.cancel();
        _joinAckTimer = null;
        unawaited(_signaling.disconnect(notify: false));
        _phase = ConnectionPhase.offlineWaiting;
        for (final session in _peers.values) {
          session.info = session.info.copyWith(
            isConnected: false,
            connectionLabel: '再接続中',
          );
          unawaited(_applyPeerVolume(session));
        }
        _lastError = '圏外です。電波が戻り次第、自動で再接続します。';
        notifyListeners();
        unawaited(_syncCallStatusNotification());
        unawaited(
          _announcer.announce(
            '圏外になりました。電波が戻り次第、自動で再接続します。',
            category: VoiceAnnouncementCategory.selfConnectionLost,
            categoryKey: 'offline_waiting',
            cooldown: const Duration(seconds: 20),
          ),
        );
      } else {
        // Network returned or switched interface (e.g. Wi-Fi <-> 4G/5G).
        unawaited(_onNetworkOnlineDetected());
      }
    });
  }

  Future<void> _onNetworkOnlineDetected() async {
    if (!_isCallActive) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempt = 0;

    if (_isConnectingAttempt) {
      _pendingImmediateReconnect = true;
      return;
    }

    if (!_signaling.isConnected || _phase != ConnectionPhase.connected) {
      await _connectAndJoin(isReconnect: true);
      return;
    }

    // Even if _signaling.isConnected is true, verify the old TCP socket isn't
    // a zombie bound to a previous network interface after Airplane Mode toggle.
    final alive = await _signaling.verifyAlive();
    if (!alive && _isCallActive) {
      await forceReconnectNow();
    }
  }

  Future<void> _probeAndRecoverIfNeeded() async {
    if (!_isCallActive) return;
    final connectivity = await Connectivity().checkConnectivity();
    final isOffline = connectivity.every((r) => r == ConnectivityResult.none);
    if (isOffline) {
      if (_phase != ConnectionPhase.offlineWaiting) {
        await _signaling.disconnect(notify: false);
        _phase = ConnectionPhase.offlineWaiting;
        notifyListeners();
      }
      return;
    }

    if (!_signaling.isConnected || _phase != ConnectionPhase.connected) {
      if (!_isConnectingAttempt) {
        _reconnectTimer?.cancel();
        _reconnectTimer = null;
        await _connectAndJoin(isReconnect: true);
      }
      return;
    }

    final alive = await _signaling.verifyAlive();
    if (!alive && _isCallActive) {
      await forceReconnectNow();
    }
  }

  void _startRecoveryWatchdog() {
    _recoveryWatchdogTimer?.cancel();
    // Safety net: ensures recovery never stalls even if OS drops a connectivity event.
    _recoveryWatchdogTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (!_isCallActive || _isConnectingAttempt) return;
      if (_phase == ConnectionPhase.connected && _signaling.isConnected) {
        return;
      }

      final connectivity = await Connectivity().checkConnectivity();
      final isOffline = connectivity.every((r) => r == ConnectivityResult.none);
      if (isOffline) {
        if (_phase != ConnectionPhase.offlineWaiting) {
          await _signaling.disconnect(notify: false);
          _phase = ConnectionPhase.offlineWaiting;
          notifyListeners();
        }
        return;
      }

      // Online, not connected, and no pending timer -> trigger immediate recovery!
      if (_reconnectTimer == null && _joinAckTimer == null) {
        _reconnectAttempt = 0;
        await _connectAndJoin(isReconnect: true);
      }
    });
  }

  void _handleSignalingMessage(Map<String, dynamic> msg) {
    _signalingQueue = _signalingQueue
        .then((_) => _processSignalingMessage(msg))
        .catchError((_) {});
  }

  Future<void> _processSignalingMessage(Map<String, dynamic> msg) async {
    final type = msg['type'] as String?;
    if (type == null) return;

    switch (type) {
      case 'joined':
        await _onJoined(msg);
        break;
      case 'peer-joined':
        await _onPeerJoined(msg);
        break;
      case 'peer-left':
        await _onPeerLeft(msg);
        break;
      case 'offer':
        await _onRemoteOffer(msg);
        break;
      case 'answer':
        await _onRemoteAnswer(msg);
        break;
      case 'ice-candidate':
        await _onRemoteIceCandidate(msg);
        break;
      case 'peer-state':
        _onRemotePeerState(msg);
        break;
      case 'error':
        _lastError = msg['message'] as String? ?? 'シグナリングエラー';
        notifyListeners();
        break;
    }
  }

  Future<void> _onJoined(Map<String, dynamic> msg) async {
    _joinAckTimer?.cancel();
    _joinAckTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final wasReconnect = _hasCompletedInitialJoin;
    _hasCompletedInitialJoin = true;
    _reconnectAttempt = 0;
    if (wasReconnect) {
      _reconnectCount++;
    }
    _phase = ConnectionPhase.connected;
    _lastError = null;

    final rawPeers = (msg['peers'] as List?) ?? const [];
    final activeRemoteIds = <String>{};

    for (final item in rawPeers) {
      if (item is! Map) continue;
      final map = Map<String, dynamic>.from(item);
      final remoteId = map['peerId'] as String?;
      if (remoteId == null || remoteId == _peerId) continue;
      activeRemoteIds.add(remoteId);

      final info = RiderPeer(
        peerId: remoteId,
        displayName: (map['displayName'] as String?) ?? 'Rider',
        isMuted: map['isMuted'] == true,
        joinedAt: (map['joinedAt'] as num?)?.toInt() ?? 0,
        connectionLabel: '接続準備中',
      );

      // Rebuild peer connection cleanly on join/reconnect to avoid stale ICE paths.
      await _disposePeer(remoteId);
      await _createPeerSession(info, shouldOfferIfImpolite: true);
    }

    // Remove peers who left while we were in a dead zone.
    final staleIds =
        _peers.keys.where((id) => !activeRemoteIds.contains(id)).toList();
    for (final staleId in staleIds) {
      await _disposePeer(staleId);
    }

    await _syncCallStatusNotification();
    notifyListeners();

    if (wasReconnect) {
      unawaited(
        _announcer.announce(
          '回線が復帰し、通話に再接続しました',
          category: VoiceAnnouncementCategory.selfReconnected,
          categoryKey: 'reconnected',
          cooldown: const Duration(seconds: 5),
        ),
      );
    } else {
      unawaited(
        _announcer.announce(
          'ルーム $_roomCode に参加しました',
          category: VoiceAnnouncementCategory.roomSelfJoin,
          categoryKey: 'joined_initial',
          cooldown: const Duration(seconds: 3),
        ),
      );
    }
  }

  Future<void> _onPeerJoined(Map<String, dynamic> msg) async {
    final peerMap = msg['peer'];
    if (peerMap is! Map) return;
    final map = Map<String, dynamic>.from(peerMap);
    final remoteId = map['peerId'] as String?;
    if (remoteId == null || remoteId == _peerId) return;

    final reconnected = msg['reconnected'] == true;
    final info = RiderPeer(
      peerId: remoteId,
      displayName: (map['displayName'] as String?) ?? 'Rider',
      isMuted: map['isMuted'] == true,
      joinedAt: (map['joinedAt'] as num?)?.toInt() ?? 0,
      connectionLabel: '接続準備中',
    );

    await _disposePeer(remoteId);
    await _createPeerSession(info, shouldOfferIfImpolite: true);

    await _syncCallStatusNotification();
    notifyListeners();

    if (reconnected) {
      unawaited(
        _announcer.announce(
          '${info.displayName}さんが再接続しました',
          category: VoiceAnnouncementCategory.peerRejoin,
          categoryKey: 'peer_rejoin_$remoteId',
          cooldown: const Duration(seconds: 8),
        ),
      );
    } else {
      unawaited(
        _announcer.announce(
          '${info.displayName}さんが参加しました',
          category: VoiceAnnouncementCategory.peerJoin,
          categoryKey: 'peer_join_$remoteId',
          cooldown: const Duration(seconds: 5),
        ),
      );
    }
  }

  Future<void> _onPeerLeft(Map<String, dynamic> msg) async {
    final remoteId = msg['peerId'] as String?;
    if (remoteId == null) return;
    final name = _peers[remoteId]?.info.displayName ??
        (msg['displayName'] as String? ?? 'メンバー');
    final reason = msg['reason'] as String? ?? 'disconnected';

    await _disposePeer(remoteId);
    await _syncCallStatusNotification();
    notifyListeners();

    final text = reason == 'left'
        ? '$nameさんが通話を終了しました'
        : '$nameさんの接続が切れました';
    unawaited(
      _announcer.announce(
        text,
        category: VoiceAnnouncementCategory.peerLeave,
        categoryKey: 'peer_left_$remoteId',
        cooldown: const Duration(seconds: 8),
      ),
    );
  }

  Future<_PeerSession> _createPeerSession(
    RiderPeer info, {
    required bool shouldOfferIfImpolite,
  }) async {
    final polite = _peerId.compareTo(info.peerId) < 0;
    final initialVol = _peerVolumes[info.peerId] ?? info.volume;
    final session = _PeerSession(
      peerId: info.peerId,
      info: info.copyWith(volume: initialVol),
      polite: polite,
    );
    _peers[info.peerId] = session;

    final config = <String, dynamic>{
      'iceServers': _iceServers,
      'sdpSemantics': 'unified-plan',
      'iceCandidatePoolSize': 2,
    };

    final pc = await createPeerConnection(config);
    session.pc = pc;

    final localTracks = _localStream?.getAudioTracks() ?? const [];
    for (final track in localTracks) {
      await pc.addTrack(track, _localStream!);
    }

    pc.onIceCandidate = (candidate) {
      if (candidate.candidate == null || candidate.candidate!.isEmpty) return;
      _signaling.send({
        'type': 'ice-candidate',
        'targetPeerId': info.peerId,
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
      });
    };

    pc.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        session.remoteStream = event.streams.first;
      }
      unawaited(_applyPeerVolume(session));
    };

    pc.onIceConnectionState = (state) {
      session.iceRecoveryTimer?.cancel();
      switch (state) {
        case RTCIceConnectionState.RTCIceConnectionStateConnected:
        case RTCIceConnectionState.RTCIceConnectionStateCompleted:
          session.info = session.info.copyWith(
            isConnected: true,
            connectionLabel: '通話中',
          );
          unawaited(_applyPeerVolume(session));
          break;
        case RTCIceConnectionState.RTCIceConnectionStateChecking:
        case RTCIceConnectionState.RTCIceConnectionStateNew:
          session.info = session.info.copyWith(
            isConnected: false,
            connectionLabel: '接続中...',
          );
          unawaited(_applyPeerVolume(session));
          break;
        case RTCIceConnectionState.RTCIceConnectionStateDisconnected:
        case RTCIceConnectionState.RTCIceConnectionStateFailed:
          session.info = session.info.copyWith(
            isConnected: false,
            connectionLabel: '再接続中',
          );
          unawaited(_applyPeerVolume(session));
          if (_isCallActive && _signaling.isConnected) {
            session.iceRecoveryTimer = Timer(const Duration(seconds: 2), () {
              _attemptIceRestart(session);
            });
          }
          break;
        case RTCIceConnectionState.RTCIceConnectionStateClosed:
        case RTCIceConnectionState.RTCIceConnectionStateCount:
          session.info = session.info.copyWith(
            isConnected: false,
            connectionLabel: '切断',
          );
          unawaited(_applyPeerVolume(session));
          break;
      }
      notifyListeners();
    };

    pc.onRenegotiationNeeded = () {
      // Initial offer is sent explicitly below after tracks are attached.
    };

    if (!polite && shouldOfferIfImpolite) {
      await _sendOffer(session);
    }

    return session;
  }

  Future<void> _attemptIceRestart(_PeerSession session) async {
    final pc = session.pc;
    if (pc == null || !_isCallActive || !_signaling.isConnected) return;
    try {
      await pc.restartIce();
      await _sendOffer(session, iceRestart: true);
    } catch (_) {}
  }

  Future<void> _setLocalDescriptionSafely(
    RTCPeerConnection pc,
    RTCSessionDescription raw,
  ) async {
    final tunedSdp = OpusSdpOptimizer.optimizeAudioSdp(raw.sdp ?? '');
    final tuned = RTCSessionDescription(tunedSdp, raw.type);
    try {
      await pc.setLocalDescription(tuned);
    } catch (_) {
      await pc.setLocalDescription(raw);
    }
  }

  Future<void> _sendOffer(_PeerSession session, {bool iceRestart = false}) async {
    final pc = session.pc;
    if (pc == null || session.makingOffer) return;
    try {
      session.makingOffer = true;
      final offer = await pc.createOffer({
        'offerToReceiveAudio': true,
        'offerToReceiveVideo': false,
        if (iceRestart) 'iceRestart': true,
      });
      await _setLocalDescriptionSafely(pc, offer);
      final localDesc = await pc.getLocalDescription() ?? offer;

      _signaling.send({
        'type': 'offer',
        'targetPeerId': session.peerId,
        'sdp': localDesc.sdp,
        'sdpType': localDesc.type,
      });
    } catch (_) {
      // Ignore transient signaling race; Perfect Negotiation handles retries
    } finally {
      session.makingOffer = false;
    }
  }

  Future<void> _onRemoteOffer(Map<String, dynamic> msg) async {
    final fromPeerId = msg['fromPeerId'] as String?;
    final sdp = msg['sdp'] as String?;
    if (fromPeerId == null || sdp == null) return;

    var session = _peers[fromPeerId];
    session ??= await _createPeerSession(
      RiderPeer(peerId: fromPeerId, displayName: 'Rider'),
      shouldOfferIfImpolite: false,
    );
    final pc = session.pc;
    if (pc == null) return;

    final offerCollision = session.makingOffer ||
        (pc.signalingState != null &&
            pc.signalingState != RTCSignalingState.RTCSignalingStateStable);

    session.ignoreOffer = !session.polite && offerCollision;
    if (session.ignoreOffer) {
      return;
    }

    try {
      try {
        await pc.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
      } catch (_) {
        if (session.polite) {
          await pc.setLocalDescription(RTCSessionDescription('', 'rollback'));
          await pc.setRemoteDescription(RTCSessionDescription(sdp, 'offer'));
        } else {
          rethrow;
        }
      }
      session.remoteDescriptionSet = true;
      await _flushPendingCandidates(session);

      final answer = await pc.createAnswer({'offerToReceiveAudio': true});
      await _setLocalDescriptionSafely(pc, answer);
      final localDesc = await pc.getLocalDescription() ?? answer;

      _signaling.send({
        'type': 'answer',
        'targetPeerId': fromPeerId,
        'sdp': localDesc.sdp,
        'sdpType': localDesc.type,
      });
    } catch (_) {}
  }

  Future<void> _onRemoteAnswer(Map<String, dynamic> msg) async {
    final fromPeerId = msg['fromPeerId'] as String?;
    final sdp = msg['sdp'] as String?;
    if (fromPeerId == null || sdp == null) return;

    final session = _peers[fromPeerId];
    final pc = session?.pc;
    if (session == null || pc == null) return;

    try {
      session.ignoreOffer = false;
      session.isSettingRemoteAnswerPending = true;
      await pc.setRemoteDescription(RTCSessionDescription(sdp, 'answer'));
      session.remoteDescriptionSet = true;
      await _flushPendingCandidates(session);
    } catch (_) {
    } finally {
      session.isSettingRemoteAnswerPending = false;
    }
  }

  Future<void> _onRemoteIceCandidate(Map<String, dynamic> msg) async {
    final fromPeerId = msg['fromPeerId'] as String?;
    final candidateStr = msg['candidate'] as String?;
    if (fromPeerId == null || candidateStr == null) return;

    final session = _peers[fromPeerId];
    if (session == null) return;

    final candidate = RTCIceCandidate(
      candidateStr,
      msg['sdpMid'] as String?,
      (msg['sdpMLineIndex'] as num?)?.toInt(),
    );

    if (session.ignoreOffer) return;

    if (!session.remoteDescriptionSet || session.pc == null) {
      session.pendingCandidates.add(candidate);
      return;
    }

    try {
      await session.pc!.addCandidate(candidate);
    } catch (_) {}
  }

  Future<void> _flushPendingCandidates(_PeerSession session) async {
    final pc = session.pc;
    if (pc == null || session.pendingCandidates.isEmpty) return;
    final queued = List<RTCIceCandidate>.from(session.pendingCandidates);
    session.pendingCandidates.clear();
    for (final c in queued) {
      try {
        await pc.addCandidate(c);
      } catch (_) {}
    }
  }

  void _onRemotePeerState(Map<String, dynamic> msg) {
    final peerId = msg['peerId'] as String?;
    if (peerId == null) return;
    final session = _peers[peerId];
    if (session == null) return;
    session.info = session.info.copyWith(isMuted: msg['isMuted'] == true);
    notifyListeners();
  }

  void _startStatsAndBluetoothPolling() {
    _statsTimer?.cancel();
    _statsTimer = Timer.periodic(const Duration(milliseconds: 800), (_) async {
      if (!_isCallActive) return;
      var changed = false;
      var selfSpeaking = false;

      if (!isTransmitting || _peers.isEmpty) {
        selfSpeaking = false;
      }

      for (final session in _peers.values.toList()) {
        final pc = session.pc;
        if (pc == null) continue;
        try {
          final stats = await pc.getStats();
          var peerSpeaking = false;
          for (final report in stats) {
            final values = report.values;
            if (report.type == 'inbound-rtp' ||
                (report.type == 'track' && values['remoteSource'] == true)) {
              final audioLevel = values['audioLevel'];
              if (audioLevel is num && audioLevel > 0.025) {
                peerSpeaking = true;
              }
            } else if (isTransmitting && report.type == 'media-source') {
              final audioLevel = values['audioLevel'];
              if (audioLevel is num && audioLevel > 0.03) {
                selfSpeaking = true;
              }
            }
          }
          if (session.info.isSpeaking != peerSpeaking) {
            session.info = session.info.copyWith(isSpeaking: peerSpeaking);
            changed = true;
          }
        } catch (_) {}
      }

      if (_isSelfSpeaking != selfSpeaking) {
        _isSelfSpeaking = selfSpeaking;
        changed = true;
      }

      if (changed) notifyListeners();
    });

    _btPollTimer?.cancel();
    _btPollTimer = Timer.periodic(const Duration(seconds: 4), (_) async {
      if (!_isCallActive) return;
      final bt = await _audioService.isBluetoothIntercomConnected();
      if (bt != _bluetoothConnected) {
        _bluetoothConnected = bt;
        notifyListeners();
      }
    });
  }

  Future<void> _disposePeer(String peerId) async {
    final session = _peers.remove(peerId);
    if (session == null) return;
    session.iceRecoveryTimer?.cancel();
    session.info = session.info.copyWith(isConnected: false);
    await _applyPeerVolume(session);
    for (final track in session.remoteStream?.getAudioTracks() ?? const <MediaStreamTrack>[]) {
      try {
        await track.stop();
      } catch (_) {}
    }
    try {
      await session.remoteStream?.dispose();
    } catch (_) {}
    try {
      await session.pc?.close();
    } catch (_) {}
  }

  Future<void> _disposeAllPeers() async {
    final ids = _peers.keys.toList();
    for (final id in ids) {
      await _disposePeer(id);
    }
  }

  Future<void> _disposeLocalStream() async {
    final stream = _localStream;
    _localStream = null;
    if (stream != null) {
      for (final t in stream.getTracks()) {
        try {
          await t.stop();
        } catch (_) {}
      }
      try {
        await stream.dispose();
      } catch (_) {}
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _reconnectTimer?.cancel();
    _joinAckTimer?.cancel();
    _recoveryWatchdogTimer?.cancel();
    _connectivitySub?.cancel();
    _statsTimer?.cancel();
    _btPollTimer?.cancel();
    _signaling.disconnect(notify: false);
    _announcer.dispose();
    super.dispose();
  }
}
