import 'dart:async';
import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';

typedef SignalingMessageHandler = void Function(Map<String, dynamic> message);
typedef SignalingDisconnectHandler = void Function(String reason);

class SignalingClient {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _pingTimer;
  Timer? _watchdogTimer;
  DateTime _lastActivity = DateTime.now();
  bool _manualDisconnect = false;
  int? lastLatencyMs;

  SignalingMessageHandler? onMessage;
  SignalingDisconnectHandler? onDisconnected;

  bool get isConnected => _channel != null;

  Future<void> connect(Uri wsUri) async {
    await disconnect(notify: false);
    _manualDisconnect = false;

    final channel = WebSocketChannel.connect(wsUri);
    try {
      await channel.ready.timeout(const Duration(seconds: 6));
    } catch (e) {
      try {
        await channel.sink.close();
      } catch (_) {}
      rethrow;
    }

    _channel = channel;
    _lastActivity = DateTime.now();

    _subscription = channel.stream.listen(
      (raw) {
        _lastActivity = DateTime.now();
        try {
          final decoded = jsonDecode(raw as String);
          if (decoded is Map<String, dynamic>) {
            if (decoded['type'] == 'pong' && decoded['ts'] is int) {
              lastLatencyMs =
                  DateTime.now().millisecondsSinceEpoch - (decoded['ts'] as int);
            }
            onMessage?.call(decoded);
          }
        } catch (_) {
          // Ignore malformed frame
        }
      },
      onError: (_) {
        _handleSocketLost('socket_error');
      },
      onDone: () {
        _handleSocketLost('socket_closed');
      },
      cancelOnError: true,
    );

    _startHeartbeat();
  }

  void send(Map<String, dynamic> payload) {
    final ch = _channel;
    if (ch == null) return;
    try {
      ch.sink.add(jsonEncode(payload));
    } catch (_) {
      _handleSocketLost('send_failed');
    }
  }

  void _startHeartbeat() {
    _pingTimer?.cancel();
    _watchdogTimer?.cancel();

    _pingTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_channel == null) return;
      send({
        'type': 'ping',
        'ts': DateTime.now().millisecondsSinceEpoch,
      });
    });

    _watchdogTimer = Timer.periodic(const Duration(seconds: 3), (_) {
      if (_channel == null) return;
      final elapsed = DateTime.now().difference(_lastActivity);
      if (elapsed > const Duration(seconds: 13)) {
        _handleSocketLost('heartbeat_timeout');
      }
    });
  }

  void _handleSocketLost(String reason) {
    if (_channel == null && _subscription == null) return;
    _cleanup();
    if (!_manualDisconnect) {
      onDisconnected?.call(reason);
    }
  }

  Future<void> disconnect({bool notify = false}) async {
    _manualDisconnect = !notify;
    _cleanup();
    if (notify) {
      onDisconnected?.call('manual');
    }
  }

  void _cleanup() {
    _pingTimer?.cancel();
    _pingTimer = null;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    _subscription?.cancel();
    _subscription = null;
    final ch = _channel;
    _channel = null;
    if (ch != null) {
      try {
        ch.sink.close();
      } catch (_) {}
    }
  }
}
