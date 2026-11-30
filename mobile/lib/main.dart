import 'package:material_ui/material_ui.dart';
import 'screens/home_screen.dart';
import 'services/intercom_audio_service.dart';
import 'services/settings_storage.dart';
import 'services/voice_announcer.dart';
import 'services/webrtc_call_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final storage = SettingsStorage();
  final audioService = IntercomAudioService();
  final announcer = VoiceAnnouncer();
  final controller = WebRtcCallController(
    storage: storage,
    audioService: audioService,
    announcer: announcer,
  );
  final hadActiveSession = await storage.hasActiveCallSession();

  runApp(
    MotoLinkTalkApp(
      storage: storage,
      controller: controller,
      autoRejoinPending: hadActiveSession,
    ),
  );
}

class MotoLinkTalkApp extends StatelessWidget {
  final SettingsStorage storage;
  final WebRtcCallController controller;
  final bool autoRejoinPending;

  const MotoLinkTalkApp({
    super.key,
    required this.storage,
    required this.controller,
    this.autoRejoinPending = false,
  });

  @override
  Widget build(BuildContext context) {
    final baseDark = ThemeData.dark(useMaterial3: true);
    return MaterialApp(
      title: 'MotoLink Talk',
      debugShowCheckedModeBanner: false,
      theme: baseDark.copyWith(
        scaffoldBackgroundColor: const Color(0xFF0D1117),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFFF9800),
          secondary: Color(0xFF00E676),
          surface: Color(0xFF161B22),
          error: Color(0xFFFF5252),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF0D1117),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFF30363D)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFF30363D)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: Color(0xFFFF9800), width: 2),
          ),
        ),
      ),
      home: HomeScreen(
        storage: storage,
        controller: controller,
        autoRejoinPending: autoRejoinPending,
      ),
    );
  }
}
