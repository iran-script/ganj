import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

const qaPinnedServerHost = '2.188.205.35';
const qaPinnedServerPort = 18101;
const qaPinnedServerFingerprint =
    '2ED6AD9A59600D4DE4786CCFD61509FC7A868E1D65CCF854F007DA625C273BDD';
final _qaCertificateNotBefore = DateTime.utc(2026, 11, 1, 16, 48, 59);
final _qaCertificateNotAfter = DateTime.utc(2027, 1, 30, 16, 48, 59);

class QaCertificatePin {
  QaCertificatePin({
    required this.certificateDer,
    this.host = qaPinnedServerHost,
    this.port = qaPinnedServerPort,
  });

  final List<int> certificateDer;
  final String host;
  final int port;

  factory QaCertificatePin.fromPem(Uint8List pemBytes) {
    final pem = utf8.decode(pemBytes);
    final match = RegExp(
      r'-----BEGIN CERTIFICATE-----\s*(.*?)\s*-----END CERTIFICATE-----',
      dotAll: true,
    ).firstMatch(pem);
    if (match == null) {
      throw const FormatException('QA server certificate is missing.');
    }
    final encoded = match.group(1)!.replaceAll(RegExp(r'\s'), '');
    return QaCertificatePin(certificateDer: base64Decode(encoded));
  }

  bool appliesTo(Uri uri) =>
      uri.scheme == 'https' && uri.host == host && uri.port == port;

  bool acceptsPeer({
    required String peerHost,
    required int peerPort,
    required List<int> peerCertificateDer,
    required DateTime notBefore,
    required DateTime notAfter,
    required DateTime now,
  }) {
    return peerHost == host &&
        peerPort == port &&
        _sameBytes(certificateDer, peerCertificateDer) &&
        !now.isBefore(notBefore) &&
        now.isBefore(notAfter);
  }

  bool isCurrentlyValid(DateTime now, DateTime notBefore, DateTime notAfter) =>
      !now.isBefore(notBefore) && now.isBefore(notAfter);

  static bool _sameBytes(List<int> left, List<int> right) {
    if (left.length != right.length) return false;
    var difference = 0;
    for (var index = 0; index < left.length; index++) {
      difference |= left[index] ^ right[index];
    }
    return difference == 0;
  }
}

class NexoHttpClient extends http.BaseClient {
  NexoHttpClient({
    http.Client? fallbackClient,
    bool? qaPinEnabled,
    Future<Uint8List> Function()? certificateLoader,
    DateTime Function()? clock,
  })  : _fallbackClient = fallbackClient ?? http.Client(),
        _qaPinEnabledOverride = qaPinEnabled,
        _certificateLoader = certificateLoader ?? _loadQaCertificate,
        _clock = clock ?? DateTime.now;

  final http.Client _fallbackClient;
  final bool? _qaPinEnabledOverride;
  final Future<Uint8List> Function() _certificateLoader;
  final DateTime Function() _clock;
  Future<http.Client>? _pinnedClient;
  Future<QaCertificatePin>? _pin;

  Future<bool> get _qaPinEnabled async {
    if (!kDebugMode) return false;
    if (_qaPinEnabledOverride != null) return _qaPinEnabledOverride;
    try {
      return await const MethodChannel('nexo/build_config')
              .invokeMethod<bool>('isQaDebugBuild') ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<Uint8List> _loadQaCertificate() async {
    final data =
        await rootBundle.load('assets/qa/nexo_qa_server_fullchain.crt');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final uri = request.url;
    if (!await _qaPinEnabled || !_targetsQaPinnedOrigin(uri)) {
      return _fallbackClient.send(request);
    }

    final pin = await (_pin ??= _loadPin());
    final pinnedClient = await (_pinnedClient ??= _createPinnedClient(pin));
    return pinnedClient.send(request);
  }

  static bool _targetsQaPinnedOrigin(Uri uri) =>
      uri.scheme == 'https' &&
      uri.host == qaPinnedServerHost &&
      uri.port == qaPinnedServerPort;

  static bool _targetsQaPinnedWebSocketOrigin(Uri uri) =>
      uri.scheme == 'wss' &&
      uri.host == qaPinnedServerHost &&
      uri.port == qaPinnedServerPort;

  Future<QaCertificatePin> _loadPin() async =>
      QaCertificatePin.fromPem(await _certificateLoader());

  Future<http.Client> _createPinnedClient(QaCertificatePin pin) async {
    return IOClient(_createPinnedHttpClient(pin));
  }

  Future<HttpClient> createWebSocketHttpClient(Uri uri) async {
    if (!await _qaPinEnabled || !_targetsQaPinnedWebSocketOrigin(uri)) {
      return HttpClient();
    }

    final pin = await (_pin ??= _loadPin());
    return _createPinnedHttpClient(pin);
  }

  HttpClient _createPinnedHttpClient(QaCertificatePin pin) {
    if (!pin.isCurrentlyValid(
      _clock(),
      _qaCertificateNotBefore,
      _qaCertificateNotAfter,
    )) {
      throw const TlsException('The pinned QA server certificate has expired.');
    }

    final ioClient = HttpClient(
      context: SecurityContext(withTrustedRoots: false),
    );
    ioClient.badCertificateCallback =
        (peerCertificate, host, port) => pin.acceptsPeer(
              peerHost: host,
              peerPort: port,
              peerCertificateDer: peerCertificate.der,
              notBefore: peerCertificate.startValidity,
              notAfter: peerCertificate.endValidity,
              now: _clock(),
            );
    return ioClient;
  }

  @override
  void close() {
    _fallbackClient.close();
    _pinnedClient?.then((client) => client.close());
  }
}
