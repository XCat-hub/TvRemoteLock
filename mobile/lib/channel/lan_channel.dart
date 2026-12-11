import 'package:http/http.dart' as http;

import '../api/tv_api.dart';
import '../models/tv_models.dart';
import 'http_helper.dart';

/// Direct LAN transport: `http://<host>:<port>/api/tv/...` with optional Bearer token.
/// See docs/implementation.md 4.2, 6.1, 6.3.
class LanChannel implements TvTransport {
  LanChannel({
    required this.host,
    required this.port,
    this.token,
    http.Client? client,
    this.timeout = const Duration(seconds: 8),
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null;

  final String host;
  final int port;
  final String? token;
  final Duration timeout;
  final http.Client _client;
  final bool _ownsClient;

  @override
  TvChannelKind get kind => TvChannelKind.lan;

  Uri _buildUri(String path, Map<String, String>? query) {
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return Uri(
      scheme: 'http',
      host: host,
      port: port,
      path: '/api/tv$normalizedPath',
      queryParameters: (query != null && query.isNotEmpty) ? query : null,
    );
  }

  @override
  Future<dynamic> send({
    required String method,
    required String path,
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) async {
    final headers = <String, String>{};
    if (token != null && token!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return sendJsonHttp(
      client: _client,
      method: method,
      uri: _buildUri(path, query),
      headers: headers,
      body: body,
      timeout: timeout,
    );
  }

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }

  /// Probes `GET http://<host>:<port>/api/tv/info` within [timeout] (default 1.5s,
  /// per docs/implementation.md 6.3). If [expectedDeviceId] is supplied, verifies
  /// the TV's `deviceId` matches. Returns `null` if unreachable or mismatched.
  static Future<TvInfo?> probeInfo({
    required String host,
    required int port,
    String? expectedDeviceId,
    Duration timeout = const Duration(milliseconds: 1500),
    http.Client? client,
  }) async {
    if (host.trim().isEmpty || port <= 0 || port > 65535) return null;
    final channel = LanChannel(
      host: host.trim(),
      port: port,
      client: client,
      timeout: timeout,
    );
    try {
      final raw = await channel.send(method: 'GET', path: '/info');
      if (raw is! Map<String, dynamic>) return null;
      final info = TvInfo.fromJson(raw);
      if (info.deviceId.isEmpty) return null;
      if (expectedDeviceId != null && info.deviceId != expectedDeviceId) {
        return null;
      }
      return info;
    } catch (_) {
      return null;
    } finally {
      channel.close();
    }
  }
}
