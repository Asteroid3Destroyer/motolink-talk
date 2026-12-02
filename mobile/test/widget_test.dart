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

    test('InviteQrUtils builds and parses join URLs and plain room codes', () {
      final url = InviteQrUtils.buildInvitePayload(
        roomCode: ' hakone1 ',
        serverUrl: 'wss://motolink.onrender.com',
      );
      expect(url, equals('https://motolink.onrender.com/join?room=HAKONE1'));

      final parsedUrl = InviteQrUtils.parseInvitePayload(url);
      expect(parsedUrl, isNotNull);
      expect(parsedUrl!.roomCode, equals('HAKONE1'));
      expect(parsedUrl.serverUrl, equals('https://motolink.onrender.com'));

      final parsedCustom = InviteQrUtils.parseInvitePayload(
        'motolink://join?room=mt-99&server=https://custom.example.com',
      );
      expect(parsedCustom, isNotNull);
      expect(parsedCustom!.roomCode, equals('MT-99'));
      expect(parsedCustom.serverUrl, equals('https://custom.example.com'));

      final parsedPlain = InviteQrUtils.parseInvitePayload('RIDE77');
      expect(parsedPlain, isNotNull);
      expect(parsedPlain!.roomCode, equals('RIDE77'));
      expect(parsedPlain.serverUrl, isNull);

      expect(InviteQrUtils.parseInvitePayload('https://google.com'), isNull);
      expect(InviteQrUtils.parseInvitePayload('invalid spaces!'), isNull);
    });

    test('VoiceAnnouncer uses steady moderated defaultVolume', () {
      expect(VoiceAnnouncer.defaultVolume, inInclusiveRange(0.3, 0.6));
    });
  });

  group('MotoLink UI Widget Tests', () {
    testWidgets('HomeScreen renders setup fields, QR actions, and start CTA',
        (tester) async {
      SharedPreferences.setMockInitialValues({
        'motolink_room_code': 'MT55',
        'motolink_auto_rejoin': false,
      });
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
      expect(find.text('招待QRを表示'), findsOneWidget);
      expect(find.text('QRを読み取って参加'), findsOneWidget);

      await tester.ensureVisible(find.text('招待QRを表示'));
      await tester.tap(find.text('招待QRを表示'));
      await tester.pumpAndSettle();
      expect(find.text('QRコードで招待'), findsOneWidget);
      expect(find.text('ROOM: MT55'), findsOneWidget);
      await tester.tap(find.text('閉じる'));
      await tester.pumpAndSettle();
    });

    testWidgets('CallScreen toggles between Always-On and PTT and opens QR dialog',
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
      expect(find.text('QR招待'), findsOneWidget);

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

    test('SettingsStorage persists and clamps per-rider volumes', () async {
      SharedPreferences.setMockInitialValues({});
      final storage = SettingsStorage();
      await storage.savePeerVolumes({
        'rider-a': 1.6,
        'rider-b': 0.0,
        'rider-c': 5.0,
      });
      final loaded = await storage.loadPeerVolumes();
      expect(loaded['rider-a'], equals(1.6));
      expect(loaded['rider-b'], equals(0.0));
      expect(loaded['rider-c'], equals(2.0));
    });

    testWidgets('CallScreen displays per-rider volume mixer and updates volume',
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

      controller.upsertPeerForTest(
        const RiderPeer(
          peerId: 'peer-jiro',
          displayName: 'ジロウ',
          isConnected: true,
          connectionLabel: '通話中',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(useMaterial3: true),
          home: CallScreen(controller: controller),
        ),
      );

      expect(find.text('ジロウ'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(find.byType(Slider), findsOneWidget);

      await tester.runAsync(() => controller.setPeerVolume('peer-jiro', 1.5));
      await tester.pump();
      expect(find.text('150%'), findsOneWidget);

      // Tap quick mute icon button for that rider
      final muteFinder = find.byIcon(Icons.volume_up_rounded).last;
      await tester.ensureVisible(muteFinder);
      await tester.pumpAndSettle();
      await tester.tap(muteFinder);
      await tester.pump();
      expect(find.text('消音'), findsOneWidget);
      expect(controller.getPeerVolume('peer-jiro'), equals(0.0));

      // Tap quick unmute icon button to restore 100%
      final unmuteFinder = find.byIcon(Icons.volume_off_rounded);
      await tester.ensureVisible(unmuteFinder);
      await tester.pumpAndSettle();
      await tester.tap(unmuteFinder);
      await tester.pump();
      expect(find.text('100%'), findsOneWidget);
      expect(controller.getPeerVolume('peer-jiro'), equals(1.0));
    });
  });
}
