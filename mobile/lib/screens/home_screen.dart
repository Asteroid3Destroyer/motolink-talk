import 'dart:convert';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../models/call_models.dart';
import '../services/reconnection_policy.dart';
import '../services/settings_storage.dart';
import '../services/webrtc_call_controller.dart';
import '../widgets/qr_invite_sheet.dart';
import '../widgets/voice_guide_filter_sheet.dart';
import 'call_screen.dart';
import 'qr_scan_screen.dart';

class HomeScreen extends StatefulWidget {
  final SettingsStorage storage;
  final WebRtcCallController controller;
  final bool autoRejoinPending;

  const HomeScreen({
    super.key,
    required this.storage,
    required this.controller,
    this.autoRejoinPending = false,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _nameCtrl = TextEditingController();
  final _roomCtrl = TextEditingController();
  final _serverCtrl = TextEditingController();

  bool _ttsEnabled = true;
  Map<VoiceAnnouncementCategory, bool> _voiceGuideFilters =
      defaultVoiceGuideFilters();
  bool _autoRejoinOnLaunch = true;
  TalkMode _talkMode = TalkMode.alwaysOn;
  bool _useSpeaker = false;
  bool _isJoining = false;
  bool _isCheckingServer = false;
  String? _serverStatusMessage;
  bool? _serverHealthy;

  @override
  void initState() {
    super.initState();
    _loadInitial();
  }

  Future<void> _loadInitial() async {
    final settings = await widget.storage.loadSettings();
    if (!mounted) return;
    setState(() {
      _nameCtrl.text = settings.displayName;
      _roomCtrl.text = settings.roomCode;
      _serverCtrl.text = settings.serverUrl;
      _ttsEnabled = settings.ttsEnabled;
      _voiceGuideFilters = settings.resolvedVoiceGuideFilters();
      _autoRejoinOnLaunch = settings.autoRejoinOnLaunch;
      _talkMode = settings.talkMode;
      _useSpeaker = settings.useSpeaker;
    });

    if (widget.autoRejoinPending &&
        settings.autoRejoinOnLaunch &&
        settings.roomCode.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _joinCall(isAutoResume: true);
      });
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _roomCtrl.dispose();
    _serverCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkServerHealth() async {
    setState(() {
      _isCheckingServer = true;
      _serverStatusMessage = null;
      _serverHealthy = null;
    });
    try {
      final uri = ServerUrlUtils.toHttpBaseUri(_serverCtrl.text)
          .replace(path: '/health');
      final res = await http.get(uri).timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body);
        final rooms = json['rooms'] ?? 0;
        final peers = json['peers'] ?? 0;
        setState(() {
          _serverHealthy = true;
          _serverStatusMessage =
              '接続OK (稼働中ルーム: $rooms / 接続ライダー: $peers人)';
        });
      } else {
        setState(() {
          _serverHealthy = false;
          _serverStatusMessage = 'サーバー応答エラー: HTTP ${res.statusCode}';
        });
      }
    } catch (e) {
      setState(() {
        _serverHealthy = false;
        _serverStatusMessage = 'サーバーに接続できません。URLを確認してください。';
      });
    } finally {
      if (mounted) {
        setState(() => _isCheckingServer = false);
      }
    }
  }

  void _generateRoomCode() {
    final code = RoomCodeUtils.generateCode();
    setState(() {
      _roomCtrl.text = code;
    });
  }

  Future<void> _copyInvite() async {
    final code = RoomCodeUtils.normalize(_roomCtrl.text);
    if (code.length < 2) {
      _showSnack('先に2文字以上のルームコードを入力または作成してください');
      return;
    }
    final invite =
        'MotoLink Talk ツーリング通話\nルームコード: $code\nサーバー: ${_serverCtrl.text.trim()}';
    await Clipboard.setData(ClipboardData(text: invite));
    _showSnack('招待情報（ルームコード: $code）をコピーしました');
  }

  Future<void> _showInviteQr() async {
    final code = RoomCodeUtils.normalize(_roomCtrl.text);
    if (code.length < 2) {
      _showSnack('先に2文字以上のルームコードを入力または作成してください');
      return;
    }
    await showInviteQrDialog(
      context,
      roomCode: code,
      serverUrl: _serverCtrl.text.trim(),
    );
  }

  Future<void> _scanQrAndJoin() async {
    final result = await Navigator.of(context).push<InviteQrData>(
      MaterialPageRoute<InviteQrData>(
        builder: (_) => const QrScanScreen(),
      ),
    );
    if (result == null || !mounted) return;

    setState(() {
      _roomCtrl.text = result.roomCode;
      if (result.serverUrl != null && result.serverUrl!.isNotEmpty) {
        _serverCtrl.text = result.serverUrl!;
      }
    });
    _showSnack('QRを読み取りました（ルーム: ${result.roomCode}）');
    await _joinCall();
  }

  Future<void> _joinCall({bool isAutoResume = false}) async {
    final roomCode = RoomCodeUtils.normalize(_roomCtrl.text);
    final displayName = _nameCtrl.text.trim().isEmpty
        ? 'ライダー'
        : _nameCtrl.text.trim();
    final serverUrl = _serverCtrl.text.trim();

    if (roomCode.length < 2) {
      _showSnack('ルームコード（2文字以上の英数字）を入力してください');
      return;
    }

    setState(() => _isJoining = true);
    final newSettings = AppSettings(
      displayName: displayName,
      roomCode: roomCode,
      serverUrl: serverUrl,
      ttsEnabled: _ttsEnabled,
      autoRejoinOnLaunch: _autoRejoinOnLaunch,
      talkMode: _talkMode,
      useSpeaker: _useSpeaker,
      voiceGuideFilters: _voiceGuideFilters,
    );
    await widget.storage.saveSettings(newSettings);

    final started = await widget.controller.startCall(
      displayName: displayName,
      roomCode: roomCode,
      serverUrl: serverUrl,
      talkMode: _talkMode,
      useSpeaker: _useSpeaker,
      ttsEnabled: _ttsEnabled,
      voiceGuideFilters: _voiceGuideFilters,
      isAutoResumeOnLaunch: isAutoResume,
    );

    if (!mounted) return;
    setState(() => _isJoining = false);

    if (!started) {
      _showSnack(
        widget.controller.lastError ?? '通話の開始に失敗しました（権限を確認してください）',
      );
      return;
    }

    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CallScreen(controller: widget.controller),
      ),
    );
    if (!mounted) return;
    setState(() {
      _ttsEnabled = widget.controller.ttsEnabled;
      _voiceGuideFilters = Map<VoiceAnnouncementCategory, bool>.from(
        widget.controller.voiceGuideFilters,
      );
    });
  }

  Future<void> _openVoiceGuideFilters() async {
    await showVoiceGuideFilterSheet(
      context,
      initialFilters: _voiceGuideFilters,
      masterTtsEnabled: _ttsEnabled,
      onChanged: (next) async {
        if (!mounted) return;
        setState(() {
          _voiceGuideFilters = next;
        });
        final current = await widget.storage.loadSettings();
        await widget.storage.saveSettings(
          current.copyWith(voiceGuideFilters: next),
        );
      },
    );
  }

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFF9800).withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFFFF9800)),
                    ),
                    child: const Icon(
                      Icons.headset_mic_rounded,
                      color: Color(0xFFFF9800),
                      size: 28,
                    ),
                  ),
                  const SizedBox(width: 14),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'MotoLink Talk',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.3,
                          ),
                        ),
                        Text(
                          '圏外自動復帰・インカム対応 グループ通話',
                          style: TextStyle(
                            fontSize: 13,
                            color: Color(0xFF9EA7B3),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // Rider & Room Card
              _SectionCard(
                title: 'ツーリングルーム設定',
                children: [
                  TextField(
                    controller: _nameCtrl,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'あなたの名前（インカム読み上げ用）',
                      hintText: '例: タロウ / ZX-25R',
                      prefixIcon: Icon(Icons.two_wheeler_rounded),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _roomCtrl,
                          textCapitalization: TextCapitalization.characters,
                          decoration: const InputDecoration(
                            labelText: 'ルームコード / 合言葉',
                            hintText: '例: HAKONE1',
                            prefixIcon: Icon(Icons.tag_rounded),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        height: 56,
                        child: OutlinedButton.icon(
                          onPressed: _generateRoomCode,
                          icon: const Icon(Icons.casino_rounded),
                          label: const Text('生成'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: OutlinedButton.icon(
                            onPressed: _showInviteQr,
                            icon: const Icon(Icons.qr_code_2_rounded, size: 19),
                            label: const Text('招待QRを表示'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SizedBox(
                          height: 46,
                          child: OutlinedButton.icon(
                            onPressed: _copyInvite,
                            icon: const Icon(Icons.copy_rounded, size: 18),
                            label: const Text('招待文コピー'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Mode & Touring Options Card
              _SectionCard(
                title: 'インカム・動作設定',
                children: [
                  SegmentedButton<TalkMode>(
                    segments: const [
                      ButtonSegment(
                        value: TalkMode.alwaysOn,
                        icon: Icon(Icons.mic_rounded),
                        label: Text('常時通話'),
                      ),
                      ButtonSegment(
                        value: TalkMode.pushToTalk,
                        icon: Icon(Icons.touch_app_rounded),
                        label: Text('PTT (押して話す)'),
                      ),
                    ],
                    selected: {_talkMode},
                    onSelectionChanged: (sel) {
                      setState(() => _talkMode = sel.first);
                    },
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('音声アナウンス（TTS）'),
                    subtitle: const Text('「再接続しました」「圏外です」等をインカムへ読み上げ'),
                    value: _ttsEnabled,
                    onChanged: (v) => setState(() => _ttsEnabled = v),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: _openVoiceGuideFilters,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D1117),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF30363D)),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.tune_rounded,
                            size: 20,
                            color: Color(0xFFFF9800),
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '音声ガイド項目のカスタマイズ',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  '入室・再接続・圏外など必要なものだけON/OFF',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFF9EA7B3),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFF9800)
                                  .withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${VoiceAnnouncementCategory.values.where((c) => _voiceGuideFilters[c] ?? true).length}/${VoiceAnnouncementCategory.values.length} ON',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFFFF9800),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: Color(0xFF9EA7B3),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('アプリ再起動時に自動再参加'),
                    subtitle: const Text('OSによる再起動時も前回のルームへ自動で戻ります'),
                    value: _autoRejoinOnLaunch,
                    onChanged: (v) => setState(() => _autoRejoinOnLaunch = v),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Server Card
              _SectionCard(
                title: '接続先サーバー',
                children: [
                  TextField(
                    controller: _serverCtrl,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'シグナリングサーバー URL',
                      hintText: 'wss://your-server.example.com',
                      prefixIcon: Icon(Icons.dns_rounded),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed:
                              _isCheckingServer ? null : _checkServerHealth,
                          icon: _isCheckingServer
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.network_check_rounded),
                          label: const Text('サーバー疎通テスト'),
                        ),
                      ),
                    ],
                  ),
                  if (_serverStatusMessage != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _serverStatusMessage!,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: _serverHealthy == true
                            ? const Color(0xFF00E676)
                            : const Color(0xFFFF5252),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 20),

              // QR Scan Join CTA
              SizedBox(
                height: 56,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFFF9800),
                    side: const BorderSide(color: Color(0xFFFF9800), width: 1.5),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  onPressed: _isJoining ? null : _scanQrAndJoin,
                  icon: const Icon(Icons.qr_code_scanner_rounded, size: 24),
                  label: const Text('QRを読み取って参加'),
                ),
              ),
              const SizedBox(height: 12),

              // Giant Join CTA
              SizedBox(
                height: 70,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFF9800),
                    foregroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  onPressed: _isJoining ? null : () => _joinCall(),
                  icon: _isJoining
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(
                            strokeWidth: 3,
                            color: Colors.black,
                          ),
                        )
                      : const Icon(Icons.play_arrow_rounded, size: 32),
                  label: Text(_isJoining ? '接続準備中...' : 'ツーリング通話を開始'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final List<Widget> children;

  const _SectionCard({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF161B22),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFF30363D)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Color(0xFFFF9800),
                letterSpacing: 0.4,
              ),
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}
