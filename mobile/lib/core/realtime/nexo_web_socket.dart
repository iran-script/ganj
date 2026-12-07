import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../api/api_client.dart';
import '../config/app_config.dart';

class NexoRealtimeMessage {
  const NexoRealtimeMessage({required this.topic, required this.payload});

  final String topic;
  final Map<String, dynamic> payload;
}

class NexoWebSocketService {
  NexoWebSocketService({ApiClient? api}) : _api = api ?? ApiClient();

  final ApiClient _api;
  final _messages = StreamController<NexoRealtimeMessage>.broadcast();
  WebSocket? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _retry;
  String? _sessionId;
  String? _teamId;
  bool _closed = false;
  int _attempt = 0;

  Stream<NexoRealtimeMessage> get messages => _messages.stream;
  bool get isConnected => _channel != null;

  Future<void> connect(
      {required String sessionId, required String teamId}) async {
    _sessionId = sessionId;
    _teamId = teamId;
    _closed = false;
    _retry?.cancel();
    await _open();
  }

  Future<void> _open() async {
    final sessionId = _sessionId;
    final teamId = _teamId;
    if (_closed || sessionId == null || teamId == null) return;
    await _disposeChannel();
    final token = await _api.token();
    final deviceId = await _api.deviceId();
    if (token == null || token.isEmpty) return;
    final base = Uri.parse(AppConfig.apiBaseUrl);
    final origin = base.replace(path: '', query: '', fragment: '');
    final scheme = origin.scheme == 'https' ? 'wss' : 'ws';
    final socketUri = origin.replace(
      scheme: scheme,
      path: '/app/${Uri.encodeComponent(AppConfig.reverbAppKey)}',
      queryParameters: const {
        'protocol': '7',
        'client': 'nexo_flutter',
        'version': '1.0',
        'flash': 'false',
      },
    );
    try {
      final channel = await WebSocket.connect(socketUri.toString(),
          headers: {'Origin': origin.toString()});
      channel.pingInterval = const Duration(seconds: 25);
      _channel = channel;
      _attempt = 0;
      _subscription = channel.stream.listen(
        (value) => _onMessage(value, sessionId, teamId, token, deviceId),
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _onMessage(dynamic value, String sessionId, String teamId, String token,
      String deviceId) {
    final message = jsonDecode(value as String) as Map<String, dynamic>;
    final event = message['event'] as String?;
    if (event == 'pusher:connection_established') {
      _subscribe(
          'private-nexo.session.$sessionId.team.$teamId', token, deviceId);
      _subscribe('private-nexo.session.$sessionId', token, deviceId);
      return;
    }
    if (event == 'pusher:ping') {
      _channel?.add(jsonEncode({'event': 'pusher:pong', 'data': {}}));
      return;
    }
    if (event != AppConfig.realtimeEventName) return;
    final data = jsonDecode(message['data'] as String) as Map<String, dynamic>;
    final payload = data['payload'];
    if (data['topic'] is String && payload is Map<String, dynamic>) {
      _messages.add(NexoRealtimeMessage(
          topic: data['topic'] as String, payload: payload));
    }
  }

  Future<void> _subscribe(String channel, String token, String deviceId) async {
    final base = Uri.parse(AppConfig.apiBaseUrl);
    final authUri = base.replace(
      path:
          '${base.path.replaceFirst(RegExp(r'/api/v1$'), '')}/broadcasting/auth',
      query: '',
      fragment: '',
    );
    final response =
        await _api.authorizeWebSocket(authUri, channel, token, deviceId);
    _channel?.add(jsonEncode({
      'event': 'pusher:subscribe',
      'data': {'auth': response['auth'], 'channel': channel},
    }));
  }

  void _scheduleReconnect() {
    if (_closed || _retry?.isActive == true) return;
    _channel = null;
    final exponent = _attempt.clamp(0, 5).toInt();
    final seconds = (1 << exponent).clamp(1, 30).toInt();
    _attempt++;
    _retry = Timer(Duration(seconds: seconds), _open);
  }

  Future<void> _disposeChannel() async {
    await _subscription?.cancel();
    _subscription = null;
    await _channel?.close();
    _channel = null;
  }

  Future<void> dispose() async {
    _closed = true;
    _retry?.cancel();
    await _disposeChannel();
    await _messages.close();
  }
}
