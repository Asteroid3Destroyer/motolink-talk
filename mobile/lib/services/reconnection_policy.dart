import 'dart:math';

class ReconnectionPolicy {
  final int baseDelayMs;
  final int maxDelayMs;

  const ReconnectionPolicy({
    this.baseDelayMs = 1000,
    this.maxDelayMs = 12000,
  });

  /// Computes bounded exponential backoff with small deterministic-friendly jitter.
  Duration delayForAttempt(int attempt, {Random? random}) {
    final safeAttempt = attempt < 0 ? 0 : attempt;
    final exp = min(safeAttempt, 6);
    final rawMs = min(maxDelayMs, baseDelayMs * (1 << exp));
    final rng = random ?? Random();
    final jitter = rng.nextInt(350);
    return Duration(milliseconds: min(maxDelayMs, rawMs + jitter));
  }
}

class RoomCodeUtils {
  static String normalize(String input) {
    final upper = input.trim().toUpperCase();
    final cleaned = upper.replaceAll(RegExp(r'[^A-Z0-9_-]'), '');
    return cleaned.length > 24 ? cleaned.substring(0, 24) : cleaned;
  }

  static String generateCode({Random? random}) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final rng = random ?? Random();
    return List.generate(5, (_) => chars[rng.nextInt(chars.length)]).join();
  }
}

class ServerUrlUtils {
  /// Normalizes user-entered URL into a WebSocket URI (`ws://` or `wss://`).
  static Uri toWebSocketUri(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return Uri.parse('ws://10.0.2.2:8080');
    }
    if (!trimmed.contains('://')) {
      final isLocal = trimmed.startsWith('localhost') ||
          trimmed.startsWith('127.') ||
          trimmed.startsWith('10.') ||
          trimmed.startsWith('192.168.');
      trimmed = '${isLocal ? 'ws' : 'wss'}://$trimmed';
    } else if (trimmed.startsWith('http://')) {
      trimmed = 'ws://${trimmed.substring(7)}';
    } else if (trimmed.startsWith('https://')) {
      trimmed = 'wss://${trimmed.substring(8)}';
    }
    return Uri.parse(trimmed);
  }

  /// Normalizes user-entered URL into an HTTP base URI (`http://` or `https://`).
  static Uri toHttpBaseUri(String raw) {
    final wsUri = toWebSocketUri(raw);
    final scheme = wsUri.scheme == 'wss' ? 'https' : 'http';
    return wsUri.replace(scheme: scheme, path: '', query: null, fragment: null);
  }
}

class OpusSdpOptimizer {
  /// Tunes Opus codec fmtp line for resilient low-bandwidth mountain LTE audio:
  /// - In-band Forward Error Correction (`useinbandfec=1`)
  /// - Discontinuous Transmission (`usedtx=1`) to save battery & bandwidth during silence
  /// - 32 kbps target bitrate (`maxaveragebitrate=32000`) for clear voice on weak signal
  static String optimizeAudioSdp(String sdp) {
    final lines = sdp.split('\r\n');
    String? opusPayload;

    for (final line in lines) {
      final match = RegExp(r'^a=rtpmap:(\d+)\s+opus/48000/2', caseSensitive: false)
          .firstMatch(line);
      if (match != null) {
        opusPayload = match.group(1);
        break;
      }
    }

    if (opusPayload == null) return sdp;

    const targetParams =
        'minptime=10;useinbandfec=1;usedtx=1;maxaveragebitrate=32000;stereo=0;sprop-stereo=0';
    var fmtpUpdated = false;
    final out = <String>[];

    for (final line in lines) {
      if (line.startsWith('a=fmtp:$opusPayload ')) {
        var updated = line;
        if (!updated.contains('useinbandfec=')) {
          updated = '$updated;useinbandfec=1';
        }
        if (!updated.contains('usedtx=')) {
          updated = '$updated;usedtx=1';
        }
        if (!updated.contains('maxaveragebitrate=')) {
          updated = '$updated;maxaveragebitrate=32000';
        }
        out.add(updated);
        fmtpUpdated = true;
      } else {
        out.add(line);
      }
    }

    if (!fmtpUpdated) {
      final idx = out.indexWhere((l) => l.startsWith('a=rtpmap:$opusPayload '));
      if (idx != -1) {
        out.insert(idx + 1, 'a=fmtp:$opusPayload $targetParams');
      }
    }

    return out.join('\r\n');
  }
}

class InviteQrData {
  final String roomCode;
  final String? serverUrl;

  const InviteQrData({
    required this.roomCode,
    this.serverUrl,
  });
}

class InviteQrUtils {
  /// Builds an invite URL suitable for encoding in a QR code.
  /// - When a server URL is configured, returns `https://<host>/join?room=<CODE>`
  ///   so friends without the app can join from Safari/Chrome AND app users get
  ///   both the server URL and room code automatically.
  /// - Falls back to `motolink://join?room=<CODE>` when serverUrl is blank.
  static String buildInvitePayload({
    required String roomCode,
    required String serverUrl,
  }) {
    final normalized = RoomCodeUtils.normalize(roomCode);
    final trimmedServer = serverUrl.trim();
    if (trimmedServer.isEmpty) {
      return Uri(
        scheme: 'motolink',
        host: 'join',
        queryParameters: {'room': normalized},
      ).toString();
    }
    final base = ServerUrlUtils.toHttpBaseUri(trimmedServer);
    return base.replace(
      path: '/join',
      queryParameters: {'room': normalized},
    ).toString();
  }

  /// Parses a scanned QR string into [InviteQrData], or returns `null` if invalid.
  static InviteQrData? parseInvitePayload(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.hasScheme) {
      final scheme = uri.scheme.toLowerCase();
      if (scheme == 'http' ||
          scheme == 'https' ||
          scheme == 'ws' ||
          scheme == 'wss' ||
          scheme == 'motolink') {
        String? rawRoom = uri.queryParameters['room'] ??
            uri.queryParameters['code'] ??
            uri.queryParameters['roomCode'];
        if ((rawRoom == null || rawRoom.isEmpty) &&
            uri.pathSegments.length >= 2 &&
            uri.pathSegments.first.toLowerCase() == 'join') {
          rawRoom = uri.pathSegments[1];
        }
        final roomCode = RoomCodeUtils.normalize(rawRoom ?? '');
        if (roomCode.length < 2) return null;

        String? serverUrl;
        if (scheme == 'motolink') {
          final paramServer = uri.queryParameters['server']?.trim();
          if (paramServer != null && paramServer.isNotEmpty) {
            serverUrl = paramServer;
          }
        } else if (uri.host.isNotEmpty) {
          final httpScheme =
              (scheme == 'https' || scheme == 'wss') ? 'https' : 'http';
          final baseUri = Uri(
            scheme: httpScheme,
            host: uri.host,
            port: uri.hasPort ? uri.port : null,
          );
          serverUrl = baseUri.toString();
        }
        return InviteQrData(roomCode: roomCode, serverUrl: serverUrl);
      }
      return null;
    }

    if (RegExp(r'^[A-Za-z0-9_-]{2,24}$').hasMatch(trimmed)) {
      return InviteQrData(roomCode: RoomCodeUtils.normalize(trimmed));
    }
    return null;
  }
}
