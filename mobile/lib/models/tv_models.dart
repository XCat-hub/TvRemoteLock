/// 电视接口与客户端本地模型，见 docs/implementation.md 4.5、6.2。
enum TvChannelKind { lan, remote, unreachable }

enum LockState { unlocked, warning, locked }

enum LockReason { quota, manual }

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
}

class ProtectionStatus {
  const ProtectionStatus({
    required this.accessibility,
    required this.selfHeal,
  });

  final bool accessibility;
  final bool selfHeal;
}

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
}

class TvRules {
  const TvRules({
    required this.enabled,
    required this.dailyLimitMinutes,
  });

  final bool enabled;

  /// 长度为 7，下标 0..6 对应周一到周日；null 表示不限制，0 表示禁止观看。
  final List<int?> dailyLimitMinutes;
}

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
}

/// 客户端电视列表里的单个条目，用 deviceId 唯一标识，见 6.2。
class TvDeviceEntry {
  const TvDeviceEntry({
    required this.deviceId,
    required this.deviceName,
    this.hasLanToken = false,
    this.lastLanHost,
    this.lastLanPort,
    this.boundToAccount = false,
  });

  final String deviceId;
  final String deviceName;
  final bool hasLanToken;
  final String? lastLanHost;
  final int? lastLanPort;
  final bool boundToAccount;
}
