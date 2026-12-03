import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../models/call_models.dart';
import '../services/webrtc_call_controller.dart';
import '../widgets/qr_invite_sheet.dart';
import '../widgets/voice_guide_filter_sheet.dart';

class CallScreen extends StatelessWidget {
  final WebRtcCallController controller;

  const CallScreen({super.key, required this.controller});

  Future<void> _confirmHangup(BuildContext context) async {
    final shouldLeave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161B22),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          '通話を終了しますか？',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: const Text(
          '終了すると自動再接続も停止します。\n画面を閉じるだけならそのままスリープできます。',
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 56,
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: const Text('続ける', style: TextStyle(fontSize: 16)),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: 56,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFF5252),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: const Text(
                      '終了する',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    if (shouldLeave == true && context.mounted) {
      await controller.leaveCall();
      if (context.mounted) {
        Navigator.of(context).pop();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _confirmHangup(context);
        }
      },
      child: AnimatedBuilder(
        animation: controller,
        builder: (context, _) {
          final statusStyle = _statusVisual(controller.phase);
          final peers = controller.peers;
          final totalRiders = peers.length + 1;

          return Scaffold(
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // High-contrast Status Banner
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: statusStyle.bgColor,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: statusStyle.accentColor, width: 2),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                statusStyle.icon,
                                color: statusStyle.accentColor,
                                size: 28,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  statusStyle.title,
                                  style: TextStyle(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: statusStyle.accentColor,
                                  ),
                                ),
                              ),
                              InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  showInviteQrDialog(
                                    context,
                                    roomCode: controller.roomCode,
                                    serverUrl: controller.serverUrl,
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFFF9800).withValues(alpha: 0.18),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: const Color(0xFFFF9800).withValues(alpha: 0.7),
                                    ),
                                  ),
                                  child: const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.qr_code_2_rounded,
                                        size: 16,
                                        color: Color(0xFFFF9800),
                                      ),
                                      SizedBox(width: 4),
                                      Text(
                                        'QR招待',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w800,
                                          fontSize: 12.5,
                                          color: Color(0xFFFF9800),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.black38,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  'ROOM ${controller.roomCode}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 12,
                            runSpacing: 6,
                            children: [
                              _StatusChip(
                                icon: Icons.group_rounded,
                                label: '$totalRiders人参加中',
                              ),
                              _StatusChip(
                                icon: controller.bluetoothConnected
                                    ? Icons.bluetooth_audio_rounded
                                    : Icons.volume_up_rounded,
                                label: controller.useSpeaker
                                    ? 'スピーカー出力'
                                    : (controller.bluetoothConnected
                                        ? 'BTインカム接続中'
                                        : '通話音声ルート'),
                              ),
                              if (controller.latencyMs != null)
                                _StatusChip(
                                  icon: Icons.speed_rounded,
                                  label: '${controller.latencyMs}ms',
                                ),
                              if (controller.reconnectCount > 0)
                                _StatusChip(
                                  icon: Icons.sync_rounded,
                                  label: '自動復帰 ${controller.reconnectCount}回',
                                ),
                              InkWell(
                                borderRadius: BorderRadius.circular(999),
                                onTap: () {
                                  HapticFeedback.lightImpact();
                                  showVoiceGuideFilterSheet(
                                    context,
                                    initialFilters: controller.voiceGuideFilters,
                                    masterTtsEnabled: controller.ttsEnabled,
                                    onChanged: (next) {
                                      controller.setAllVoiceGuideCategories(
                                        next,
                                      );
                                    },
                                  );
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black26,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: const Color(0xFFFF9800)
                                          .withValues(alpha: 0.55),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.tune_rounded,
                                        size: 13,
                                        color: Color(0xFFFF9800),
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        '音声設定 ${controller.enabledVoiceFilterCount}/${VoiceAnnouncementCategory.values.length}',
                                        style: const TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFFFFCC80),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (controller.phase == ConnectionPhase.reconnecting ||
                              controller.phase == ConnectionPhase.offlineWaiting) ...[
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    controller.lastError ??
                                        '電波が戻り次第、自動で通話に戻ります',
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: Colors.white70,
                                    ),
                                  ),
                                ),
                                TextButton.icon(
                                  onPressed: controller.forceReconnectNow,
                                  icon: const Icon(Icons.refresh_rounded, size: 18),
                                  label: const Text('今すぐ再試行'),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Riders List
                    Expanded(
                      child: ListView(
                        children: [
                          _RiderCard(
                            name: '${controller.displayName}（自分）',
                            isSelf: true,
                            isMuted: !controller.isTransmitting,
                            isSpeaking: controller.isSelfSpeaking,
                            isConnected:
                                controller.phase == ConnectionPhase.connected,
                            connectionLabel:
                                controller.phase == ConnectionPhase.connected
                                    ? '送信待機OK'
                                    : statusStyle.shortLabel,
                          ),
                          if (peers.isEmpty)
                            Container(
                              margin: const EdgeInsets.only(top: 10),
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: const Color(0xFF161B22),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: const Color(0xFF30363D)),
                              ),
                              child: Text(
                                '他のライダーを待機中...\n友達にルームコード「${controller.roomCode}」を共有してください。',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Color(0xFF9EA7B3),
                                  height: 1.5,
                                ),
                              ),
                            )
                          else ...[
                            for (final peer in peers)
                              _RiderCard(
                                name: peer.displayName,
                                isSelf: false,
                                isMuted: peer.isMuted,
                                isSpeaking: peer.isSpeaking,
                                isConnected: peer.isConnected,
                                connectionLabel: peer.connectionLabel,
                                volume: peer.volume,
                                onVolumeChanged: (v) =>
                                    controller.setPeerVolume(peer.peerId, v),
                              ),
                            if (!controller.hasTurnServer &&
                                peers.any((p) =>
                                    !p.isConnected && p.connectionLabel == '再接続中'))
                              Container(
                                margin: const EdgeInsets.only(top: 6),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF2B1F0A),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: const Color(0xFFFF9800),
                                  ),
                                ),
                                child: const Text(
                                  '音声経路（P2P）の接続に失敗しています。異なる回線（4G/5GとWi-Fi等）で繋がらない場合は、Renderに無料のTURNサーバー環境変数（TURN_URLS等）を設定してください。',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Color(0xFFFFCC80),
                                    height: 1.4,
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),

                    // Glove-Friendly Mode Toggle (Always-On <-> PTT)
                    SizedBox(
                      height: 54,
                      child: SegmentedButton<TalkMode>(
                        style: ButtonStyle(
                          textStyle: WidgetStateProperty.all(
                            const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        segments: const [
                          ButtonSegment(
                            value: TalkMode.alwaysOn,
                            icon: Icon(Icons.mic_rounded),
                            label: Text('常時通話'),
                          ),
                          ButtonSegment(
                            value: TalkMode.pushToTalk,
                            icon: Icon(Icons.touch_app_rounded),
                            label: Text('PTT (長押し)'),
                          ),
                        ],
                        selected: {controller.talkMode},
                        onSelectionChanged: (sel) {
                          HapticFeedback.selectionClick();
                          controller.setTalkMode(sel.first);
                        },
                      ),
                    ),
                    const SizedBox(height: 12),

                    // GIANT Glove-Friendly Primary Mic / PTT Button
                    _GiantTalkControl(controller: controller),
                    const SizedBox(height: 12),

                    // Large Secondary Controls Row
                    Row(
                      children: [
                        Expanded(
                          child: _UtilityButton(
                            icon: controller.useSpeaker
                                ? Icons.volume_up_rounded
                                : Icons.bluetooth_audio_rounded,
                            label: controller.useSpeaker ? 'スピーカー' : 'インカム',
                            active: !controller.useSpeaker,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              controller.toggleAudioRoute();
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _UtilityButton(
                            icon: controller.ttsEnabled
                                ? Icons.record_voice_over_rounded
                                : Icons.voice_over_off_rounded,
                            label: controller.ttsEnabled ? '音声通知ON' : '音声通知OFF',
                            active: controller.ttsEnabled,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              controller.toggleTts();
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _UtilityButton(
                            icon: Icons.call_end_rounded,
                            label: '通話終了',
                            danger: true,
                            onTap: () {
                              HapticFeedback.mediumImpact();
                              _confirmHangup(context);
                            },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  _StatusVisual _statusVisual(ConnectionPhase phase) {
    switch (phase) {
      case ConnectionPhase.connected:
        return const _StatusVisual(
          title: '接続中・通話可能',
          shortLabel: '接続中',
          icon: Icons.check_circle_rounded,
          accentColor: Color(0xFF00E676),
          bgColor: Color(0xFF0E291C),
        );
      case ConnectionPhase.connecting:
        return const _StatusVisual(
          title: 'ルームに接続中...',
          shortLabel: '接続中...',
          icon: Icons.sync_rounded,
          accentColor: Color(0xFFFF9800),
          bgColor: Color(0xFF2B1F0A),
        );
      case ConnectionPhase.reconnecting:
        return const _StatusVisual(
          title: '自動再接続中...',
          shortLabel: '再接続中',
          icon: Icons.wifi_protected_setup_rounded,
          accentColor: Color(0xFFFF9800),
          bgColor: Color(0xFF2B1F0A),
        );
      case ConnectionPhase.offlineWaiting:
        return const _StatusVisual(
          title: '圏外待機中（自動復帰ON）',
          shortLabel: '圏外待機',
          icon: Icons.signal_cellular_off_rounded,
          accentColor: Color(0xFFFF5252),
          bgColor: Color(0xFF2D1215),
        );
      case ConnectionPhase.idle:
        return const _StatusVisual(
          title: '待機中',
          shortLabel: '待機中',
          icon: Icons.pause_circle_outline_rounded,
          accentColor: Color(0xFF9EA7B3),
          bgColor: Color(0xFF161B22),
        );
    }
  }
}

class _StatusVisual {
  final String title;
  final String shortLabel;
  final IconData icon;
  final Color accentColor;
  final Color bgColor;

  const _StatusVisual({
    required this.title,
    required this.shortLabel,
    required this.icon,
    required this.accentColor,
    required this.bgColor,
  });
}

class _StatusChip extends StatelessWidget {
  final IconData icon;
  final String label;

  const _StatusChip({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: Colors.white70),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 13, color: Colors.white70),
        ),
      ],
    );
  }
}

class _RiderCard extends StatelessWidget {
  final String name;
  final bool isSelf;
  final bool isMuted;
  final bool isSpeaking;
  final bool isConnected;
  final String connectionLabel;
  final double volume;
  final ValueChanged<double>? onVolumeChanged;

  const _RiderCard({
    required this.name,
    required this.isSelf,
    required this.isMuted,
    required this.isSpeaking,
    required this.isConnected,
    required this.connectionLabel,
    this.volume = 1.0,
    this.onVolumeChanged,
  });

  @override
  Widget build(BuildContext context) {
    final highlightSpeaking = !isMuted && isSpeaking && isConnected;
    final pct = (volume * 100).round();
    final isVolumeZero = pct == 0;
    final isVolumeModified = pct != 100;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF161B22),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: highlightSpeaking
              ? const Color(0xFF00E676)
              : const Color(0xFF30363D),
          width: highlightSpeaking ? 2 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: isMuted
                    ? const Color(0xFF30363D)
                    : const Color(0xFF00E676).withValues(alpha: 0.2),
                child: Icon(
                  isMuted ? Icons.mic_off_rounded : Icons.mic_rounded,
                  color:
                      isMuted ? const Color(0xFF9EA7B3) : const Color(0xFF00E676),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      isMuted
                          ? 'ミュート中'
                          : (highlightSpeaking ? '発言中...' : 'マイクON'),
                      style: TextStyle(
                        fontSize: 12,
                        color: isMuted
                            ? const Color(0xFF9EA7B3)
                            : const Color(0xFF00E676),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: (isConnected
                          ? const Color(0xFF00E676)
                          : const Color(0xFFFF9800))
                      .withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  connectionLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: isConnected
                        ? const Color(0xFF00E676)
                        : const Color(0xFFFF9800),
                  ),
                ),
              ),
            ],
          ),
          if (!isSelf && onVolumeChanged != null) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF0D1117),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF262C36)),
              ),
              child: Row(
                children: [
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 34,
                    ),
                    tooltip: isVolumeZero ? '音量を戻す (100%)' : 'この人を消音 (0%)',
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      onVolumeChanged!(isVolumeZero ? 1.0 : 0.0);
                    },
                    icon: Icon(
                      isVolumeZero
                          ? Icons.volume_off_rounded
                          : (pct > 120
                              ? Icons.volume_up_rounded
                              : Icons.volume_down_rounded),
                      size: 20,
                      color: isVolumeZero
                          ? const Color(0xFFFF5252)
                          : const Color(0xFFFF9800),
                    ),
                  ),
                  Expanded(
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 4,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 9,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 16,
                        ),
                        activeTrackColor: isVolumeZero
                            ? const Color(0xFFFF5252)
                            : const Color(0xFFFF9800),
                        inactiveTrackColor: const Color(0xFF30363D),
                        thumbColor: isVolumeZero
                            ? const Color(0xFFFF5252)
                            : const Color(0xFFFF9800),
                      ),
                      child: Slider(
                        value: volume.clamp(0.0, 2.0),
                        min: 0.0,
                        max: 2.0,
                        divisions: 20,
                        onChanged: onVolumeChanged,
                      ),
                    ),
                  ),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: isVolumeModified
                        ? () {
                            HapticFeedback.selectionClick();
                            onVolumeChanged!(1.0);
                          }
                        : null,
                    child: Container(
                      width: 54,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isVolumeModified
                            ? const Color(0xFFFF9800).withValues(alpha: 0.16)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        isVolumeZero ? '消音' : '$pct%',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: isVolumeZero
                              ? const Color(0xFFFF5252)
                              : (isVolumeModified
                                  ? const Color(0xFFFF9800)
                                  : const Color(0xFF9EA7B3)),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GiantTalkControl extends StatelessWidget {
  final WebRtcCallController controller;

  const _GiantTalkControl({required this.controller});

  @override
  Widget build(BuildContext context) {
    if (controller.talkMode == TalkMode.pushToTalk) {
      final talking = controller.isPttPressed;
      return Listener(
        onPointerDown: (_) {
          HapticFeedback.heavyImpact();
          controller.setPttPressed(true);
        },
        onPointerUp: (_) {
          HapticFeedback.lightImpact();
          controller.setPttPressed(false);
        },
        onPointerCancel: (_) => controller.setPttPressed(false),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          height: 152,
          decoration: BoxDecoration(
            color: talking ? const Color(0xFF00C853) : const Color(0xFFFF9800),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: (talking
                        ? const Color(0xFF00C853)
                        : const Color(0xFFFF9800))
                    .withValues(alpha: 0.35),
                blurRadius: talking ? 24 : 10,
              ),
            ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                talking ? Icons.graphic_eq_rounded : Icons.mic_none_rounded,
                size: 52,
                color: Colors.black,
              ),
              const SizedBox(height: 8),
              Text(
                talking ? '送信中！離すとミュート' : '押している間だけ話す (PTT)',
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                  color: Colors.black,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final muted = controller.isMuted;
    return SizedBox(
      height: 152,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor:
              muted ? const Color(0xFF21262D) : const Color(0xFF00C853),
          foregroundColor: muted ? Colors.white : Colors.black,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(
              color: muted ? const Color(0xFFFF9800) : const Color(0xFF00E676),
              width: 2.5,
            ),
          ),
        ),
        onPressed: () {
          HapticFeedback.mediumImpact();
          controller.toggleMute();
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              muted ? Icons.mic_off_rounded : Icons.mic_rounded,
              size: 52,
            ),
            const SizedBox(height: 8),
            Text(
              muted ? 'ミュート中（タップで通話ON）' : 'マイク ON（タップでミュート）',
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UtilityButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final bool danger;
  final VoidCallback onTap;

  const _UtilityButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.danger = false,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor = danger
        ? const Color(0xFFFF5252)
        : (active ? const Color(0xFF1F2A37) : const Color(0xFF161B22));
    final fgColor = danger
        ? Colors.white
        : (active ? const Color(0xFFFF9800) : const Color(0xFF9EA7B3));
    final borderColor = danger
        ? const Color(0xFFFF5252)
        : (active ? const Color(0xFFFF9800) : const Color(0xFF30363D));

    return SizedBox(
      height: 70,
      child: Material(
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: borderColor, width: 1.5),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: fgColor, size: 24),
              const SizedBox(height: 4),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: fgColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
