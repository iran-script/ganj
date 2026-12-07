import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexo_player/core/api/nexo_http_client.dart';
import 'package:nexo_player/core/api/api_client.dart';
import 'package:nexo_player/core/errors/api_error.dart';
import 'package:nexo_player/core/config/app_config.dart';
import 'package:nexo_player/core/storage/secure_store.dart';

Future<Uint8List> _loadCertificate() async {
  final data = await rootBundle.load('assets/qa/nexo_qa_server_fullchain.crt');
  return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
}

class _MemoryStore extends SecureStore {
  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}

  @override
  Future<void> delete(String key) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QaCertificatePin pin;
  late DateTime notBefore;
  late DateTime notAfter;

  setUpAll(() async {
    pin = QaCertificatePin.fromPem(await _loadCertificate());
    notBefore = DateTime.utc(2026, 11, 1, 16, 48, 59);
    notAfter = DateTime.utc(2027, 1, 30, 16, 48, 59);
  });

  test('QA pin matches only the configured HTTPS host and port', () {
    expect(
      pin.appliesTo(Uri.parse('https://2.188.205.35:18101/api/v1')),
      isTrue,
    );
    expect(
      pin.appliesTo(Uri.parse('https://2.188.205.35:18102/api/v1')),
      isFalse,
    );
    expect(
      pin.appliesTo(Uri.parse('https://api.example.com:18101/api/v1')),
      isFalse,
    );
    expect(
      pin.appliesTo(Uri.parse('http://2.188.205.35:18101/api/v1')),
      isFalse,
    );
  });

  test('QA pin is selected for WSS only at the configured host and port',
      () async {
    var certificateLoads = 0;
    final client = NexoHttpClient(
      qaPinEnabled: true,
      certificateLoader: () async {
        certificateLoads++;
        return _loadCertificate();
      },
    );
    final pinned = await client.createWebSocketHttpClient(
      Uri.parse('wss://$qaPinnedServerHost:$qaPinnedServerPort/app/key'),
    );
    final unpinned = await client.createWebSocketHttpClient(
      Uri.parse('wss://$qaPinnedServerHost:${qaPinnedServerPort + 1}/app/key'),
    );

    pinned.close(force: true);
    unpinned.close(force: true);
    client.close();

    expect(certificateLoads, 1);
  });

  test('QA WSS client rejects the pin after certificate expiry', () async {
    final client = NexoHttpClient(
      qaPinEnabled: true,
      certificateLoader: _loadCertificate,
      clock: () => notAfter.add(const Duration(seconds: 1)),
    );

    await expectLater(
      client.createWebSocketHttpClient(
        Uri.parse('wss://$qaPinnedServerHost:$qaPinnedServerPort/app/key'),
      ),
      throwsA(isA<TlsException>()),
    );
    client.close();
  });

  test('QA pin rejects an expired certificate', () {
    final expiredAt = notAfter.add(const Duration(seconds: 1));
    expect(
      pin.acceptsPeer(
        peerHost: qaPinnedServerHost,
        peerPort: qaPinnedServerPort,
        peerCertificateDer: pin.certificateDer,
        notBefore: notBefore,
        notAfter: notAfter,
        now: expiredAt,
      ),
      isFalse,
    );
  });

  test('QA pin rejects a changed certificate', () {
    final changedCertificate = List<int>.from(pin.certificateDer);
    changedCertificate[changedCertificate.length ~/ 2] ^= 1;

    expect(
      pin.acceptsPeer(
        peerHost: qaPinnedServerHost,
        peerPort: qaPinnedServerPort,
        peerCertificateDer: changedCertificate,
        notBefore: notBefore,
        notAfter: notAfter,
        now: DateTime.utc(2026, 12, 4),
      ),
      isFalse,
    );
  });

  test('QA pin rejects a certificate from another host or port', () {
    final now = DateTime.utc(2026, 12, 4);
    bool accepts(String host, int port) => pin.acceptsPeer(
          peerHost: host,
          peerPort: port,
          peerCertificateDer: pin.certificateDer,
          notBefore: notBefore,
          notAfter: notAfter,
          now: now,
        );

    expect(accepts('2.188.205.36', qaPinnedServerPort), isFalse);
    expect(accepts(qaPinnedServerHost, qaPinnedServerPort + 1), isFalse);
  });

  test('production mode does not enable the QA certificate pin', () async {
    var fallbackRequests = 0;
    final client = NexoHttpClient(
      qaPinEnabled: false,
      fallbackClient: MockClient((request) async {
        fallbackRequests++;
        return http.Response('{}', 200);
      }),
      certificateLoader: () async => throw StateError('Pin must stay unused.'),
    );

    try {
      await client.send(http.Request(
        'GET',
        Uri.parse(
          'https://$qaPinnedServerHost:$qaPinnedServerPort/api/v1/health',
        ),
      ));
    } finally {
      client.close();
    }

    expect(fallbackRequests, 1);
  });

  test('QA HTTP client routes the pinned origin through its pinned client',
      () async {
    var certificateLoads = 0;
    var fallbackRequests = 0;
    final client = NexoHttpClient(
      qaPinEnabled: true,
      fallbackClient: MockClient((_) async {
        fallbackRequests++;
        return http.Response('{}', 200);
      }),
      certificateLoader: () async {
        certificateLoads++;
        return _loadCertificate();
      },
    );

    try {
      final response = await client.send(http.Request(
          'GET',
          Uri.parse(
            'https://$qaPinnedServerHost:$qaPinnedServerPort/api/v1/health',
          )));
      expect(response.statusCode, 400);
    } finally {
      client.close();
    }

    expect(certificateLoads, 1);
    expect(fallbackRequests, 0);
  });

  test('TLS failures map to a certificate-specific user message', () {
    final error = ApiClient.transportFailureCode(
      const HandshakeException('certificate changed'),
    );

    expect(error, 'SSL_CERTIFICATE_INVALID');
    expect(
      const ApiError(code: 'SSL_CERTIFICATE_INVALID', message: '').userMessage,
      contains('گواهی SSL'),
    );
  });

  test('API requests surface a changed certificate as an SSL error', () async {
    final store = _MemoryStore();
    await AppConfig.load(store);
    await AppConfig.saveApiBaseUrl(store, 'https://api.example.com');
    final api = ApiClient(
      store: store,
      client: MockClient((_) async =>
          throw http.ClientException('certificate handshake failed')),
    );

    await expectLater(
      api.get('/games'),
      throwsA(isA<ApiError>().having(
        (error) => error.code,
        'code',
        'SSL_CERTIFICATE_INVALID',
      )),
    );
  });

  test('QA pin rejects a certificate before its validity period', () {
    expect(
      pin.acceptsPeer(
        peerHost: qaPinnedServerHost,
        peerPort: qaPinnedServerPort,
        peerCertificateDer: pin.certificateDer,
        notBefore: notBefore,
        notAfter: notAfter,
        now: notBefore.subtract(const Duration(seconds: 1)),
      ),
      isFalse,
    );
  });
}
