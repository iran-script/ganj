// ignore_for_file: unnecessary_overrides

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexo_player/core/api/api_client.dart';
import 'package:nexo_player/core/api/nexo_http_client.dart';
import 'package:nexo_player/core/config/app_config.dart';
import 'package:nexo_player/core/realtime/nexo_web_socket.dart';
import 'package:nexo_player/core/storage/secure_store.dart';

class _SocketApi extends ApiClient {
  @override
  Future<String?> token() async => 'test-token';

  @override
  Future<String> deviceId() async => 'test-device';

  @override
  Future<Map<String, dynamic>> authorizeWebSocket(
    Uri uri,
    String channel,
    String accessToken,
    String deviceUuid,
  ) async =>
      {'auth': 'signed:$channel'};
}

class _RealHttpOverrides extends HttpOverrides {
  // The test binding mocks HttpClient; use the SDK implementation for this loopback WebSocket.
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('connection requires private team subscribe and polling can resume',
      () async {
    final store = _MemoryStore();
    await AppConfig.load(store);
    await AppConfig.saveApiBaseUrl(store, 'http://127.0.0.1:18199');
    addTearDown(() => AppConfig.load(store));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 18199);
    final socketReady = Completer<WebSocket>();
    final channels = StreamController<String>.broadcast();
    final serverSubscription = server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      socketReady.complete(socket);
      socket.add(jsonEncode({'event': 'pusher:connection_established'}));
      socket.listen((raw) {
        final message = jsonDecode(raw as String) as Map<String, dynamic>;
        if (message['event'] == 'pusher:subscribe') {
          final data = message['data'] as Map<String, dynamic>;
          channels.add(data['channel'] as String);
        }
      });
    });
    await HttpOverrides.runZoned(() async {
      final service = NexoWebSocketService(
        api: _SocketApi(),
        transport: NexoHttpClient(qaPinEnabled: false),
      );
      final states = <bool>[];
      final stateSubscription = service.connectionStates.listen(states.add);

      try {
        final teamChannelFuture = channels.stream
            .firstWhere((channel) => channel.endsWith('.team.team-id'))
            .timeout(const Duration(seconds: 3));
        await service.connect(sessionId: 'session-id', teamId: 'team-id');
        final socket =
            await socketReady.future.timeout(const Duration(seconds: 3));
        final teamChannel = await teamChannelFuture;

        expect(teamChannel, 'private-nexo.session.session-id.team.team-id');
        expect(service.isConnected, isFalse);

        final connectedFuture =
            service.connectionStates.firstWhere((connected) => connected);
        socket.add(jsonEncode({
          'event': 'pusher_internal:subscription_succeeded',
          'channel': teamChannel,
          'data': '{}',
        }));
        await connectedFuture;
        expect(service.isConnected, isTrue);

        final disconnectedFuture = service.connectionStates
            .firstWhere((connected) => !connected);
        socket.close();
        await disconnectedFuture;
        expect(service.isConnected, isFalse);
        expect(states, containsAllInOrder([true, false]));
      } finally {
        await service.dispose();
        await stateSubscription.cancel();
      }
    }, createHttpClient: _RealHttpOverrides().createHttpClient);

    await channels.close();
    await serverSubscription.cancel();
    await server.close(force: true);
  });
}

class _MemoryStore extends SecureStore {
  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> delete(String key) async {}
}
