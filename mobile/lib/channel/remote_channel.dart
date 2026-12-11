import 'package:http/http.dart' as http;

import '../api/tv_api.dart';
import '../models/tv_models.dart';
import 'http_helper.dart';

/// Remote relay transport: `https://<server>/api/devices/<deviceId>/tv/...`
/// authenticated with the parent account's session token.
/// See docs/implementation.md 4.2, 6.1 and protocol/server-api.md.
class RemoteChannel implements TvTransport {
  RemoteChannel({
    required this.serverBaseUrl,
    required this.deviceId,
    required this.sessionToken,
    http.Client? client,
    this.timeout = const Duration(seconds: 12),
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null;

  final String serverBaseUrl;
  final String deviceId;
  final String sessionToken;
  final Duration timeout;
  final http.Client _client;
  final bool _ownsClient;

  @override
  TvChannelKind get kind => TvChannelKind.remote;

  Uri _buildUri(String path, Map<String, String>? query) {
    final base = parseAndValidateServerBaseUri(serverBaseUrl);
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    final basePath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    final encodedId = Uri.encodeComponent(deviceId);
    return base.replace(
      path: '$basePath/api/devices/$encodedId/tv$normalizedPath',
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
    return sendJsonHttp(
      client: _client,
      method: method,
      uri: _buildUri(path, query),
      headers: {
        'Authorization': 'Bearer $sessionToken',
      },
      body: body,
      timeout: timeout,
    );
  }

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
