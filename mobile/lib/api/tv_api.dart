import '../models/tv_models.dart';

/// Abstract transport channel shared by `LanChannel` and `RemoteChannel`.
abstract class TvTransport {
  TvChannelKind get kind;

  /// Sends a JSON request and returns the decoded JSON value (`Map` or `List`).
  Future<dynamic> send({
    required String method,
    required String path,
    Map<String, String>? query,
    Map<String, dynamic>? body,
  });
}

/// Alias matching design docs naming.
typedef TvApi = TvApiClient;

/// Unified TV API layer encapsulating all 10 endpoints in docs/implementation.md 4.4.
/// Hides transport channel (LAN vs Remote) differences from pages.
class TvApiClient {
  TvApiClient(this.transport);

  final TvTransport transport;

  TvChannelKind get channelKind => transport.kind;

  /// `GET /info`
  Future<TvInfo> getInfo() async {
    final data = await _expectMap(
      await transport.send(method: 'GET', path: '/info'),
    );
    return TvInfo.fromJson(data);
  }

  /// `POST /auth/login` (LAN only) -> returns 90-day LAN bearer token.
  Future<String> loginWithPin(String pin) async {
    if (transport.kind != TvChannelKind.lan) {
      throw const TvApiException(
        statusCode: 400,
        errorCode: 'lan_only',
        message: 'PIN login is only available on the local network.',
      );
    }
    final data = await _expectMap(
      await transport.send(
        method: 'POST',
        path: '/auth/login',
        body: {'pin': pin},
      ),
    );
    final token = data['token'];
    if (token is! String || token.isEmpty) {
      throw const TvApiException(
        statusCode: 500,
        errorCode: 'invalid_response',
        message: 'Missing token in login response.',
      );
    }
    return token;
  }

  /// `POST /auth/pin` -> changes TV PIN (invalidates all existing LAN tokens).
  Future<void> changePin(String oldPin, String newPin) async {
    await transport.send(
      method: 'POST',
      path: '/auth/pin',
      body: {
        'oldPin': oldPin,
        'newPin': newPin,
      },
    );
  }

  /// `GET /status`
  Future<TvStatus> getStatus() async {
    final data = await _expectMap(
      await transport.send(method: 'GET', path: '/status'),
    );
    return TvStatus.fromJson(data);
  }

  /// `GET /rules`
  Future<TvRules> getRules() async {
    final data = await _expectMap(
      await transport.send(method: 'GET', path: '/rules'),
    );
    return TvRules.fromJson(data);
  }

  /// `PUT /rules` -> replaces rules and returns updated `TvStatus`.
  Future<TvStatus> putRules(TvRules rules) async {
    final data = await _expectMap(
      await transport.send(
        method: 'PUT',
        path: '/rules',
        body: rules.toJson(),
      ),
    );
    return TvStatus.fromJson(data);
  }

  /// `POST /bonus` -> adds 1..180 bonus minutes and returns updated `TvStatus`.
  Future<TvStatus> addBonus(int minutes) async {
    if (minutes < 1 || minutes > 180) {
      throw const TvApiException(
        statusCode: 400,
        errorCode: 'invalid_argument',
        message: 'Bonus minutes must be between 1 and 180.',
      );
    }
    final data = await _expectMap(
      await transport.send(
        method: 'POST',
        path: '/bonus',
        body: {'minutes': minutes},
      ),
    );
    return TvStatus.fromJson(data);
  }

  /// `POST /lock` -> immediately locks TV and returns updated `TvStatus`.
  Future<TvStatus> lock() async {
    final data = await _expectMap(
      await transport.send(method: 'POST', path: '/lock'),
    );
    return TvStatus.fromJson(data);
  }

  /// `POST /unlock` -> lifts manual lock and returns updated `TvStatus`.
  Future<TvStatus> unlock() async {
    final data = await _expectMap(
      await transport.send(method: 'POST', path: '/unlock'),
    );
    return TvStatus.fromJson(data);
  }

  /// `GET /history?days=<days>` -> returns daily usage history in reverse date order.
  Future<List<HistoryEntry>> getHistory({int days = 30}) async {
    final clampedDays = days.clamp(1, 90);
    final raw = await transport.send(
      method: 'GET',
      path: '/history',
      query: {'days': '$clampedDays'},
    );
    if (raw is List) {
      return raw
          .whereType<Map<String, dynamic>>()
          .map(HistoryEntry.fromJson)
          .toList();
    }
    if (raw is Map<String, dynamic> && raw['entries'] is List) {
      return (raw['entries'] as List)
          .whereType<Map<String, dynamic>>()
          .map(HistoryEntry.fromJson)
          .toList();
    }
    throw const TvApiException(
      statusCode: 500,
      errorCode: 'invalid_response',
      message: 'Expected JSON array from /history.',
    );
  }

  Future<Map<String, dynamic>> _expectMap(dynamic value) async {
    if (value is Map<String, dynamic>) {
      return value;
    }
    throw const TvApiException(
      statusCode: 500,
      errorCode: 'invalid_response',
      message: 'Expected JSON object response.',
    );
  }
}
