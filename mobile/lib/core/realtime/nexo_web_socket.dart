import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../api/api_client.dart';
import '../api/nexo_http_client.dart';
import '../config/app_config.dart';

class NexoRealtimeMessage {
  const NexoRealtimeMessage({required this.topic, required this.payload});

  final String topic;
  final Map<String, dynamic> payload;
}

class NexoWebSocketService {
  NexoWebSocketService({ApiClient? api, NexoHttpClient? transport})
      : _api = api ?? ApiClient(),
        _transport = transport ?? NexoHttpClient();

  final ApiClient _api;
  final NexoHttpClient _transport;
  final _messages = StreamController<NexoRealtimeMessage>.broadcast();
  final _connectionStates = StreamController<bool>.broadcast();
  WebSocket? _channel;
  HttpClient? _socketHttpClient;
  StreamSubscription<dynamic>? _subscription;
  Timer? _retry;
  String? _sessionId;
  String? _teamId;
  bool _closed = false;
  bool _connected = false;
  int _attempt = 0;

  Stream<NexoRealtimeMessage> get messages => _messages.stream;
  Stream<bool> get connectionStates => _connectionStates.stream;
  bool get isConnected => _connected;

  Future<void> connect(
      {required String sessionId, required String teamId}) async {
    _sessionId = sessionId;
    _teamId = teamId;
    _closed = false;
    _setConnected(false);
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
      final socketHttpClient =
          await _transport.createWebSocketHttpClient(socketUri);
      _socketHttpClient = socketHttpClient;
      final channel = await WebSocket.connect(socketUri.toString(),
          headers: {'Origin': origin.toString()},
          customClient: socketHttpClient);
      channel.pingInterval = const Duration(seconds: 25);
      _channel = channel;
      _subscription = channel.listen(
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
    late final Map<String, dynamic> message;
    try {
      message = jsonDecode(value as String) as Map<String, dynamic>;
    } catch (_) {
      _scheduleReconnect();
      return;
    }
    final event = message['event'] as String?;
    if (event == 'pusher:connection_established') {
      unawaited(
        _subscribe(
          'private-nexo.session.$sessionId.team.$teamId',
          token,
          deviceId,
        ),
      );
      unawaited(_subscribe('private-nexo.session.$sessionId', token, deviceId));
      return;
    }
    if (event == 'pusher_internal:subscription_succeeded') {
      final channel = message['channel'];
      if (channel is String) {
        if (channel == 'private-nexo.session.$sessionId.team.$teamId') {
          _attempt = 0;
          _setConnected(true);
        }
      }
      return;
    }
    if (event == 'pusher:error') {
      _scheduleReconnect();
      return;
    }
    if (event == 'pusher:ping') {
      _channel?.add(jsonEncode({'event': 'pusher:pong', 'data': {}}));
      return;
    }
    if (event != AppConfig.realtimeEventName) return;
    final rawData = message['data'];
    if (rawData is! String) return;
    late final Map<String, dynamic> data;
    try {
      data = jsonDecode(rawData) as Map<String, dynamic>;
    } catch (_) {
      return;
    }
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
    try {
      final response =
          await _api.authorizeWebSocket(authUri, channel, token, deviceId);
      _channel?.add(jsonEncode({
        'event': 'pusher:subscribe',
        'data': {'auth': response['auth'], 'channel': channel},
      }));
    } catch (_) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_closed || _retry?.isActive == true) return;
    _setConnected(false);
    final channel = _channel;
    _channel = null;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    if (channel != null) unawaited(channel.close());
    _socketHttpClient?.close(force: true);
    _socketHttpClient = null;
    final exponent = _attempt.clamp(0, 5).toInt();
    final seconds = (1 << exponent).clamp(1, 30).toInt();
    _attempt++;
    _retry = Timer(Duration(seconds: seconds), _open);
  }

  void _setConnected(bool value) {
    if (_connected == value) return;
    _connected = value;
    _connectionStates.add(value);
  }

  Future<void> _disposeChannel() async {
    await _subscription?.cancel();
    _subscription = null;
    await _channel?.close();
    _channel = null;
    _socketHttpClient?.close(force: true);
    _socketHttpClient = null;
  }

  Future<void> dispose() async {
    _closed = true;
    _retry?.cancel();
    _setConnected(false);
    await _disposeChannel();
    _transport.close();
    await _messages.close();
    await _connectionStates.close();
  }
}
