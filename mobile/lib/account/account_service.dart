import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../channel/http_helper.dart';
import '../models/tv_models.dart';
import '../storage/tv_list_store.dart';

/// Callback to open an external URL (defaults to `url_launcher` external browser).
typedef ExternalUrlLauncher = Future<bool> Function(Uri uri);

/// Account, device binding, and subscription status service.
///
/// IMPORTANT (docs/implementation.md 6.1):
/// Contains NO payment code and displays NO subscription prices.
/// Opening "Subscribe" or "Manage Subscription" requests a one-time web ticket
/// URL via `POST /api/account/web-ticket` and opens it in the system browser.
class AccountService {
  AccountService({
    required this.store,
    http.Client? client,
    ExternalUrlLauncher? urlLauncher,
    this.timeout = const Duration(seconds: 12),
  })  : _client = client ?? http.Client(),
        _ownsClient = client == null,
        _urlLauncher = urlLauncher ?? _defaultExternalLauncher;

  final TvListStore store;
  final http.Client _client;
  final bool _ownsClient;
  final ExternalUrlLauncher _urlLauncher;
  final Duration timeout;

  static Future<bool> _defaultExternalLauncher(Uri uri) {
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Uri _buildUri(String path) {
    final base = parseAndValidateServerBaseUri(store.serverBaseUrl);
    final basePath = base.path.endsWith('/')
        ? base.path.substring(0, base.path.length - 1)
        : base.path;
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return base.replace(path: '$basePath$normalizedPath');
  }

  Map<String, String> _authHeaders() {
    final token = store.sessionToken;
    if (token == null || token.isEmpty) {
      throw const TvApiException(
        statusCode: 401,
        errorCode: 'unauthorized',
        message: 'Not signed in.',
      );
    }
    return {'Authorization': 'Bearer $token'};
  }

  /// `POST /api/account/register`
  Future<AccountProfile> register(String email, String password) async {
    final raw = await sendJsonHttp(
      client: _client,
      method: 'POST',
      uri: _buildUri('/api/account/register'),
      body: {
        'email': email.trim(),
        'password': password,
      },
      timeout: timeout,
    );
    return _handleAuthResponse(raw);
  }

  /// `POST /api/account/login`
  Future<AccountProfile> login(String email, String password) async {
    final raw = await sendJsonHttp(
      client: _client,
      method: 'POST',
      uri: _buildUri('/api/account/login'),
      body: {
        'email': email.trim(),
        'password': password,
      },
      timeout: timeout,
    );
    return _handleAuthResponse(raw);
  }

  Future<AccountProfile> _handleAuthResponse(dynamic raw) async {
    if (raw is! Map<String, dynamic>) {
      throw const TvApiException(
        statusCode: 500,
        errorCode: 'invalid_response',
        message: 'Invalid auth response.',
      );
    }
    final token = raw['token'];
    final user = raw['user'];
    if (token is! String || token.isEmpty || user is! Map<String, dynamic>) {
      throw const TvApiException(
        statusCode: 500,
        errorCode: 'invalid_response',
        message: 'Missing token or user in auth response.',
      );
    }
    await store.saveSessionToken(token);
    return AccountProfile.fromJson(user);
  }

  /// `POST /api/account/logout`
  Future<void> logout() async {
    try {
      if (store.hasSessionToken) {
        await sendJsonHttp(
          client: _client,
          method: 'POST',
          uri: _buildUri('/api/account/logout'),
          headers: _authHeaders(),
          timeout: timeout,
        );
      }
    } catch (_) {
      // Best-effort server logout; always clear local session afterwards.
    } finally {
      await store.clearAccountBindings();
    }
  }

  /// `GET /api/account/me`
  Future<AccountProfile> getMe() async {
    final raw = await sendJsonHttp(
      client: _client,
      method: 'GET',
      uri: _buildUri('/api/account/me'),
      headers: _authHeaders(),
      timeout: timeout,
    );
    if (raw is! Map<String, dynamic>) {
      throw const TvApiException(
        statusCode: 500,
        errorCode: 'invalid_response',
        message: 'Invalid account profile response.',
      );
    }
    return AccountProfile.fromJson(raw);
  }

  /// `DELETE /api/account`
  Future<void> deleteAccount() async {
    await sendJsonHttp(
      client: _client,
      method: 'DELETE',
      uri: _buildUri('/api/account'),
      headers: _authHeaders(),
      timeout: timeout,
    );
    await store.clearAccountBindings();
  }

  /// `POST /api/account/web-ticket` -> one-time subscription page URL (60s TTL).
  Future<Uri> createSubscribeTicketUrl() async {
    final raw = await sendJsonHttp(
      client: _client,
      method: 'POST',
      uri: _buildUri('/api/account/web-ticket'),
      headers: _authHeaders(),
      timeout: timeout,
    );
    if (raw is! Map<String, dynamic> || raw['url'] is! String) {
      throw const TvApiException(
        statusCode: 500,
        errorCode: 'invalid_response',
        message: 'Missing ticket URL.',
      );
    }
    final uri = Uri.tryParse(raw['url'] as String);
    if (uri == null || (uri.scheme != 'https' && uri.scheme != 'http')) {
      throw const TvApiException(
        statusCode: 500,
        errorCode: 'invalid_response',
        message: 'Invalid ticket URL.',
      );
    }
    return uri;
  }

  /// Requests a one-time subscription URL and opens it in the system browser.
  Future<Uri> openSubscribePage() async {
    final uri = await createSubscribeTicketUrl();
    final launched = await _urlLauncher(uri);
    if (!launched) {
      throw const TvApiException(
        statusCode: 0,
        errorCode: 'browser_launch_failed',
        message: 'Could not open system browser.',
      );
    }
    return uri;
  }

  /// `GET /api/devices`
  Future<List<ServerDeviceSummary>> listDevices() async {
    final raw = await sendJsonHttp(
      client: _client,
      method: 'GET',
      uri: _buildUri('/api/devices'),
      headers: _authHeaders(),
      timeout: timeout,
    );
    if (raw is! Map<String, dynamic> || raw['devices'] is! List) {
      throw const TvApiException(
        statusCode: 500,
        errorCode: 'invalid_response',
        message: 'Invalid devices list response.',
      );
    }
    return (raw['devices'] as List)
        .whereType<Map<String, dynamic>>()
        .map(ServerDeviceSummary.fromJson)
        .toList();
  }

  /// `POST /api/devices/bind`
  Future<ServerDeviceSummary> bindDevice(String code) async {
    final raw = await sendJsonHttp(
      client: _client,
      method: 'POST',
      uri: _buildUri('/api/devices/bind'),
      headers: _authHeaders(),
      body: {'code': code.trim()},
      timeout: timeout,
    );
    if (raw is! Map<String, dynamic> ||
        raw['device'] is! Map<String, dynamic>) {
      throw const TvApiException(
        statusCode: 500,
        errorCode: 'invalid_response',
        message: 'Invalid bind response.',
      );
    }
    final summary =
        ServerDeviceSummary.fromJson(raw['device'] as Map<String, dynamic>);
    await store.mergeBoundDevice(summary);
    return summary;
  }

  /// `DELETE /api/devices/:deviceId`
  Future<void> unbindDevice(String deviceId) async {
    final encodedId = Uri.encodeComponent(deviceId);
    await sendJsonHttp(
      client: _client,
      method: 'DELETE',
      uri: _buildUri('/api/devices/$encodedId'),
      headers: _authHeaders(),
      timeout: timeout,
    );
    await store.markUnbound(deviceId);
  }

  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
