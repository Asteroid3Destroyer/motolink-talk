import 'dart:math';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:motolink_talk/main.dart';
import 'package:motolink_talk/models/call_models.dart';
import 'package:motolink_talk/screens/call_screen.dart';
import 'package:motolink_talk/services/intercom_audio_service.dart';
import 'package:motolink_talk/services/reconnection_policy.dart';
import 'package:motolink_talk/services/settings_storage.dart';
import 'package:motolink_talk/services/voice_announcer.dart';
import 'package:motolink_talk/services/webrtc_call_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('ReconnectionPolicy & Utils', () {
    test('backoff grows exponentially and respects maxDelayMs', () {
      const policy = ReconnectionPolicy(baseDelayMs: 1000, maxDelayMs: 12000);
      final rng = Random(42);
      final d0 = policy.delayForAttempt(0, random: rng);
      final d1 = policy.delayForAttempt(1, random: rng);
      final d5 = policy.delayForAttempt(5, random: rng);

      expect(d0.inMilliseconds, inInclusiveRange(1000, 1350));
      expect(d1.inMilliseconds, inInclusiveRange(2000, 2350));
      expect(d5.inMilliseconds, equals(12000));
    });

    test('RoomCodeUtils normalizes and generates valid 5-char codes', () {
      expect(RoomCodeUtils.normalize('  mt-01! '), equals('MT-01'));
      final generated = RoomCodeUtils.generateCode(random: Random(1));
      expect(generated.length, equals(5));
      expect(RegExp(r'^[A-Z0-9]{5}$').hasMatch(generated), isTrue);
    });

    test('ServerUrlUtils converts http/https and bare hosts to ws/wss', () {
      expect(
        ServerUrlUtils.toWebSocketUri('https://talk.example.com').toString(),
        equals('wss://talk.example.com'),
      );
      expect(
        ServerUrlUtils.toWebSocketUri('http://192.168.1.5:8080').toString(),
        equals('ws://192.168.1.5:8080'),
      );
      expect(
        ServerUrlUtils.toHttpBaseUri('wss://talk.example.com/ws').toString(),
        equals('https://talk.example.com'),
      );
    });

    test('OpusSdpOptimizer configures FEC, DTX, and 32kbps bitrate', () {
      const sampleSdp =
          'v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\na=rtpmap:111 opus/48000/2\r\na=fmtp:111 minptime=10\r\n';
      final tuned = OpusSdpOptimizer.optimizeAudioSdp(sampleSdp);
      expect(tuned, contains('useinbandfec=1'));
      expect(tuned, contains('usedtx=1'));
      expect(tuned, contains('maxaveragebitrate=32000'));
    });
  });

  group('MotoLink UI Widget Tests', () {
    testWidgets('HomeScreen renders setup fields and start CTA', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = SettingsStorage();
      final announcer = VoiceAnnouncer()..enabled = false;
      final controller = WebRtcCallController(
        storage: storage,
        audioService: IntercomAudioService(),
        announcer: announcer,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MotoLinkTalkApp(storage: storage, controller: controller),
      );
      await tester.pumpAndSettle();

      expect(find.text('MotoLink Talk'), findsOneWidget);
      expect(find.text('ツーリング通話を開始'), findsOneWidget);
      expect(find.text('生成'), findsOneWidget);
    });

    testWidgets('CallScreen toggles between Always-On and PTT controls',
        (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = SettingsStorage();
      final announcer = VoiceAnnouncer()..enabled = false;
      final controller = WebRtcCallController(
        storage: storage,
        audioService: IntercomAudioService(),
        announcer: announcer,
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: CallScreen(controller: controller),
        ),
      );

      expect(find.text('マイク ON（タップでミュート）'), findsOneWidget);
      expect(find.text('発言中...'), findsNothing);
      expect(find.text('マイクON'), findsOneWidget);

      await controller.toggleMute();
      await tester.pump();
      expect(find.text('ミュート中（タップで通話ON）'), findsOneWidget);

      await tester.runAsync(() => controller.setTalkMode(TalkMode.pushToTalk));
      await tester.pump();
      expect(find.text('押している間だけ話す (PTT)'), findsOneWidget);

      controller.setPttPressed(true);
      await tester.pump();
      expect(find.text('送信中！離すとミュート'), findsOneWidget);
    });
  });
}
