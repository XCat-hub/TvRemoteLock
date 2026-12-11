import 'dart:convert';

/// Protocol version supported by this mobile client (docs/implementation.md 4.8).
const int kSupportedProtocolVersion = 1;

/// Default official relay server URL.
const String kDefaultServerBaseUrl = 'https://tvremotelock.example.com';

/// Default LAN HTTP server port on the TV (docs/implementation.md 5.6).
const int kDefaultLanPort = 8765;

/// Transport channel selected for communicating with a TV.
enum TvChannelKind { lan, remote, unreachable }

/// Current locking engine state on the TV (docs/implementation.md 4.5).
enum LockState { unlocked, warning, locked }

/// Reason why the TV is currently locked (docs/implementation.md 4.5).
enum LockReason { quota, manual }

LockState parseLockState(Object? value) {
  return switch (value) {
    'unlocked' => LockState.unlocked,
    'warning' => LockState.warning,
    'locked' => LockState.locked,
    _ => LockState.unlocked,
  };
}

String lockStateToJson(LockState state) => state.name;

LockReason? parseLockReason(Object? value) {
  return switch (value) {
    'quota' => LockReason.quota,
    'manual' => LockReason.manual,
    _ => null,
  };
}

String? lockReasonToJson(LockReason? reason) => reason?.name;

int? _asNullableInt(Object? value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

int _asInt(Object? value, [int fallback = 0]) =>
    _asNullableInt(value) ?? fallback;

bool _asBool(Object? value, [bool fallback = false]) {
  if (value is bool) return value;
  return fallback;
}

String _asString(Object? value, [String fallback = '']) {
  if (value is String) return value;
  return fallback;
}

/// Basic TV device info returned by `GET /info` (protocol/tv-api.md).
class TvInfo {
  const TvInfo({
    required this.deviceId,
    required this.deviceName,
    required this.appVersion,
    required this.protocolVersion,
  });

  final String deviceId;
  final String deviceName;
  final String appVersion;
  final int protocolVersion;

  factory TvInfo.fromJson(Map<String, dynamic> json) {
    return TvInfo(
      deviceId: _asString(json['deviceId']),
      deviceName: _asString(json['deviceName']),
      appVersion: _asString(json['appVersion']),
      protocolVersion: _asInt(json['protocolVersion'], 1),
    );
  }

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'deviceName': deviceName,
        'appVersion': appVersion,
        'protocolVersion': protocolVersion,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TvInfo &&
          deviceId == other.deviceId &&
          deviceName == other.deviceName &&
          appVersion == other.appVersion &&
          protocolVersion == other.protocolVersion;

  @override
  int get hashCode =>
      Object.hash(deviceId, deviceName, appVersion, protocolVersion);
}

/// Accessibility & self-heal protection flags inside `TvStatus`.
class ProtectionStatus {
  const ProtectionStatus({
    required this.accessibility,
    required this.selfHeal,
  });

  final bool accessibility;
  final bool selfHeal;

  factory ProtectionStatus.fromJson(Map<String, dynamic> json) {
    return ProtectionStatus(
      accessibility: _asBool(json['accessibility']),
      selfHeal: _asBool(json['selfHeal']),
    );
  }

  Map<String, dynamic> toJson() => {
        'accessibility': accessibility,
        'selfHeal': selfHeal,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProtectionStatus &&
          accessibility == other.accessibility &&
          selfHeal == other.selfHeal;

  @override
  int get hashCode => Object.hash(accessibility, selfHeal);
}

/// Current TV status returned by `GET /status` and mutating endpoints.
class TvStatus {
  const TvStatus({
    required this.date,
    required this.enabled,
    required this.limitMinutes,
    required this.usedSeconds,
    required this.bonusSeconds,
    required this.remainingSeconds,
    required this.state,
    required this.lockReason,
    required this.protection,
    required this.deviceName,
    required this.deviceTimeMs,
  });

  final String date;
  final bool enabled;
  final int? limitMinutes;
  final int usedSeconds;
  final int bonusSeconds;
  final int? remainingSeconds;
  final LockState state;
  final LockReason? lockReason;
  final ProtectionStatus protection;
  final String deviceName;
  final int deviceTimeMs;

  factory TvStatus.fromJson(Map<String, dynamic> json) {
    final protectionMap = json['protection'] is Map<String, dynamic>
        ? json['protection'] as Map<String, dynamic>
        : const <String, dynamic>{};
    return TvStatus(
      date: _asString(json['date']),
      enabled: _asBool(json['enabled'], true),
      limitMinutes: _asNullableInt(json['limitMinutes']),
      usedSeconds: _asInt(json['usedSeconds']),
      bonusSeconds: _asInt(json['bonusSeconds']),
      remainingSeconds: _asNullableInt(json['remainingSeconds']),
      state: parseLockState(json['state']),
      lockReason: parseLockReason(json['lockReason']),
      protection: ProtectionStatus.fromJson(protectionMap),
      deviceName: _asString(json['deviceName']),
      deviceTimeMs: _asInt(json['deviceTimeMs']),
    );
  }

  Map<String, dynamic> toJson() => {
        'date': date,
        'enabled': enabled,
        'limitMinutes': limitMinutes,
        'usedSeconds': usedSeconds,
        'bonusSeconds': bonusSeconds,
        'remainingSeconds': remainingSeconds,
        'state': lockStateToJson(state),
        'lockReason': lockReasonToJson(lockReason),
        'protection': protection.toJson(),
        'deviceName': deviceName,
        'deviceTimeMs': deviceTimeMs,
      };

  TvStatus copyWith({
    String? date,
    bool? enabled,
    int? limitMinutes,
    bool clearLimitMinutes = false,
    int? usedSeconds,
    int? bonusSeconds,
    int? remainingSeconds,
    bool clearRemainingSeconds = false,
    LockState? state,
    LockReason? lockReason,
    bool clearLockReason = false,
    ProtectionStatus? protection,
    String? deviceName,
    int? deviceTimeMs,
  }) {
    return TvStatus(
      date: date ?? this.date,
      enabled: enabled ?? this.enabled,
      limitMinutes:
          clearLimitMinutes ? null : (limitMinutes ?? this.limitMinutes),
      usedSeconds: usedSeconds ?? this.usedSeconds,
      bonusSeconds: bonusSeconds ?? this.bonusSeconds,
      remainingSeconds: clearRemainingSeconds
          ? null
          : (remainingSeconds ?? this.remainingSeconds),
      state: state ?? this.state,
      lockReason: clearLockReason ? null : (lockReason ?? this.lockReason),
      protection: protection ?? this.protection,
      deviceName: deviceName ?? this.deviceName,
      deviceTimeMs: deviceTimeMs ?? this.deviceTimeMs,
    );
  }
}

/// Weekly screen-time rules (`GET /rules`, `PUT /rules`).
class TvRules {
  const TvRules({
    required this.enabled,
    required this.dailyLimitMinutes,
  });

  final bool enabled;

  /// Length 7: indices 0..6 correspond to Monday..Sunday.
  /// `null` means unlimited; `0` means blocked.
  final List<int?> dailyLimitMinutes;

  factory TvRules.fromJson(Map<String, dynamic> json) {
    final raw = json['dailyLimitMinutes'];
    final limits = List<int?>.filled(7, null);
    if (raw is List) {
      for (var i = 0; i < 7 && i < raw.length; i++) {
        limits[i] = _asNullableInt(raw[i]);
      }
    }
    return TvRules(
      enabled: _asBool(json['enabled'], true),
      dailyLimitMinutes: limits,
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'dailyLimitMinutes': List<int?>.from(dailyLimitMinutes),
      };

  TvRules copyWith({
    bool? enabled,
    List<int?>? dailyLimitMinutes,
  }) {
    return TvRules(
      enabled: enabled ?? this.enabled,
      dailyLimitMinutes:
          dailyLimitMinutes ?? List<int?>.from(this.dailyLimitMinutes),
    );
  }
}

/// Single day usage history record (`GET /history`).
class HistoryEntry {
  const HistoryEntry({
    required this.date,
    required this.usedSeconds,
    required this.limitMinutes,
    required this.bonusSeconds,
  });

  final String date;
  final int usedSeconds;
  final int? limitMinutes;
  final int bonusSeconds;

  factory HistoryEntry.fromJson(Map<String, dynamic> json) {
    return HistoryEntry(
      date: _asString(json['date']),
      usedSeconds: _asInt(json['usedSeconds']),
      limitMinutes: _asNullableInt(json['limitMinutes']),
      bonusSeconds: _asInt(json['bonusSeconds']),
    );
  }

  Map<String, dynamic> toJson() => {
        'date': date,
        'usedSeconds': usedSeconds,
        'limitMinutes': limitMinutes,
        'bonusSeconds': bonusSeconds,
      };
}

/// Local entry for a TV in the mobile app's device list (docs/implementation.md 6.2).
class TvDeviceEntry {
  const TvDeviceEntry({
    required this.deviceId,
    required this.deviceName,
    this.hasLanToken = false,
    this.lastLanHost,
    this.lastLanPort,
    this.boundToAccount = false,
    this.protocolVersion,
    this.appVersion,
  });

  final String deviceId;
  final String deviceName;
  final bool hasLanToken;
  final String? lastLanHost;
  final int? lastLanPort;
  final bool boundToAccount;
  final int? protocolVersion;
  final String? appVersion;

  factory TvDeviceEntry.fromJson(Map<String, dynamic> json) {
    return TvDeviceEntry(
      deviceId: _asString(json['deviceId']),
      deviceName: _asString(json['deviceName']),
      hasLanToken: _asBool(json['hasLanToken']),
      lastLanHost: json['lastLanHost'] is String
          ? json['lastLanHost'] as String
          : null,
      lastLanPort: _asNullableInt(json['lastLanPort']),
      boundToAccount: _asBool(json['boundToAccount']),
      protocolVersion: _asNullableInt(json['protocolVersion']),
      appVersion:
          json['appVersion'] is String ? json['appVersion'] as String : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'deviceName': deviceName,
        'hasLanToken': hasLanToken,
        'lastLanHost': lastLanHost,
        'lastLanPort': lastLanPort,
        'boundToAccount': boundToAccount,
        'protocolVersion': protocolVersion,
        'appVersion': appVersion,
      };

  TvDeviceEntry copyWith({
    String? deviceId,
    String? deviceName,
    bool? hasLanToken,
    String? lastLanHost,
    bool clearLastLanHost = false,
    int? lastLanPort,
    bool clearLastLanPort = false,
    bool? boundToAccount,
    int? protocolVersion,
    String? appVersion,
  }) {
    return TvDeviceEntry(
      deviceId: deviceId ?? this.deviceId,
      deviceName: deviceName ?? this.deviceName,
      hasLanToken: hasLanToken ?? this.hasLanToken,
      lastLanHost: clearLastLanHost ? null : (lastLanHost ?? this.lastLanHost),
      lastLanPort: clearLastLanPort ? null : (lastLanPort ?? this.lastLanPort),
      boundToAccount: boundToAccount ?? this.boundToAccount,
      protocolVersion: protocolVersion ?? this.protocolVersion,
      appVersion: appVersion ?? this.appVersion,
    );
  }
}

/// Parent account profile returned by server account endpoints (protocol/server-api.md).
/// Intentionally contains no payment details or pricing (docs/implementation.md 6.1).
class AccountProfile {
  const AccountProfile({
    required this.email,
    required this.subscriptionActive,
    this.currentPeriodEnd,
    this.cancelScheduled = false,
  });

  final String email;
  final bool subscriptionActive;
  final DateTime? currentPeriodEnd;
  final bool cancelScheduled;

  factory AccountProfile.fromJson(Map<String, dynamic> json) {
    DateTime? periodEnd;
    final rawEnd = json['currentPeriodEnd'];
    if (rawEnd is num) {
      periodEnd = DateTime.fromMillisecondsSinceEpoch(rawEnd.toInt());
    } else if (rawEnd is String) {
      final asInt = int.tryParse(rawEnd);
      if (asInt != null) {
        periodEnd = DateTime.fromMillisecondsSinceEpoch(asInt);
      } else {
        periodEnd = DateTime.tryParse(rawEnd);
      }
    }
    return AccountProfile(
      email: _asString(json['email']),
      subscriptionActive: _asBool(json['subscriptionActive']),
      currentPeriodEnd: periodEnd,
      cancelScheduled: _asBool(json['cancelScheduled']),
    );
  }

  Map<String, dynamic> toJson() => {
        'email': email,
        'subscriptionActive': subscriptionActive,
        'currentPeriodEnd': currentPeriodEnd?.millisecondsSinceEpoch,
        'cancelScheduled': cancelScheduled,
      };
}

/// Device summary returned by `GET /api/devices` and `POST /api/devices/bind`.
class ServerDeviceSummary {
  const ServerDeviceSummary({
    required this.deviceId,
    required this.deviceName,
    required this.online,
    this.lastSeenAt,
    this.lastStatus,
    this.appVersion,
    this.boundAt,
  });

  final String deviceId;
  final String deviceName;
  final bool online;
  final int? lastSeenAt;
  final TvStatus? lastStatus;
  final String? appVersion;
  final int? boundAt;

  factory ServerDeviceSummary.fromJson(Map<String, dynamic> json) {
    TvStatus? status;
    final rawStatus = json['lastStatus'];
    if (rawStatus is Map<String, dynamic>) {
      status = TvStatus.fromJson(rawStatus);
    }
    return ServerDeviceSummary(
      deviceId: _asString(json['deviceId']),
      deviceName: _asString(json['deviceName']),
      online: _asBool(json['online']),
      lastSeenAt: _asNullableInt(json['lastSeenAt']),
      lastStatus: status,
      appVersion:
          json['appVersion'] is String ? json['appVersion'] as String : null,
      boundAt: _asNullableInt(json['boundAt']),
    );
  }

  Map<String, dynamic> toJson() => {
        'deviceId': deviceId,
        'deviceName': deviceName,
        'online': online,
        'lastSeenAt': lastSeenAt,
        'lastStatus': lastStatus?.toJson(),
        'appVersion': appVersion,
        'boundAt': boundAt,
      };
}

/// Structured exception for both TV and relay server API errors.
class TvApiException implements Exception {
  const TvApiException({
    required this.statusCode,
    required this.errorCode,
    required this.message,
    this.lastStatus,
    this.lastSeenAt,
    this.retryAfterSeconds,
  });

  final int statusCode;
  final String errorCode;
  final String message;
  final TvStatus? lastStatus;
  final int? lastSeenAt;
  final int? retryAfterSeconds;

  factory TvApiException.fromHttpResponse(
    int statusCode,
    String responseBody, {
    Map<String, String>? headers,
  }) {
    String errorCode = _defaultErrorCodeForStatus(statusCode);
    String message = 'HTTP $statusCode';
    TvStatus? lastStatus;
    int? lastSeenAt;
    int? retryAfterSeconds;

    if (headers != null) {
      final retryHeader = headers['retry-after'] ?? headers['Retry-After'];
      if (retryHeader != null) {
        retryAfterSeconds = int.tryParse(retryHeader.trim());
      }
    }

    if (responseBody.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(responseBody);
        if (decoded is Map<String, dynamic>) {
          if (decoded['error'] is String &&
              (decoded['error'] as String).isNotEmpty) {
            errorCode = decoded['error'] as String;
          }
          if (decoded['message'] is String &&
              (decoded['message'] as String).isNotEmpty) {
            message = decoded['message'] as String;
          }
          if (decoded['lastStatus'] is Map<String, dynamic>) {
            lastStatus =
                TvStatus.fromJson(decoded['lastStatus'] as Map<String, dynamic>);
          }
          lastSeenAt = _asNullableInt(decoded['lastSeenAt']);
          retryAfterSeconds ??= _asNullableInt(decoded['retryAfterSeconds']);
        }
      } catch (_) {
        // Non-JSON error body; keep fallback errorCode & message.
      }
    }

    return TvApiException(
      statusCode: statusCode,
      errorCode: errorCode,
      message: message,
      lastStatus: lastStatus,
      lastSeenAt: lastSeenAt,
      retryAfterSeconds: retryAfterSeconds,
    );
  }

  static String _defaultErrorCodeForStatus(int statusCode) {
    return switch (statusCode) {
      400 => 'invalid_argument',
      401 => 'unauthorized',
      402 => 'subscription_required',
      404 => 'not_found',
      409 => 'conflict',
      429 => 'rate_limited',
      503 => 'device_offline',
      504 => 'timeout',
      _ => 'server_error',
    };
  }

  @override
  String toString() =>
      'TvApiException(statusCode: $statusCode, errorCode: $errorCode, message: $message)';
}
