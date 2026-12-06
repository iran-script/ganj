import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'app_config.dart';
import '../api/nexo_http_client.dart';

class ServerConnectionTester {
  ServerConnectionTester({http.Client? client}) : _client = client;

  final http.Client? _client;

  Future<ServerConnectionResult> test(String value) async {
    final normalized = AppConfig.normalizeApiBaseUrl(value);
    if (normalized == null || !AppConfig.isAllowedApiBaseUrl(normalized)) {
      throw const FormatException('Invalid API base URL.');
    }
    final baseUri = Uri.parse(normalized);
    final healthUri = baseUri.replace(path: '${baseUri.path}/health');
    final client = _client ?? NexoHttpClient();
    try {
      final response = await client.get(healthUri, headers: const {
        'Accept': 'application/json'
      }).timeout(const Duration(seconds: 8));
      if (response.statusCode == 401) {
        return const ServerConnectionResult(degraded: false, status: 'auth');
      }
      if (response.statusCode >= 200 && response.statusCode < 300) {
        try {
          final payload = jsonDecode(response.body);
          final data = payload is Map<String, dynamic> ? payload['data'] : null;
          final checks = data is Map<String, dynamic> ? data['checks'] : null;
          if (data is Map<String, dynamic> &&
              data['status'] is String &&
              checks is Map<String, dynamic>) {
            final status = data['status'] as String;
            return ServerConnectionResult(
              degraded: status.toLowerCase() == 'degraded',
              status: status,
            );
          }
        } on FormatException {
          // A successful HTTP response still needs a valid health payload.
        }
        throw const ServerConnectionException(
            kind: ServerConnectionFailure.invalidResponse);
      }
      throw ServerConnectionException(
          kind: ServerConnectionFailure.http, statusCode: response.statusCode);
    } on TimeoutException {
      throw const ServerConnectionException(
          kind: ServerConnectionFailure.timeout);
    } on SocketException {
      throw const ServerConnectionException(
          kind: ServerConnectionFailure.network);
    } on http.ClientException catch (error) {
      final message = error.message.toLowerCase();
      if (message.contains('handshake') ||
          message.contains('certificate') ||
          message.contains('tls') ||
          message.contains('ssl')) {
        throw const ServerConnectionException(
            kind: ServerConnectionFailure.ssl);
      }
      throw const ServerConnectionException(
          kind: ServerConnectionFailure.network);
    } on TlsException {
      throw const ServerConnectionException(kind: ServerConnectionFailure.ssl);
    } catch (error) {
      if (error is ServerConnectionException) rethrow;
      if (error is HandshakeException || error is CertificateException) {
        throw const ServerConnectionException(
            kind: ServerConnectionFailure.ssl);
      }
      rethrow;
    } finally {
      if (_client == null) client.close();
    }
  }
}

class ServerConnectionResult {
  const ServerConnectionResult({required this.degraded, required this.status});

  final bool degraded;
  final String status;
}

enum ServerConnectionFailure { network, timeout, http, ssl, invalidResponse }

class ServerConnectionException implements Exception {
  const ServerConnectionException({required this.kind, this.statusCode});

  final ServerConnectionFailure kind;
  final int? statusCode;
}
